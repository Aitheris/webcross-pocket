import 'dart:async';
import 'dart:io';

import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/protocol/pocket_lan.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LAN candidates use normalized addresses and keep interface scopes distinct', () {
    expect(samePocketAddress('[FD00:0:0:0:0:0:0:1]', 'fd00::1'), isTrue);
    expect(samePocketAddress('::ffff:c0a8:101', '192.168.1.1'), isTrue);
    expect(samePocketAddress('fe80::1%2', 'fe80::1%3'), isFalse);
    expect(pocketLanCandidate('candidate:1 1 udp 1 x.local 9000 typ host', 'fd00::1'), isNull);
    expect(pocketLanCandidate('candidate:1 1 udp 1 fd00::1 9000 typ srflx', 'fd00::1'), isNull);
  });

  test('a stalled TLS handshake releases the accepted socket', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closed = Completer<void>();
    addTearDown(listener.close);
    listener.listen((socket) {
      addTearDown(socket.destroy);
      socket.listen((_) {}, onDone: closed.complete);
    });
    final endpoint = LanEndpoint.fromJson({
      'host': listener.address.address,
      'port': listener.port,
      'pin': encodeKey(randomBytes(32)),
    });
    final result = await openPocketLan([endpoint], encodeKey(randomBytes(32)), (_, _, _) async => false);
    expect(result, isNull);
    await closed.future.timeout(const Duration(seconds: 2));
  });

  for (final (code, reason, failure) in [
    (403, '', DesktopLinkFailure.disabled),
    (4001, 'expired', DesktopLinkFailure.authentication),
    (4003, 'session-replaced', DesktopLinkFailure.replaced),
    (4003, 'session-revoked', DesktopLinkFailure.authentication),
    (4004, 'pocket-disabled', DesktopLinkFailure.disabled),
  ]) {
    test('signal failure $code $reason preserves the binding', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (code == 403) {
          request.response.statusCode = code;
          await request.response.close();
          return;
        }
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((_) {});
        await socket.close(code, reason);
      });
      final link = DesktopLink(
        computer: Computer(id: newWireId(), key: encodeKey(randomBytes(32)), name: 'test', platform: 'macos'),
        origin: Uri.http('127.0.0.1:${server.port}'),
        authorize: () async => 'test',
        sign: (_) async => 'test',
        verify: (_, _, _) async => false,
        route: DesktopRoute.publicDirect,
      );
      addTearDown(link.close);
      await expectLater(link.open(), throwsA(failure));
      expect(identical(link.close(), link.close()), isTrue);
    });
  }
}
