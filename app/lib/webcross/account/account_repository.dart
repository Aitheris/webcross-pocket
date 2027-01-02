import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

import '../config/client_headers.dart';
import '../../secrets/secure_storage.dart';
import 'account_models.dart';
import 'automation_templates.dart';
import '../protocol/wire.dart';

const _pocket = '/api/v1/pocket';

class _DeviceLimit extends RemoteError {
  _DeviceLimit(Json details)
    : devices = objects(details, 'devices').map(SignedInDevice.fromJson).toList(),
      limit = field<int>(details, 'deviceLimit'),
      super('device-limit', 409);
  final List<SignedInDevice> devices;
  final int limit;
}

class WebCrossAccountRepository {
  WebCrossAccountRepository({
    required this.origin,
    Uri? signalOrigin,
    required this.os,
    required this.language,
    required this._storage,
    required this._client,
    this.readDeviceModel,
  }) : signalOrigin = signalOrigin ?? origin;

  final Uri origin;
  final Uri signalOrigin;
  final String os;
  final String Function() language;
  final AppSecureStorage _storage;
  final http.Client _client;
  final Future<String?> Function()? readDeviceModel;
  static const phoneNameLimit = 80;
  final _ed25519 = Ed25519();
  late final String _installation;
  late final SimpleKeyPair _keys;
  late final String _phoneKey;
  late String _phoneName;
  String? _refreshToken;
  String? _accessToken;
  DateTime? _expires;
  Future<void>? _refreshing;
  String? accountId;
  String? accountName;
  String? accountEmail;
  bool mfaEnabled = false;

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String? _optionalString(Json map, String key) {
    final value = map[key];
    return value is String ? _nonEmpty(value) : null;
  }

