import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

import '../../secrets/secure_storage.dart';
import 'account_models.dart';
import 'automation_templates.dart';
import '../protocol/pocket_lan.dart';
import '../protocol/wire.dart';

const _pocket = '/api/v1/pocket';

class _RegisteredPhone extends RemoteError {
  _RegisteredPhone(Json details)
    : id = string(details, 'phoneId'),
      name = string(details, 'name'),
      super('pocket-phone-already-registered', 409);

  final String id;
  final String name;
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
  Json? _lanIdentity;
  Future<void>? _refreshingLan;

  String _key(String name) => 'webcross.$name';
  String _accountKey(String name) => _key('account.$accountId.$name');
  String _pairingKey(String name) => _accountKey('pairing.$name');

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
      if (accountId != null) {
        final stored = await _storage.read(key: _accountKey('lan-identity'));
        if (stored != null) _lanIdentity = decode(stored);
      }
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
    Future<bool> Function(String name)? confirmReplacement,
  }) async {
    final phone = _phone(deviceName);
    final data = {'email': email, 'password': password, 'phone': phone};
    Json session;
    try {
      session = await _request('POST', '$_pocket/auth/login', data: data);
    } on _RegisteredPhone catch (existing) {
      if (confirmReplacement == null) rethrow;
      if (!await confirmReplacement(existing.name)) return;
      session = await _request('POST', '$_pocket/auth/login', data: {...data, 'replacePhoneId': existing.id});
    }
    await _rememberPhoneName(string(phone, 'name'));
    await _setSession(session);
  }

  Future<AccountDeletionOptions> deletionOptions() async => AccountDeletionOptions.fromJson(
    await _request('GET', '$_pocket/account/deletion', authorization: await authorization()),
  );

  Future<List<SignedInDesktop>> signedInDesktops() async {
    final response = await _request('GET', '$_pocket/account/devices', authorization: await authorization());
    return objects(response, 'devices').map(SignedInDesktop.fromJson).toList(growable: false);
  }

  Future<void> revokeDesktop(String id, String password) async {
    final response = await _request(
      'DELETE',
      '$_pocket/account/devices/$id',
      authorization: await authorization(),
      data: {'password': password},
    );
    if (response['revoked'] != true) throw const FormatException('Expected desktop revocation');
  }

  Future<void> deleteAccount(String password) async {
    final auth = await authorization();
    try {
      final response = await _request('DELETE', '$_pocket/account', authorization: auth, data: {'password': password});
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

  Future<void> _setSession(Json response) async {
    final refresh = string(response, 'refreshToken');
    final access = string(response, 'accessToken');
    final expires = field<int>(response, 'expiresIn');
    final identity = string(object(response['account']), 'id');
    await _storage.write(key: _key('refresh'), value: refresh);
    _refreshToken = refresh;
    _accessToken = access;
    _expires = DateTime.now().add(Duration(seconds: expires));
    if (accountId != identity) _lanIdentity = null;
    accountId = identity;
    await _storage.write(key: _key('account-id'), value: identity);
    unawaited(_refreshLanIdentity(identity, 'Bearer $access').catchError((Object _) {}));
  }

  Future<void> renameDevice(String name) async {
    final auth = await authorization();
    final identity = accountId!;
    final response = await _request('PATCH', '$_pocket/device/name', authorization: auth, data: {'name': name});
    if (accountId != identity) throw const RemoteError('session-invalid', 401);
    await _rememberPhoneName(string(response, 'name'));
    unawaited(_refreshRenamedIdentity(identity, auth));
  }

  Future<void> _rememberPhoneName(String name) async {
    await _storage.write(key: _key('phone-name'), value: name);
    _phoneName = name;
  }

  Future<void> _refreshRenamedIdentity(String identity, String authorization) async {
    await _refreshingLan;
    if (accountId == identity) await _refreshLanIdentity(identity, authorization);
  }

  Future<void> _refreshLanIdentity(String identity, String authorization) =>
      _refreshingLan ??= _prepareLanIdentity(identity, authorization)
          .onError<RemoteError>((error, stack) async {
            if (error.code == 'pocket-disabled' && accountId == identity) {
              _lanIdentity = null;
              await _storage.delete(key: _accountKey('lan-identity'));
              throw error;
            }
            if (error.code == 'permission-denied' || error.code == 'session-invalid') throw error;
          })
          .whenComplete(() {
            _refreshingLan = null;
          });

  Future<void> _prepareLanIdentity(String identity, String authorization) async {
    final receipt = await _request(
      'POST',
      '$_pocket/lan/identity',
      authorization: authorization,
      data: {'role': 'phone', 'key': _phoneKey},
    );
    if (accountId != identity) return;
    final claims = await _verifyLanIdentity(string(receipt, 'assertion'), string(receipt, 'key'), 'phone');
    if (claims == null || claims['sub'] != identity || claims['key'] != _phoneKey || accountId != identity) return;
    _lanIdentity = receipt;
    await _storage.write(key: _accountKey('lan-identity'), value: jsonEncode(receipt));
  }

  Future<Json?> _verifyLanIdentity(String token, String trustKey, String role, {String? issuer}) async {
    final pieces = token.split('.');
    if (pieces.length != 3 || token.length > 4096) return null;
    try {
      final claims = decode(utf8.decode(decodeKey(pieces[1])));
      final expires = claims['exp'];
      final name = claims['phoneName'];
      final signedIssuer = string(claims, 'iss');
      final uri = Uri.parse(signedIssuer);
      if (claims['aud'] != 'webcross-pocket-lan' ||
          claims['role'] != role ||
          (role == 'phone' && (name is! String || name.isEmpty || name.length > phoneNameLimit)) ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty ||
          (issuer != null && issuer != signedIssuer) ||
          expires is! int ||
          expires * 1000 <= DateTime.now().millisecondsSinceEpoch) {
        return null;
      }
      final signature = Signature(
        decodeKey(pieces[2]),
        publicKey: SimplePublicKey(decodeKey(trustKey), type: KeyPairType.ed25519),
      );
      return await _ed25519.verify(utf8.encode('${pieces[0]}.${pieces[1]}'), signature: signature) ? claims : null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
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
    _lanIdentity = null;
    await _storage.delete(key: _key('refresh'));
    await _storage.delete(key: _key('account-id'));
  }

  Future<PairClaim> claim(PairInvite invite) async {
    if (invite.localInvite) {
      final local = await _claimLan(invite);
      if (local != null) return local;
      if (!invite.publicInvite) {
        if (invite.endpoint == null) throw const RemoteError('lan-not-discovered');
        throw const RemoteError('lan-unavailable');
      }
    }
    final auth = await authorization();
    final pending = _pairingKey('pending-pair');
    await _storage.write(key: pending, value: jsonEncode({'id': invite.id, 'desktopKey': invite.desktopKey}));
    final Json response;
    try {
      response = await _request(
        'POST',
        '$_pocket/pairings/${invite.id}/claim',
        authorization: auth,
        data: {
          'secret': invite.secret,
          'phoneKey': _phoneKey,
          'proof': await sign(['pocket-claim-v1', invite.id, invite.desktopKey, _phoneKey, invite.secret]),
        },
      );
    } on RemoteError catch (error) {
      if ((error.status ?? 500) < 500) await _storage.delete(key: pending);
      rethrow;
    } on TimeoutException {
      return _recoverClaim(invite);
    } on http.ClientException {
      return _recoverClaim(invite);
    }
    final id = string(response, 'id');
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(field<int>(response, 'expiresAt'));
    if (id != invite.id) throw const FormatException('配对响应与邀请不符');
    return PairClaim.pending(id, expiresAt);
  }

  Future<PairClaim> _recoverClaim(PairInvite invite) async {
    try {
      final bindings = await _refreshComputers();
      if (bindings.any((item) => item.id == invite.id && item.key == invite.desktopKey)) {
        return PairClaim.confirmed(invite.id);
      }
    } on RemoteError catch (error) {
      if (error.status == 401 || error.code == 'pocket-disabled') rethrow;
    } on TimeoutException {
      // Keep the pending proof for the next signed binding list.
    } on http.ClientException {
      // The account service is still unreachable.
    }
    throw const RemoteError('claim-uncertain');
  }

  Future<void> expireClaim(String id) async {
    final key = _pairingKey('pending-pair');
    final stored = await _storage.read(key: key);
    if (stored != null && decode(stored)['id'] == id) await _storage.delete(key: key);
  }

  Future<({String assertion, String key, String issuer})?> _trustedLanIdentity(String identity) async {
    final receipt = _lanIdentity;
    if (receipt == null) return null;
    final assertion = string(receipt, 'assertion');
    final key = string(receipt, 'key');
    final claims = await _verifyLanIdentity(assertion, key, 'phone');
    if (claims == null || accountId != identity || claims['sub'] != identity || claims['key'] != _phoneKey) {
      return null;
    }
    return (assertion: assertion, key: key, issuer: string(claims, 'iss'));
  }

  Future<PairClaim?> _claimLan(PairInvite invite) async {
    final identity = accountId;
    if (identity == null) {
      if (invite.publicInvite) return null;
      throw const RemoteError('lan-identity-required');
    }
    var trust = await _trustedLanIdentity(identity);
    if (trust == null) {
      try {
        final auth = await authorization();
        if (accountId != identity) throw const RemoteError('session-invalid');
        trust = await _trustedLanIdentity(identity);
        if (trust == null) {
          await _refreshLanIdentity(identity, auth);
          trust = await _trustedLanIdentity(identity);
        }
      } on RemoteError catch (error) {
        if (const {'pocket-disabled', 'permission-denied', 'session-invalid', 'login-required'}.contains(error.code)) {
          rethrow;
        }
      } on Exception {
        // Public pairing can still be available without a cached LAN identity.
      }
      if (trust == null) {
        if (invite.publicInvite) return null;
        throw const RemoteError('lan-identity-required');
      }
    }
    final (assertion: own, key: trustKey, issuer: issuer) = trust;
    final endpoints = <LanEndpoint>[];
    final endpoint = invite.endpoint;
    if (endpoint != null) {
      final valid = await verify(invite.desktopKey, endpoint.proof!, [
        'pocket-lan-endpoint-v1',
        endpoint.port.toString(),
        endpoint.pin,
        endpoint.host,
      ]);
      if (!valid) throw const RemoteError('permission-denied');
      endpoints.add(endpoint);
    }
    final signal = await openPocketLan(
      endpoints,
      invite.desktopKey,
      verify,
      authenticate: (hello) async {
        final owner = await _verifyLanIdentity(string(hello, 'identity'), trustKey, 'desktop', issuer: issuer);
        return owner != null && owner['sub'] == identity && owner['key'] == invite.desktopKey && accountId == identity;
      },
    );
    if (signal == null) return null;
    final messages = StreamIterator(signal.messages);
    try {
      if (!await messages.moveNext().timeout(const Duration(seconds: 4))) {
        throw const RemoteError('permission-denied');
      }
      final hello = decode(messages.current);
      final proof = await sign([
        'pocket-lan-claim-v1',
        invite.id,
        invite.desktopKey,
        invite.secret,
        string(hello, 'challenge'),
      ]);
      signal.send({
        'type': 'lan.claim',
        'bindingId': invite.id,
        'identity': own,
        'secret': invite.secret,
        'proof': proof,
      });
      if (!await messages.moveNext().timeout(const Duration(seconds: 4))) {
        throw const RemoteError('claim-uncertain');
      }
      final reply = decode(messages.current);
      if (reply['type'] != 'lan.claim.accepted' || reply['bindingId'] != invite.id) {
        throw const RemoteError('permission-denied');
      }
      final desktop = await _verifyLanIdentity(string(reply, 'identity'), trustKey, 'desktop', issuer: issuer);
      final valid = await verify(invite.desktopKey, string(reply, 'desktopProof'), [
        'pocket-binding-v1',
        invite.id,
        invite.desktopKey,
        _phoneKey,
      ]);
      if (accountId != identity ||
          desktop == null ||
          desktop['sub'] != identity ||
          desktop['key'] != invite.desktopKey ||
          !valid) {
        throw const RemoteError('permission-denied');
      }
      final computer = Computer(
        id: invite.id,
        name: string(reply, 'name'),
        platform: string(reply, 'platform'),
        key: invite.desktopKey,
        endpoints: _preferredEndpoints(signal.endpoint, endpoints),
        desktopId: string(desktop, 'deviceId'),
        desktopProof: string(reply, 'desktopProof'),
      );
      await _storage.write(key: _pairingKey('binding.${invite.id}'), value: invite.desktopKey);
      final cached = await cachedComputers();
      for (final previous in cached) {
        if (previous.key == computer.key && previous.id != computer.id) {
          await _queueRemoval(previous.id);
          await _storage.delete(key: _pairingKey('binding.${previous.id}'));
        }
      }
      await _cacheComputers([computer, ...cached.where((item) => item.key != computer.key)]);
      return PairClaim.confirmed(invite.id);
    } on TimeoutException {
      throw const RemoteError('claim-uncertain');
    } finally {
      signal.close();
      await messages.cancel();
    }
  }

  Future<List<Computer>> cachedComputers() async {
    if (accountId == null) return const [];
    final cached = await _storage.read(key: _pairingKey('computers'));
    if (cached == null) return const [];
    final removed = _removed(await _storage.read(key: _pairingKey('removed'))).toSet();
    return objects(
      decode(cached),
      'items',
    ).map(Computer.fromJson).where((item) => !removed.contains(item.id)).toList(growable: false);
  }

  List<LanEndpoint> _preferredEndpoints(LanEndpoint selected, List<LanEndpoint> candidates) {
    return [
      selected,
      ...candidates.where((e) => e.address.type != selected.address.type && e.pin == selected.pin).take(5),
    ];
  }

  Future<void> rememberLan(Computer computer, LanEndpoint endpoint) async {
    final identity = accountId;
    if (identity == null) return;
    final items = await cachedComputers();
    if (identity != accountId) return;
    await _cacheComputers(
      items
          .map(
            (item) => item == computer
                ? Computer(
                    id: item.id,
                    name: item.name,
                    platform: item.platform,
                    key: item.key,
                    desktopId: item.desktopId,
                    desktopProof: item.desktopProof,
                    endpoints: _preferredEndpoints(endpoint, item.endpoints),
                  )
                : item,
          )
          .toList(),
    );
  }

  Future<void> _cacheComputers(List<Computer> computers) => _storage.write(
    key: _pairingKey('computers'),
    value: jsonEncode({'items': computers.map((item) => item.json).toList()}),
  );

  Future<List<Computer>> computers() async {
    try {
      return await _refreshComputers();
    } on http.ClientException {
      final cached = await cachedComputers();
      if (cached.isNotEmpty) return cached;
      rethrow;
    } on TimeoutException {
      final cached = await cachedComputers();
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<String> authorizeDesktop() async {
    final auth = await authorization();
    await _syncRemovals(auth);
    return auth;
  }

  Future<List<Computer>> _refreshComputers() async {
    final owner = accountId;
    final auth = await authorizeDesktop();
    final response = await _request('GET', '$_pocket/bindings', authorization: auth);
    if (owner != accountId) throw const RemoteError('login-required');
    final cached = await cachedComputers();
    final pendingKey = _pairingKey('pending-pair');
    final stored = await _storage.read(key: pendingKey);
    final pending = stored == null ? null : decode(stored);
    final computers = <Computer>[];
    for (final row in objects(response, 'items')) {
      final id = string(row, 'id');
      final key = string(row, 'desktopKey');
      final bindingKey = _pairingKey('binding.$id');
      final saved = await _storage.read(key: bindingKey);
      final scanned = pending?['id'] == id && pending?['desktopKey'] == key;
      if (saved != key && !scanned) continue;
      if (row['phoneKey'] != _phoneKey ||
          !await verify(key, string(row, 'desktopProof'), ['pocket-binding-v1', id, key, _phoneKey])) {
        continue;
      }
      if (scanned) {
        await _storage.write(key: bindingKey, value: key);
        await _storage.delete(key: pendingKey);
      }
      final previous = cached.where((item) => item.id == id && item.key == key).firstOrNull;
      computers.add(
        Computer(
          id: id,
          key: key,
          name: string(row, 'name'),
          platform: string(row, 'platform'),
          endpoints: previous?.endpoints ?? const [],
        ),
      );
    }
    if (owner != accountId) throw const RemoteError('login-required');
    final remoteKeys = computers.map((item) => item.key).toSet();
    computers.addAll(cached.where((item) => item.desktopProof != null && !remoteKeys.contains(item.key)));
    await _cacheComputers(computers);
    return List.unmodifiable(computers);
  }

  Future<void> forgetComputer(String id) async {
    await _storage.delete(key: _pairingKey('binding.$id'));
    await _cacheComputers((await cachedComputers()).where((item) => item.id != id).toList());
  }

  Future<void> removeComputer(String id) async {
    final items = await cachedComputers();
    final computer = items.where((item) => item.id == id).firstOrNull;
    await _queueRemoval(id);
    await forgetComputer(id);
    if (computer != null) unawaited(_removeLan(computer).catchError((Object _) {}));
    unawaited(authorization().then(_syncRemovals).catchError((Object _) {}));
  }

  Future<void> _queueRemoval(String id) async {
    final key = _pairingKey('removed');
    final removed = _removed(await _storage.read(key: key));
    await _storage.write(key: key, value: jsonEncode([...removed, id]));
  }

  List<String> _removed(String? raw) => raw == null ? [] : (jsonDecode(raw) as List).cast<String>();

  Future<void> _syncRemovals(String auth) async {
    final key = _pairingKey('removed');
    final removed = _removed(await _storage.read(key: key)).toSet();
    for (final id in removed) {
      await _request('DELETE', '$_pocket/bindings/$id', authorization: auth);
    }
    if (removed.isEmpty) return;
    final pending = _removed(await _storage.read(key: key)).where((id) => !removed.contains(id));
    await _storage.write(key: key, value: jsonEncode(pending.toList()));
  }

  Future<void> _removeLan(Computer computer) async {
    final signal = await openPocketLan(computer.endpoints, computer.key, verify);
    if (signal == null) return;
    final messages = StreamIterator(signal.messages);
    try {
      if (!await messages.moveNext().timeout(const Duration(seconds: 4))) return;
      final hello = decode(messages.current);
      if (hello['type'] != 'lan.challenge') return;
      final signature = await sign(['pocket-lan-remove-v1', computer.id, computer.key, string(hello, 'challenge')]);
      signal.send({'type': 'lan.remove', 'bindingId': computer.id, 'proof': signature});
      await messages.moveNext().timeout(const Duration(seconds: 4));
    } finally {
      signal.close();
      await messages.cancel();
    }
  }

  Future<String?> selectedComputer() => _storage.read(key: _pairingKey('selected'));

  Future<void> selectComputer(String? id) => _storage.write(key: _pairingKey('selected'), value: id);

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
      if (response.statusCode == 409 && details is Json && details['reason'] == 'pocket-phone-already-registered') {
        throw _RegisteredPhone(details);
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
