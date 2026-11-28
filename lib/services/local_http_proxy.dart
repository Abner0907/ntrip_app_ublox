import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Built-in lightweight HTTP CONNECT proxy server.
/// Allows the F9P board (192.168.2.133) to tunnel external NTRIP (e.g. Qianxun CORS)
/// directly through this Flutter app on Android / Windows / Linux without needing
/// root or a separate proxy app.
class LocalHttpProxyService {
  ServerSocket? _server;
  int _port = 8080;
  int _activeTunnels = 0;
  int _totalBytesRelayed = 0;
  String _lastEvent = 'Idle';
  final void Function()? onStateChanged;

  LocalHttpProxyService({this.onStateChanged});

  bool get isRunning => _server != null;
  int get port => _port;
  int get activeTunnels => _activeTunnels;
  int get totalBytesRelayed => _totalBytesRelayed;
  String get lastEvent => _lastEvent;

  Future<List<String>> getLocalIpv4Addresses() async {
    final ips = <String>[];
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!ips.contains(addr.address)) {
            ips.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return ips;
  }

  Future<String?> detectLocalIpTo(
    String targetHost,
    int targetPort, {
    String? serverReportedClientIp,
  }) async {
    // 1. Prefer the exact client IP that the board itself observed in /api/status
    if (serverReportedClientIp != null &&
        serverReportedClientIp.isNotEmpty &&
        serverReportedClientIp != '-' &&
        serverReportedClientIp != '127.0.0.1' &&
        serverReportedClientIp != targetHost) {
      return serverReportedClientIp;
    }

    // 2. Match a local non-loopback IPv4 interface on the same /24 or /16 subnet
    final ips = await getLocalIpv4Addresses();
    final targetParts = targetHost.split('.');
    if (targetParts.length == 4) {
      final prefix24 = '${targetParts[0]}.${targetParts[1]}.${targetParts[2]}.';
      for (final ip in ips) {
        if (ip != targetHost && ip.startsWith(prefix24)) {
          return ip;
        }
      }
      final prefix16 = '${targetParts[0]}.${targetParts[1]}.';
      for (final ip in ips) {
        if (ip != targetHost && ip.startsWith(prefix16)) {
          return ip;
        }
      }
    }

    // 3. Fallback: first non-target local IPv4 address
    for (final ip in ips) {
      if (ip != targetHost) {
        return ip;
      }
    }
    return null;
  }

  Future<int> start([int port = 0]) async {
    await stop(notify: false);
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, port, shared: true);
    _port = _server!.port;
    _lastEvent = 'Active on port $_port';
    onStateChanged?.call();
    _server!.listen(
      _handleClient,
      onError: (e) {
        _lastEvent = 'Relay error: $e';
        onStateChanged?.call();
      },
      onDone: () {
        _server = null;
        onStateChanged?.call();
      },
    );
    return _port;
  }

  Future<void> stop({bool notify = true}) async {
    final srv = _server;
    _server = null;
    if (srv != null) {
      await srv.close();
    }
    _activeTunnels = 0;
    _lastEvent = 'Stopped';
    if (notify) {
      onStateChanged?.call();
    }
  }

  void _handleClient(Socket client) {
    final buffer = BytesBuilder();
    bool handshakeDone = false;
    Socket? remote;
    StreamSubscription<Uint8List>? clientSub;

    void closeAll() {
      clientSub?.cancel();
      try {
        client.destroy();
      } catch (_) {}
      try {
        remote?.destroy();
      } catch (_) {}
      if (handshakeDone && _activeTunnels > 0) {
        _activeTunnels--;
        onStateChanged?.call();
      }
      handshakeDone = false;
    }

    clientSub = client.listen(
      (Uint8List chunk) async {
        if (handshakeDone) {
          if (remote != null) {
            try {
              remote!.add(chunk);
              _totalBytesRelayed += chunk.length;
            } catch (_) {
              closeAll();
            }
          }
          return;
        }

        buffer.add(chunk);
        final bytes = buffer.toBytes();
        final str = latin1.decode(bytes, allowInvalid: true);
        final sepIdx = str.indexOf('\r\n\r\n');
        if (sepIdx < 0) {
          if (bytes.length > 8192) {
            closeAll();
          }
          return;
        }

        final headerStr = str.substring(0, sepIdx);
        final firstLine = headerStr.split('\r\n').first.trim();
        final parts = firstLine.split(' ');
        if (parts.length < 2 || parts[0].toUpperCase() != 'CONNECT') {
          try {
            client.write('HTTP/1.1 405 Method Not Allowed\r\nConnection: close\r\n\r\n');
          } catch (_) {}
          closeAll();
          return;
        }

        final target = parts[1];
        final colonIdx = target.lastIndexOf(':');
        if (colonIdx <= 0) {
          try {
            client.write('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
          } catch (_) {}
          closeAll();
          return;
        }

        final targetHost = target.substring(0, colonIdx);
        final targetPort = int.tryParse(target.substring(colonIdx + 1)) ?? 80;

        clientSub?.pause();
        try {
          remote = await Socket.connect(
            targetHost,
            targetPort,
            timeout: const Duration(seconds: 6),
          );
          client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
          await client.flush();

          handshakeDone = true;
          _activeTunnels++;
          _lastEvent = 'Tunnel ${client.remoteAddress.address} -> $targetHost:$targetPort';
          onStateChanged?.call();

          final leftoverStart = sepIdx + 4;
          if (leftoverStart < bytes.length) {
            final leftover = bytes.sublist(leftoverStart);
            remote!.add(leftover);
            _totalBytesRelayed += leftover.length;
          }

          remote!.listen(
            (Uint8List rdata) {
              try {
                client.add(rdata);
                _totalBytesRelayed += rdata.length;
              } catch (_) {
                closeAll();
              }
            },
            onError: (_) => closeAll(),
            onDone: closeAll,
            cancelOnError: true,
          );
          clientSub?.resume();
        } catch (e) {
          _lastEvent = 'CONNECT $targetHost:$targetPort failed: $e';
          onStateChanged?.call();
          try {
            client.write('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
          } catch (_) {}
          closeAll();
        }
      },
      onError: (_) => closeAll(),
      onDone: closeAll,
      cancelOnError: true,
    );
  }
}
