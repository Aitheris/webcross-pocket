import 'package:dsh_client/dsh_client.dart';

const lensCatalogId = 'https://github.com/pye52/dsh-lens/catalogs/data/v1';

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
  final _galleries = <String, Map<String, Map<String, dynamic>>>{};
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
      if (event.type != 'plugin:dsh-lens/surface') continue;
      final id = data['surfaceId'];
      if (id is! String) continue;
      if (data['messages'] case final List messages) {
        for (final message in messages) {
          _readGallery(id, message);
        }
      }
      if (data['final'] != true) continue;
      final snapshot = data['snapshot'];
      if (snapshot == null) {
        // A completed deletion has no snapshot. Its delta arrived before the final event.
        _galleries.remove(id);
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
        cards[owner] = LensCard(
          id,
          event.seq,
          _restoreGalleries(id, snapshot),
          display?.collapse ?? false,
          display?.lead ?? '',
        );
      }
    }
  }

  // The shared snapshot flattens galleries to text. Keep their structured items from the original deltas.
  void _readGallery(String id, dynamic message) {
    final payload = switch (message) {
      {'createSurface': final Map value} => value,
      {'updateComponents': final Map value} => value,
      _ => null,
    };
    if (payload == null || payload['surfaceId'] != id) return;
    if (message is Map && message.containsKey('createSurface')) _galleries.remove(id);
    if (payload['components'] case final List nodes) {
      for (final node in nodes) {
        if (node is! Map || node['id'] is! String) continue;
        final key = node['id'] as String;
        _galleries[id]?.remove(key);
        if (node case {'component': 'ImageGallery', 'props': {'items': final List items}}) {
          if (items.isEmpty || !items.every(_workspaceImage)) continue;
          (_galleries[id] ??= {})[key] = {
            'id': key,
            'component': 'ImageGallery',
            '@catalogId': lensCatalogId,
            'items': items,
          };
        }
      }
    }
  }

  Map<String, dynamic> _restoreGalleries(String id, Map<String, dynamic> snapshot) {
    final galleries = _galleries[id];
    if (galleries == null || galleries.isEmpty) return snapshot;
    final surface = snapshot['createSurface'] as Map;
    final nodes = surface['components'];
    if (nodes is! List) return snapshot;
    return {
      ...snapshot,
      'createSurface': <String, dynamic>{
        ...surface.cast<String, dynamic>(),
        'components': [
          for (final node in nodes)
            if (node case {'component': 'Text', 'id': final String key}) galleries[key] ?? node else node,
        ],
      },
    };
  }
}

bool _workspaceImage(dynamic item) {
  if (item is! Map || item['path'] is! String) return false;
  final path = item['path'] as String;
  if (RegExp(r'^(?![a-zA-Z]:[/\\])[a-zA-Z][\w+.-]*:|^[/\\]{2}').hasMatch(path)) return false;
  return RegExp(r'\.(png|jpe?g|gif|webp|avif|bmp)$', caseSensitive: false).hasMatch(path);
}
