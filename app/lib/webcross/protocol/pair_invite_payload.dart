import 'dart:io';
import 'dart:typed_data';

import 'pocket_lan.dart';
import 'wire.dart';

class PairInvite {
  const PairInvite._(this.id, this.desktopKey, this.secret, this.publicInvite, this.localInvite, this.endpoint);

  final String id;
  final String desktopKey;
  final String secret;
  final bool publicInvite;
  final bool localInvite;
  final LanEndpoint? endpoint;

  factory PairInvite.parse(String raw) {
    const invalid = FormatException('Invalid WebCross pairing link');
    if (raw.length > 2048) throw invalid;
    final uri = Uri.parse(raw.trim());
    if ((uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.path != '/pocket/pair' ||
        uri.hasQuery ||
        uri.userInfo.isNotEmpty ||
        !uri.hasFragment) {
      throw invalid;
    }

    final fragment = uri.fragment;
    final bytes = Uint8List.fromList(decodeKey(fragment));
    if (bytes.length != 81 && bytes.length != 183 && bytes.length != 195) throw invalid;
    if (encodeKey(bytes) != fragment) throw invalid;
    final flags = bytes.first;
    if (flags < 1 || flags > 3) throw invalid;
    final local = flags & 2 != 0;
    if (!local && bytes.length != 81) throw invalid;
    if (bytes[7] >> 4 != 4 || bytes[9] >> 6 != 2) throw invalid;
    final hex = bytes.sublist(1, 17).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final id =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';

    LanEndpoint? endpoint;
    if (bytes.length > 81) {
      final address = InternetAddress.fromRawAddress(bytes.sublist(179));
      endpoint = LanEndpoint.fromJson({
        'host': address.address,
        'port': ByteData.sublistView(bytes).getUint16(81),
        'pin': encodeKey(bytes.sublist(83, 115)),
        'proof': encodeKey(bytes.sublist(115, 179)),
      });
    }
    return PairInvite._(
      id,
      encodeKey(bytes.sublist(17, 49)),
      encodeKey(bytes.sublist(49, 81)),
      flags & 1 != 0,
      local,
      endpoint,
    );
  }
}
