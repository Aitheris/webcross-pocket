import '../protocol/wire.dart';

class AccountDeletionOptions {
  AccountDeletionOptions.fromJson(Json json)
    : email = string(json, 'email'),
      desktops = field<int>(json, 'desktops'),
      phones = field<int>(json, 'phones');

  final String email;
  final int desktops;
  final int phones;
}

class SignedInDevice {
  SignedInDevice.fromJson(Json json)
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
    this.online = true,
    this.occupiedBy,
    this.connectionId,
  });
  factory Computer.fromJson(Json json) => Computer(
    id: string(json, 'id'),
    name: string(json, 'name'),
    platform: string(json, 'platform'),
    online: field<bool>(json, 'online'),
    occupiedBy: json.containsKey('connectionId') ? string(json, 'occupiedBy') : null,
    connectionId: json.containsKey('connectionId') ? string(json, 'connectionId') : null,
  );
  final String id;
  final String name;
  final String platform;
  final bool online;
  final String? occupiedBy;
  final String? connectionId;
  bool get available => online && connectionId == null;

  @override
  bool operator ==(Object other) => other is Computer && other.id == id;
  @override
  int get hashCode => id.hashCode;
}
