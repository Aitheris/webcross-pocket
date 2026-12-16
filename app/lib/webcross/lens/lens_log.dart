import 'package:dsh_client/dsh_client.dart';

class LensCard {
  LensCard(this.id, this.seq, this.message, this.collapse, this.lead) {
    if (message['createSurface'] case {'components': final List components}) {
      final labels = <String, String>{};
      final choices = <String>{};
      for (final node in components) {
        switch (node) {
          case {'component': 'Text', 'id': final String id, 'text': final String text}:
            labels[id] = text;
          case {'component': 'ChoicePicker', 'value': {'@path': final String path}}:
            choices.add(path);
        }
      }
      for (final node in components) {
        if (node case {
          'component': 'Button',
          'id': final String source,
          'child': final String child,
          'action': {'event': {'context': final Map<String, dynamic> bindings}},
        }) {
          final keys = <String>{};
          for (final entry in bindings.entries) {
            if (entry.value case {'@path': final String path} when choices.contains(path)) keys.add(entry.key);
          }
          actions[source] = (label: labels[child], choices: keys);
        }
      }
    }
  }

  final actions = <String, ({String? label, Set<String> choices})>{};
  final String id;
  final int seq;
  final Map<String, dynamic> message;
  final bool collapse;
  final String lead;
}

final _logs = Expando<LensLog>();

class LensLog {
  final _owners = <String, int>{};
  final _display = <int, ({bool collapse, String lead})>{};
  final cards = <int, LensCard>{};
  int _epoch = -1;
  int _seq = -1;

  static LensLog read(Iterable<SessionLogEvent> events) {
    if (events is! SessionLogView) return LensLog()..addAll(events);
    var log = _logs[events];
    if (log == null || log._epoch != events.epoch) {
      log = LensLog().._epoch = events.epoch;
      _logs[events] = log;
    }
    log.addAll(events.eventsAfter(log._seq));
    return log;
  }

  void addAll(Iterable<SessionLogEvent> events) {
    for (final event in events) {
      _seq = event.seq;
      if (event is! UnknownEvent) continue;
      final data = event.data;
      final target = data['targetMessageSeq'];
      if (event.type == 'plugin:dsh-lens/display-override' && target is int) {
        _display[target] = (
          collapse: data['mode'] == 'collapse',
          lead: switch (data['leadText']) {
            final String text => text,
            _ => '',
          },
        );
      }
      if (event.type != 'plugin:dsh-lens/surface' || data['final'] != true) continue;
      final id = data['surfaceId'];
      if (id is! String) continue;
      final snapshot = data['snapshot'];
      if (snapshot == null) {
        // A completed deletion has no snapshot. Its delta arrived before the final event.
        cards.remove(_owners.remove(id));
        continue;
      }
      if (snapshot is! Map<String, dynamic> || snapshot['version'] != '1.0') continue;
      if (snapshot['createSurface'] case {'surfaceId': final String sid} when sid == id) {
        // Patches keep the card at its original assistant message.
        final owner = _owners[id] ?? target;
        if (owner is! int) continue;
        final display = _display[owner];
        _owners[id] = owner;
        cards[owner] = LensCard(id, event.seq, snapshot, display?.collapse ?? false, display?.lead ?? '');
      }
    }
  }
}