  Future<void> _writeOptional(String key, String? value) =>
      value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value);

  String _key(String name) => 'webcross.$name';
  String _accountKey(String name) => _key('account.$accountId.$name');

  bool get signedIn => _refreshToken != null;
  String get phonePublicKey => _phoneKey;
  String get phoneName => _phoneName;

  Future<void> initialize() async {
    final installation = await _storage.read(key: _key('installation')) ?? newWireId();
    await _storage.write(key: _key('installation'), value: installation);
    final storedSeed = await _storage.read(key: _key('ed25519'));
    final seed = storedSeed == null ? randomBytes(32) : decodeKey(storedSeed);
    if (storedSeed == null) await _storage.write(key: _key('ed25519'), value: encodeKey(seed));
    final keys = await _ed25519.newKeyPairFromSeed(seed);
    final phoneKey = encodeKey((await keys.extractPublicKey()).bytes);
    final refresh = await _storage.read(key: _key('refresh'));

    _installation = installation;
    _keys = keys;
    _phoneKey = phoneKey;
    _phoneName = await _storage.read(key: _key('phone-name')) ?? await _defaultPhoneName();
    _refreshToken = refresh;
    if (refresh != null) {
      accountId = await _storage.read(key: _key('account-id'));
      accountName = _nonEmpty(await _storage.read(key: _key('account-name')));
      accountEmail = _nonEmpty(await _storage.read(key: _key('account-email')));
      mfaEnabled = await _storage.read(key: _key('mfa-enabled')) == 'true';
    }
  }

  Future<String> _defaultPhoneName() async {
    if (os == 'ios') return 'iPhone';
    final model = (await readDeviceModel?.call())?.trim();
    return model == null || model.isEmpty || model.length > phoneNameLimit ? 'Android' : model;
  }

  Json _phone(String? name) {
    final edited = name?.trim();
    return {
      'installationId': _installation,
      'name': edited == null || edited.isEmpty ? phoneName : edited,
      'platform': os,
    };
  }

  Future<void> login(
    String email,
    String password, {
    String? deviceName,
    Future<String?> Function()? requestFactor,
    Future<String?> Function(List<SignedInDevice>)? confirmReplacement,
  }) async {
    final phone = _phone(deviceName);
    final data = {'email': email, 'password': password, 'phone': phone};
    Json session;
    try {
      session = await _request('POST', '$_pocket/auth/login', data: data);
      if (session['status'] == 'mfa-required') {
        if (requestFactor == null) throw const RemoteError('mfa-required');
        final factor = await requestFactor();
        if (factor == null) return;
        final verified = await _request(
          'POST',
          '$_pocket/auth/mfa/verify',
          data: {'challengeToken': string(session, 'challengeToken'), 'factor': factor},
        );
        data['grant'] = string(verified, 'grant');
        session = await _request('POST', '$_pocket/auth/login', data: data);
      }
    } on _DeviceLimit catch (existing) {
      if (confirmReplacement == null || existing.devices.isEmpty || existing.devices.length > existing.limit) rethrow;
      final replacement = await confirmReplacement(existing.devices);
      if (replacement == null) return;
      session = await _request('POST', '$_pocket/auth/login', data: {...data, 'replacePhoneId': replacement});
    }
    await _rememberPhoneName(string(phone, 'name'));
    await _setSession(session, fallbackEmail: email.trim().toLowerCase());
  }

  Future<AccountDeletionOptions> deletionOptions() async => AccountDeletionOptions.fromJson(
    await _request('GET', '$_pocket/account/deletion', authorization: await authorization()),
  );

  Future<List<SignedInDevice>> signedInDevices({bool mobile = false}) async {
    final response = await _request(
      'GET',
      mobile ? '$_pocket/phones' : '$_pocket/account/devices',
      authorization: await authorization(),
    );
    return objects(
      response,
      'devices',
    ).where((row) => row['id'] != response['current']).map(SignedInDevice.fromJson).toList(growable: false);
  }

  Future<void> deleteAccount(String password, {String? factor}) async {
    final auth = await authorization();
    try {
      final response = await _request(
        'DELETE',
        '$_pocket/account',
        authorization: auth,
        data: {'password': password, 'factor': ?factor},
      );
      if (response['deleted'] != true) throw const FormatException('Expected account deletion confirmation');
    } on Exception catch (error) {
      if (error is RemoteError && (error.status ?? 0) < 500) rethrow;
      // A committed deletion invalidates refresh tokens. Check once with the original bearer.
      final status = await _request(
        'GET',
        '$_pocket/account/deletion/status',
        authorization: auth,
      ).onError<Exception>((_, _) => throw const RemoteError('deletion-unconfirmed'));
      if (status['deleted'] != true) rethrow;
    }
  }

  Future<void> forgetDeletedAccount(String owner) async {
    final prefix = _key('account.$owner.');
    if (accountId == owner) await _forget();
    final keys = (await _storage.readAll()).keys.where((key) => key.startsWith(prefix)).toList(growable: false);
    await Future.wait(keys.map((key) => _storage.delete(key: key)));
  }

  Future<String> authorization() async {
    if (_expires?.isAfter(DateTime.now().add(const Duration(minutes: 1))) != true) {
      final refresh = _refreshToken;
      if (refresh == null) throw const RemoteError('login-required', 401);
      _refreshing ??= _renew(refresh).whenComplete(() => _refreshing = null);
      await _refreshing;
    }
    return 'Bearer $_accessToken';
  }

  Future<void> _renew(String refresh) async {
    try {
      final response = await _request('POST', '$_pocket/auth/refresh', data: {'refreshToken': refresh});
      if (_refreshToken == refresh) await _setSession(response);
    } on RemoteError catch (error) {
      if (error.status == 401 && _refreshToken == refresh) await _forget();
      rethrow;
    }
  }

  Future<void> _setSession(Json response, {String? fallbackEmail}) async {
    final refresh = string(response, 'refreshToken');
    final access = string(response, 'accessToken');
    final expires = field<int>(response, 'expiresIn');
    final account = object(response['account']);
    final identity = string(account, 'id');
    // Keep previously cached identity fields when refresh omits them for the same account.
    final sameAccount = accountId == identity;
    final nextName = _optionalString(account, 'name') ?? (sameAccount ? accountName : null);
    final nextEmail =
        _optionalString(account, 'email') ?? _nonEmpty(fallbackEmail) ?? (sameAccount ? accountEmail : null);
    await _storage.write(key: _key('refresh'), value: refresh);
    _refreshToken = refresh;
    _accessToken = access;
    _expires = DateTime.now().add(Duration(seconds: expires));
    mfaEnabled = account['mfaEnabled'] == true;
    await _storage.write(key: _key('mfa-enabled'), value: mfaEnabled.toString());
    accountId = identity;
    await _storage.write(key: _key('account-id'), value: identity);
    accountName = nextName;
    await _writeOptional(_key('account-name'), nextName);
    accountEmail = nextEmail;
    await _writeOptional(_key('account-email'), nextEmail);
  }

  Future<void> renameDevice(String name) async {
    final auth = await authorization();
    final identity = accountId!;
    final response = await _request('PATCH', '$_pocket/device/name', authorization: auth, data: {'name': name});
    if (accountId != identity) throw const RemoteError('session-invalid', 401);
    await _rememberPhoneName(string(response, 'name'));
  }

  Future<void> _rememberPhoneName(String name) async {
    await _storage.write(key: _key('phone-name'), value: name);
    _phoneName = name;
  }

  Future<void> logout() async {
    try {
      await _request('POST', '$_pocket/auth/logout', authorization: await authorization());
    } on RemoteError catch (error) {
      if (error.status != 401) rethrow;
    } finally {
      await _forget();
    }
  }

  Future<void> _forget() async {
    _accessToken = null;
    _refreshToken = null;
    _expires = null;
    accountId = null;
    accountName = null;
    accountEmail = null;
    mfaEnabled = false;
    await _storage.delete(key: _key('mfa-enabled'));
    await _storage.delete(key: _key('refresh'));
    await _storage.delete(key: _key('account-id'));
    await _storage.delete(key: _key('account-name'));
    await _storage.delete(key: _key('account-email'));
  }

  Future<List<Computer>> computers() async {
    final result = await _request('GET', '$_pocket/computers', authorization: await authorization());
    return objects(result, 'computers').map(Computer.fromJson).toList(growable: false);
  }

  Future<String?> selectedComputer() => _storage.read(key: _accountKey('selected'));

  Future<void> selectComputer(String? id) => _storage.write(key: _accountKey('selected'), value: id);

  Future<String> sign(List<String> values) async {
    final signature = await _ed25519.sign(utf8.encode(jsonEncode(values)), keyPair: _keys);
    return encodeKey(signature.bytes);
  }

  Future<bool> verify(String key, String proof, List<String> values) async {
    try {
      return await _ed25519.verify(
        utf8.encode(jsonEncode(values)),
        signature: Signature(decodeKey(proof), publicKey: SimplePublicKey(decodeKey(key), type: KeyPairType.ed25519)),
      );
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  Future<TemplatePage> automationTemplates(int page, String locale) async {
    final result = await _request('GET', '/api/v1/automation-templates', locale: locale, query: {'page': '$page'});
    return TemplatePage.fromJson(result);
  }

  Future<AutomationTemplate> automationTemplate(String id, String locale) async {
    final result = await _request('GET', '/api/v1/automation-templates/${Uri.encodeComponent(id)}', locale: locale);
    return AutomationTemplate.fromJson(result);
  }

  Future<Json> _request(
    String method,
    String path, {
    Json? data,
    String? authorization,
    String? locale,
    Map<String, String>? query,
  }) async {
    final request = http.Request(method, origin.replace(path: path, queryParameters: query))
      ..followRedirects = false
      ..headers.addAll(pocketClientHeaders)
      ..headers['Accept-Language'] = locale ?? language();
    if (authorization != null) request.headers['Authorization'] = authorization;
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    final response = await _client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 15));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes.isEmpty ? const {} : decode(utf8.decode(response.bodyBytes));
    }
    String code = 'request-failed';
    try {
      final error = decode(utf8.decode(response.bodyBytes));
      final details = error['details'];
      if (response.statusCode == 409 && details is Json && error['code'] == 'device-limit') {
        throw _DeviceLimit(details);
      }
      code = switch ((details is Json ? details['reason'] : null, error['code'])) {
        (final String reason, _) => reason,
        (_, final String value) => value,
        _ => code,
      };
    } on FormatException {
      // HTTP 状态仍可识别过期登录，代理的错误正文不一定是 JSON。
    }
    if (code == 'session-invalid' && authorization == 'Bearer $_accessToken') await _forget();
    throw RemoteError(code, response.statusCode);
  }
}
