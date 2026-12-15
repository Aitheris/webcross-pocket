import 'dart:convert';

import '../../usage/usage_ledger.dart' show usageDay, usageIidLifetime;
import '../protocol/wire.dart';

enum PocketMetric {
  pairingSuccess,
  pairingFailure,
  connectionSuccess,
  connectionFailure,
  lanConnections,
  remoteConnections,
  chatTurns,
  browserPreviews,
  browserControls,
}

class PocketDay {
  PocketDay(this.day, this.usageId, this.platform, this.appVersion, this.osVersion);

  final String day;
  final String usageId;
  final String platform;
  final String appVersion;
  final int osVersion;
  final counts = {for (final metric in PocketMetric.values) metric: 0};

  factory PocketDay.parse(Json row) {
    final result = PocketDay(
      string(row, 'day'),
      string(row, 'usageId'),
      string(row, 'platform'),
      string(row, 'appVersion'),
      field<int>(row, 'osVersion'),
    );
    final saved = object(row['counts']);
    for (final metric in PocketMetric.values) {
      result.counts[metric] = field<int>(saved, metric.name);
    }
    return result;
  }

  Json toJson() => {
    'day': day,
    'usageId': usageId,
    'platform': platform,
    'appVersion': appVersion,
    'osVersion': osVersion,
    'counts': {for (final entry in counts.entries) entry.key.name: entry.value},
  };
}

class PocketLedger {
  PocketLedger();
  final days = <String, PocketDay>{};
  DateTime? _since;
  String? _id;

  factory PocketLedger.parse(String raw) {
    final data = decode(raw);
    final ledger = PocketLedger();
    for (final row in objects(data, 'days')) {
      final report = PocketDay.parse(row);
      ledger.days[report.day] = report;
    }
    ledger._id = string(data, 'id');
    ledger._since = DateTime.parse(string(data, 'since'));
    return ledger;
  }

  String encode() => jsonEncode({'since': _since!.toIso8601String(), 'id': _id, 'days': days.values.toList()});

  PocketDay today(DateTime utc, String platform, String version, int os) {
    final day = usageDay(utc);
    final oldest = usageDay(utc.subtract(const Duration(days: 7)));
    days.removeWhere((key, _) => key.compareTo(oldest) < 0);
    return days.putIfAbsent(day, () {
      final start = DateTime.utc(utc.year, utc.month, utc.day);
      if (_since == null || start.difference(_since!) >= usageIidLifetime) {
        _id = newWireId();
        _since = start;
      }
      return PocketDay(day, _id!, platform, version, os);
    });
  }
}
