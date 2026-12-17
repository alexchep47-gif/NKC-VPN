import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Local TCP proxy listeners. Outbound sockets use the app's Android VPN routes.
/// This is an explicit proxy, not transparent hotspot NAT or UDP forwarding.
class LocalProxyServer {
  LocalProxyServer({
    required this.httpPort,
    required this.socksPort,
    required InternetAddress bindAddress,
  }) : _bindAddress = bindAddress;

  final int httpPort;
  final int socksPort;
  final InternetAddress _bindAddress;
  ServerSocket? _httpServer;
  ServerSocket? _socksServer;
  final Set<Socket> _clients = <Socket>{};
  bool _cancelStart = false;

  bool get isRunning => _httpServer != null && _socksServer != null;
  int? get boundHttpPort => _httpServer?.port;
  int? get boundSocksPort => _socksServer?.port;

  Future<void> start() async {
    if (isRunning) return;
    _cancelStart = false;
    ServerSocket? http;
    ServerSocket? socks;
    try {
      http = await ServerSocket.bind(_bindAddress, httpPort);
      if (_cancelStart) {
        await http.close();
        return;
      }
      socks = await ServerSocket.bind(_bindAddress, socksPort);
      if (_cancelStart) {
        await http.close();
        await socks.close();
        return;
      }
      _httpServer = http;
      _socksServer = socks;
      http.listen((client) {
        if (!_isLocalClient(client.remoteAddress)) {
          client.destroy();
          return;
        }
        _clients.add(client);
        unawaited(_handleHttp(client));
      });
      socks.listen((client) {
        if (!_isLocalClient(client.remoteAddress)) {
          client.destroy();
          return;
        }
        _clients.add(client);
        unawaited(_handleSocks(client));
      });
    } catch (_) {
      await http?.close();
      await socks?.close();
      _httpServer = null;
      _socksServer = null;
      rethrow;
    }
  }

  Future<void> stop() async {
    _cancelStart = true;
    final http = _httpServer;
    final socks = _socksServer;
    _httpServer = null;
    _socksServer = null;
    await http?.close();
    await socks?.close();
    for (final client in _clients.toList()) {
      client.destroy();
    }
    _clients.clear();
  }

  Future<void> _handleHttp(Socket client) async {
    final reader = _BufferedSocketReader(client);
    Socket? upstream;
    StreamSubscription<List<int>>? upstreamSubscription;
    final upstreamClosed = Completer<void>();
    var tunnelEstablished = false;
    try {
      final headerBytes = await reader.readUntil(
        const [13, 10, 13, 10],
        maximumBytes: 32768,
      );
      if (headerBytes == null) return;
      final request = _parseHttpRequest(headerBytes);
      upstream = await _connectUpstream(request.host, request.port);
      if (request.isConnect) {
        client.add(utf8.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
        await client.flush();
      } else {
        upstream.add(request.forwardedHeader);
      }
      final initialData = reader.takePending();
      if (initialData.isNotEmpty) upstream.add(initialData);
      tunnelEstablished = true;
      upstreamSubscription = upstream.listen(
        (data) => _safeAdd(client, data),
        onError: (Object _, StackTrace __) {
          if (!upstreamClosed.isCompleted) upstreamClosed.complete();
          client.destroy();
        },
        onDone: () {
          if (!upstreamClosed.isCompleted) upstreamClosed.complete();
          client.destroy();
        },
        cancelOnError: true,
      );
      await reader.pipeTo(upstream);
      await upstream.flush();
      await upstream.close();
      await upstreamClosed.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () {},
      );
    } catch (_) {
      if (!tunnelEstablished) {
        _safeAdd(
          client,
          utf8.encode('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n'),
        );
      }
    } finally {
      await upstreamSubscription?.cancel();
      await reader.cancel();
      upstream?.destroy();
      client.destroy();
      _clients.remove(client);
    }
  }

