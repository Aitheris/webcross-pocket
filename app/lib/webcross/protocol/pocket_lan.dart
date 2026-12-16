import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show MethodChannel;

import 'wire.dart';

const _app = MethodChannel('dsh/app');

InternetAddress? _address(String raw) {
  final text = raw.trim();
  final host = text.startsWith('[') && text.endsWith(']') ? text.substring(1, text.length - 1) : text;
  final address = InternetAddress.tryParse(host.split('%').first);
  if (address == null) return null;
  final bytes = address.rawAddress;
  if (bytes.length == 16 && bytes.take(10).every((b) => b == 0) && bytes[10] == 255 && bytes[11] == 255) {
    return InternetAddress.fromRawAddress(bytes.sublist(12));
  }
  return InternetAddress.fromRawAddress(bytes);
}

bool _linkLocal(InternetAddress ip) {
  final b = ip.rawAddress;
  return b.length == 16 && b[0] == 0xfe && (b[1] & 0xc0) == 0x80;
}

bool samePocketAddress(String a, String b) {
  final ip = _address(a);
  if (ip == null || ip != _address(b)) return false;
  if (!_linkLocal(ip) || !a.contains('%') || !b.contains('%')) return true;
  return a.split('%').last.replaceAll(']', '') == b.split('%').last.replaceAll(']', '');
}

Future<bool> isPocketLanPath(List<Json> stats) async {
  final selected = stats
      .where((r) => r['type'] == 'transport')
      .map((r) => r['selectedCandidatePairId'])
      .nonNulls
      .firstOrNull;
  if (selected == null) return false;
  Json? row(Object? id) => stats.where((r) => r['id'] == id).firstOrNull;
  final pair = row(selected);
  if (pair == null || pair['state'] != 'succeeded') return false;
  final local = row(pair['localCandidateId']);
  final remote = row(pair['remoteCandidateId']);
  if (local?['candidateType'] != 'host' || remote?['candidateType'] != 'host') return false;
  final a = _address((local?['address'] ?? local?['ip'] ?? '').toString());
  final b = _address((remote?['address'] ?? remote?['ip'] ?? '').toString());
  if (a == null || b == null || a.type != b.type) return false;
  if (_linkLocal(a)) return false;
  final bits = await _app.invokeMethod<int>('pocketPrefix', a.rawAddress);
  if (bits == null || bits <= 0 || bits > a.rawAddress.length * 8) return false;
  final left = a.rawAddress;
  final right = b.rawAddress;
  for (var i = 0; i * 8 < bits; i++) {
    final shift = max(0, 8 * (i + 1) - bits);
    if ((left[i] >> shift) != (right[i] >> shift)) return false;
  }
  return true;
}
