import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/services/local_proxy_server.dart';

void main() {
  group('LocalProxyServer', () {
    late ServerSocket echoServer;
    late StreamSubscription<Socket> echoSubscription;
    late LocalProxyServer proxy;

    setUp(() async {
      echoServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      echoSubscription = echoServer.listen((socket) {
        socket.listen(socket.add, onDone: socket.close);
      });
      proxy = LocalProxyServer(
        httpPort: 0,
        socksPort: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      await proxy.start();
    });

    tearDown(() async {
      await proxy.stop();
      await echoSubscription.cancel();
      await echoServer.close();
    });

    test('HTTP CONNECT relays a TCP stream', () async {
      final client = await Socket.connect(
        InternetAddress.loopbackIPv4,
        proxy.boundHttpPort!,
      );
      addTearDown(client.destroy);
      final reader = _TestSocketReader(client);
      addTearDown(reader.cancel);

      client.add(utf8.encode(
        'CONNECT 127.0.0.1:${echoServer.port} HTTP/1.1\r\n'
        'Host: 127.0.0.1:${echoServer.port}\r\n\r\n',
      ));
      await client.flush();
      final response = utf8.decode((await reader.readUntilHeader())!);
      expect(response, startsWith('HTTP/1.1 200'));

      client.add(utf8.encode('ping'));
      await client.flush();
      expect(utf8.decode((await reader.readExact(4))!), 'ping');
    });

    test('SOCKS5 CONNECT relays an IPv4 TCP stream', () async {
      final client = await Socket.connect(
        InternetAddress.loopbackIPv4,
        proxy.boundSocksPort!,
      );
      addTearDown(client.destroy);
      final reader = _TestSocketReader(client);
      addTearDown(reader.cancel);

      client.add(const [5, 1, 0]);
      await client.flush();
      expect(await reader.readExact(2), [5, 0]);

      final port = echoServer.port;
      client.add([5, 1, 0, 1, 127, 0, 0, 1, port >> 8, port & 255]);
      await client.flush();
      final reply = await reader.readExact(10);
      expect(reply, isNotNull);
      expect(reply!.take(4), [5, 0, 0, 1]);

      client.add(utf8.encode('pong'));
      await client.flush();
      expect(utf8.decode((await reader.readExact(4))!), 'pong');
    });
  });
}

class _TestSocketReader {
  _TestSocketReader(Socket socket)
      : _iterator = StreamIterator<List<int>>(socket);

  final StreamIterator<List<int>> _iterator;
  final List<int> _buffer = <int>[];

  Future<List<int>?> readExact(int length) async {
    while (_buffer.length < length) {
      if (!await _iterator.moveNext()) return null;
      _buffer.addAll(_iterator.current);
    }
    final result = _buffer.sublist(0, length);
    _buffer.removeRange(0, length);
    return result;
  }

  Future<List<int>?> readUntilHeader() async {
    const marker = [13, 10, 13, 10];
    while (true) {
      for (var i = 0; i <= _buffer.length - marker.length; i++) {
        var matches = true;
        for (var j = 0; j < marker.length; j++) {
          if (_buffer[i + j] != marker[j]) {
            matches = false;
            break;
          }
        }
        if (matches) {
          final end = i + marker.length;
          final header = _buffer.sublist(0, end);
          _buffer.removeRange(0, end);
          return header;
        }
      }
      if (!await _iterator.moveNext()) return null;
      _buffer.addAll(_iterator.current);
    }
  }

  Future<void> cancel() => _iterator.cancel();
}