  Future<void> _handleSocks(Socket client) async {
    final reader = _BufferedSocketReader(client);
    Socket? upstream;
    StreamSubscription<List<int>>? upstreamSubscription;
    final upstreamClosed = Completer<void>();
    try {
      final greeting = await reader.readExact(2);
      if (greeting == null || greeting[0] != 5) return;
      final methods = await reader.readExact(greeting[1]);
      if (methods == null || !methods.contains(0)) {
        client.add(const [5, 255]);
        await client.flush();
        return;
      }
      client.add(const [5, 0]);
      await client.flush();

      final request = await reader.readExact(4);
      if (request == null || request[0] != 5 || request[2] != 0) return;
      if (request[1] != 1) {
        await _sendSocksReply(client, 7);
        return;
      }

      String host;
      if (request[3] == 1) {
        final address = await reader.readExact(4);
        if (address == null) return;
        host =
            InternetAddress.fromRawAddress(Uint8List.fromList(address)).address;
      } else if (request[3] == 3) {
        final length = await reader.readExact(1);
        if (length == null) return;
        final address = await reader.readExact(length[0]);
        if (address == null) return;
        host = utf8.decode(address, allowMalformed: false);
      } else if (request[3] == 4) {
        final address = await reader.readExact(16);
        if (address == null) return;
        host =
            InternetAddress.fromRawAddress(Uint8List.fromList(address)).address;
      } else {
        await _sendSocksReply(client, 8);
        return;
      }
      final portBytes = await reader.readExact(2);
      if (portBytes == null) return;
      final port = (portBytes[0] << 8) | portBytes[1];
      if (port == 0) {
        await _sendSocksReply(client, 1);
        return;
      }

      try {
        upstream = await _connectUpstream(host, port);
      } on SocketException {
        await _sendSocksReply(client, 5);
        return;
      } on TimeoutException {
        await _sendSocksReply(client, 4);
        return;
      }
      await _sendSocksReply(client, 0);
      final initialData = reader.takePending();
      if (initialData.isNotEmpty) upstream.add(initialData);
      upstreamSubscription = upstream.listen(
        (data) => _safeAdd(client, data),
        onError: (Object _, StackTrace __) {
          if (!upstreamClosed.isCompleted) upstreamClosed.complete();
          client.destroy();
        },
        onDone: () {
          if (!upstreamClosed.isCompleted) upstreamClosed.complete();
          client.destroy();
        },
        cancelOnError: true,
      );
      await reader.pipeTo(upstream);
      await upstream.flush();
      await upstream.close();
      await upstreamClosed.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () {},
      );
    } catch (_) {
      // Malformed or prematurely closed clients are simply disconnected.
    } finally {
      await upstreamSubscription?.cancel();
      await reader.cancel();
      upstream?.destroy();
      client.destroy();
      _clients.remove(client);
    }
  }

  Future<void> _sendSocksReply(Socket client, int code) async {
    client.add([5, code, 0, 1, 0, 0, 0, 0, 0, 0]);
    await client.flush();
  }

  Future<Socket> _connectUpstream(String host, int port) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      if (literal.type != InternetAddressType.IPv4) {
        throw const SocketException('Only IPv4 is routed through this VPN.');
      }
      return Socket.connect(
        literal,
        port,
        timeout: const Duration(seconds: 12),
      );
    }
    final addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.IPv4,
    );
    if (addresses.isEmpty) {
      throw const SocketException('No IPv4 address found.');
    }
    SocketException? lastError;
    for (final address in addresses) {
      try {
        return await Socket.connect(
          address,
          port,
          timeout: const Duration(seconds: 12),
        );
      } on SocketException catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? const SocketException('Could not connect to target.');
  }

  _HttpProxyRequest _parseHttpRequest(List<int> bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.split('\r\n');
    if (lines.length < 2) throw const FormatException('Invalid proxy request');
    final start = lines.first.split(' ');
    if (start.length < 3) throw const FormatException('Invalid request line');
    final method = start[0].toUpperCase();
    if (method == 'CONNECT') {
      final authority = _parseAuthority(start[1], defaultPort: 443);
      return _HttpProxyRequest(
        host: authority.$1,
        port: authority.$2,
        isConnect: true,
        forwardedHeader: const [],
      );
    }

    final uri = Uri.tryParse(start[1]);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      throw const FormatException('Absolute HTTP proxy URL required');
    }
    final target = '${uri.path.isEmpty ? '/' : uri.path}'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
    final forwardedLines = <String>['${start[0]} $target ${start[2]}'];
    for (final line in lines.skip(1)) {
      if (line.isEmpty) break;
      final name = line.split(':').first.toLowerCase();
      if (name == 'proxy-connection' || name == 'proxy-authorization') continue;
      if (name == 'connection') continue;
      forwardedLines.add(line);
    }
    forwardedLines.add('Connection: close');
    final forwarded = utf8.encode('${forwardedLines.join('\r\n')}\r\n\r\n');
    return _HttpProxyRequest(
      host: uri.host,
      port: uri.port == 0 ? 80 : uri.port,
      isConnect: false,
      forwardedHeader: forwarded,
    );
  }

  (String, int) _parseAuthority(String value, {required int defaultPort}) {
    String host;
    String portText;
    if (value.startsWith('[')) {
      final close = value.indexOf(']');
      if (close < 0) {
        throw const FormatException('Invalid IPv6 proxy authority');
      }
      host = value.substring(1, close);
      portText = close + 1 < value.length && value[close + 1] == ':'
          ? value.substring(close + 2)
          : '$defaultPort';
    } else {
      final colon = value.lastIndexOf(':');
      if (colon > 0 && value.indexOf(':') == colon) {
        host = value.substring(0, colon);
        portText = value.substring(colon + 1);
      } else {
        host = value;
        portText = '$defaultPort';
      }
    }
    final port = int.tryParse(portText);
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      throw const FormatException('Invalid proxy host or port');
    }
    return (host, port);
  }

  void _safeAdd(Socket socket, List<int> data) {
    try {
      socket.add(data);
    } on SocketException {
      // Client disconnected while the upstream was sending data.
    } on StateError {
      // Socket already closed.
    }
  }

  bool _isLocalClient(InternetAddress address) {
    if (address.isLoopback) return _bindAddress.isLoopback;
    if (address.type != InternetAddressType.IPv4) return false;
    final octets = address.rawAddress;
    final first = octets[0];
    final second = octets[1];
    return first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168) ||
        (first == 169 && second == 254) ||
        (first == 100 && second >= 64 && second <= 127);
  }
}

