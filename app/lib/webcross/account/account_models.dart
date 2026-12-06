import '../protocol/pair_invite_payload.dart';
import '../protocol/pocket_lan.dart';
import '../protocol/wire.dart';

final _bindingId = RegExp(r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$');

class AccountDeletionOptions {
  AccountDeletionOptions.fromJson(Json json)
    : requiresPassword = field<bool>(json, 'requiresPassword'),
      providers = List.unmodifiable((json['providers'] as List? ?? const []).cast<String>()),
      supportEmail = field<String?>(json, 'supportEmail');

  final bool requiresPassword;
  final List<String> providers;
  final String? supportEmail;
}

typedef AccountDeletionOAuthProof = ({String attemptId, String verifier});

class Computer {
  const Computer({
    required this.id,
    required this.name,
    required this.platform,
    required this.key,
    this.endpoints = const [],
    this.desktopId,
    this.desktopProof,
  });

  factory Computer.fromJson(Json json) => Computer(
    id: string(json, 'id'),
    name: string(json, 'name'),
    platform: string(json, 'platform'),
    key: string(json, 'desktopKey'),
    desktopId: json['desktopId'] as String?,
    desktopProof: json['desktopProof'] as String?,
    endpoints: objects(json, 'endpoints').map(LanEndpoint.fromJson).toList(),
  );

  Json get json => {
    'id': id,
    'name': name,
    'platform': platform,
    'desktopKey': key,
    'desktopId': desktopId,
    'desktopProof': desktopProof,
    'endpoints': endpoints.map((endpoint) => endpoint.json).toList(),
  };

  final String id;
  final String name;
  final String platform;
  final String key;
  final String? desktopId;
  final String? desktopProof;
  final List<LanEndpoint> endpoints;

  @override
  bool operator ==(Object other) => other is Computer && other.id == id && other.key == key;

  @override
  int get hashCode => Object.hash(id, key);
}

class PairInvite {
  const PairInvite._(this.id, this.desktopKey, this.secret, this.endpoints, this.publicInvite);

  factory PairInvite.parse(String raw) {
    if (raw.length > 2048) throw const FormatException('无效的 WebCross 配对链接');
    final uri = Uri.parse(raw.trim());
    if ((uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.path != '/pocket/pair' ||
        uri.hasQuery ||
        uri.userInfo.isNotEmpty ||
        !uri.hasFragment) {
      throw const FormatException('无效的 WebCross 配对链接');
    }
    final json = decodePairInvitePayload(uri.fragment);
    final id = string(json, 'id');
    final key = string(json, 'desktopKey');
    final secret = string(json, 'secret');
    if (json['type'] != 'webcross-pocket-v1' || !_bindingId.hasMatch(id) || !_isKey(key) || !_isKey(secret)) {
      throw const FormatException('无效的 WebCross 配对链接');
    }
    final publicInvite = json['publicInvite'];
    if (publicInvite is! bool) throw const FormatException('无效的 WebCross 配对链接');
    final endpoints = objects(json, 'endpoints').take(4).map(LanEndpoint.fromJson).toList();
    if (!publicInvite && endpoints.isEmpty) throw const FormatException('无效的 WebCross 配对链接');
    return PairInvite._(id, key, secret, endpoints, publicInvite);
  }

  final String id;
  final String desktopKey;
  final String secret;
  final List<LanEndpoint> endpoints;
  final bool publicInvite;
}

bool _isKey(String value) {
  if (value.length != 43) return false;
  final bytes = decodeKey(value);
  return bytes.length == 32 && encodeKey(bytes) == value;
}

class PairClaim {
  const PairClaim(this.id, this.expiresAt, {this.local = false});

  final String id;
  final DateTime expiresAt;
  final bool local;
}
