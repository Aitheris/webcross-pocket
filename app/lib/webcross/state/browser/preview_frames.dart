import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../desktop/browser_models.dart';
import '../../desktop/desktop_repository.dart';
import '../../protocol/wire.dart';

/// A single ordered stream holds at most one unacknowledged image.
class PreviewFrames {
  PreviewFrames(this.repository, this.onFrame, this.onFailure);

  final DesktopRepository repository;
  final void Function(PreviewFrame) onFrame;
  final void Function() onFailure;
  final id = newWireId();
  StreamSubscription<Uint8List>? _subscription;
  Timer? _frameExpiry;
  PreviewFrame? _displaying;
  BytesBuilder? _incoming;
  int _incomingIndex = 0;
  int _incomingCount = 0;
  int _incomingSequence = 0;
  int _lastFrameSequence = 0;

  Future<void> open(String fleetId, String pageId) async {
    _subscription = repository.link.previewFrames.listen(_receiveFrame);
    try {
      final accepted = await repository.openFrames(fleetId, pageId, id);
      if (_subscription == null) return;
      if (accepted) {
        _progress();
        return;
      }
    } on Exception {
      if (_subscription == null) return;
    }
    onFailure();
  }

  void _progress() {
    _frameExpiry?.cancel();
    _frameExpiry = Timer(const Duration(seconds: 8), onFailure);
  }

  void displayed(PreviewFrame frame) {
    if (_displaying != frame || _subscription == null) return;
    _displaying = null;
    unawaited(
      repository.link.acknowledgePreview(id, _lastFrameSequence).catchError((Object _) {
        if (_subscription != null) onFailure();
      }),
    );
  }

  void _receiveFrame(Uint8List bytes) {
    if (_subscription == null || _displaying != null || bytes.length <= 52 || bytes.length > 16 * 1024 + 52) {
      return;
    }
    if (ascii.decode(bytes.sublist(0, 36), allowInvalid: true) != id) return;
    final header = ByteData.sublistView(bytes);
    final sequence = header.getUint32(36);
    final time = header.getFloat64(40);
    final index = header.getUint16(48);
    final count = header.getUint16(50);
    if (count < 1 ||
        count > 16 ||
        index >= count ||
        !time.isFinite ||
        time < 0 ||
        time > 8640000000000000 ||
        sequence <= _lastFrameSequence) {
      return;
    }
    if (index == 0 && _incoming == null) {
      _incoming = BytesBuilder(copy: false);
      _incomingIndex = 0;
      _incomingCount = count;
      _incomingSequence = sequence;
    }
    final incoming = _incoming;
    if (incoming == null || count != _incomingCount || sequence != _incomingSequence || index != _incomingIndex) {
      return;
    }
    if (_frameExpiry != null) _progress();
    _incomingIndex++;
    incoming.add(Uint8List.sublistView(bytes, 52));
    if (index + 1 != count) return;
    _incoming = null;
    _lastFrameSequence = sequence;
    final frame = PreviewFrame(incoming.takeBytes(), DateTime.fromMillisecondsSinceEpoch(time.toInt()));
    _displaying = frame;
    onFrame(frame);
  }

  void close() {
    _frameExpiry?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _incoming = null;
    _displaying = null;
    unawaited(repository.closeFrames(id));
  }
}