class _HttpProxyRequest {
  const _HttpProxyRequest({
    required this.host,
    required this.port,
    required this.isConnect,
    required this.forwardedHeader,
  });

  final String host;
  final int port;
  final bool isConnect;
  final List<int> forwardedHeader;
}

class _BufferedSocketReader {
  _BufferedSocketReader(Socket socket)
      : _iterator = StreamIterator<List<int>>(socket);

  final StreamIterator<List<int>> _iterator;
  final List<int> _pending = <int>[];
  bool _cancelled = false;

  Future<List<int>?> readUntil(List<int> delimiter,
      {required int maximumBytes}) async {
    while (true) {
      final index = _indexOf(_pending, delimiter);
      if (index >= 0) {
        final end = index + delimiter.length;
        final result = _pending.sublist(0, end);
        final remainder = _pending.sublist(end);
        _pending
          ..clear()
          ..addAll(remainder);
        return result;
      }
      if (_pending.length > maximumBytes) {
        throw const FormatException('Proxy request header too large');
      }
      if (!await _iterator.moveNext()) return null;
      _pending.addAll(_iterator.current);
    }
  }

  Future<List<int>?> readExact(int count) async {
    while (_pending.length < count) {
      if (!await _iterator.moveNext()) return null;
      _pending.addAll(_iterator.current);
    }
    final result = _pending.sublist(0, count);
    final remainder = _pending.sublist(count);
    _pending
      ..clear()
      ..addAll(remainder);
    return result;
  }

  List<int> takePending() {
    final result = List<int>.of(_pending);
    _pending.clear();
    return result;
  }

  Future<void> pipeTo(Socket destination) async {
    if (_pending.isNotEmpty) destination.add(takePending());
    while (await _iterator.moveNext()) {
      destination.add(_iterator.current);
    }
  }

  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    await _iterator.cancel();
  }

  int _indexOf(List<int> haystack, List<int> needle) {
    if (needle.isEmpty || haystack.length < needle.length) return -1;
    for (var i = 0; i <= haystack.length - needle.length; i++) {
      var matches = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          matches = false;
          break;
        }
      }
      if (matches) return i;
    }
    return -1;
  }
}
