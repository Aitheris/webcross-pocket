import '../protocol/pocket_lan.dart';
import '../protocol/wire.dart';

export '../protocol/pair_invite_payload.dart' show PairInvite;

class AccountDeletionOptions {
  AccountDeletionOptions.fromJson(Json json)
    : email = string(json, 'email'),
      desktops = field<int>(json, 'desktops'),
      bindings = field<int>(json, 'bindings');

  final String email;
  final int desktops;
  final int bindings;
}

class SignedInDesktop {
  SignedInDesktop.fromJson(Json json)
    : id = string(json, 'id'),
      name = string(json, 'name'),
      platform = string(json, 'platform');

  final String id;
  final String name;
  final String platform;
}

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
    'endpoints': endpoints.where((e) => !e.requiresScope).map((endpoint) => endpoint.json).toList(),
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

class PairClaim {
  const PairClaim.pending(this.id, DateTime deadline) : expiresAt = deadline;
  const PairClaim.confirmed(this.id) : expiresAt = null;

  final String id;
  final DateTime? expiresAt;
}
