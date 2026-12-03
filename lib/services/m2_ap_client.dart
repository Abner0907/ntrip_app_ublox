import 'dart:convert';
import 'package:http/http.dart' as http;

class M2WifiInfo {
  final String ssid;
  final String mode;
  final String state;
  final int freqMhz;
  final int rssiDbm;
  final int linkSpeedMbps;
  final bool connected;
  final bool bindStatus;
  final int connectedDevCnt;
  final String version;

  const M2WifiInfo({
    required this.ssid,
    required this.mode,
    required this.state,
    required this.freqMhz,
    required this.rssiDbm,
    required this.linkSpeedMbps,
    required this.connected,
    required this.bindStatus,
    required this.connectedDevCnt,
    required this.version,
  });

  bool get isWpsBinding =>
      bindStatus || state.toUpperCase().contains('WPS_BINDING');

  factory M2WifiInfo.fromJson(Map<String, dynamic> j) {
    return M2WifiInfo(
      ssid: (j['ssid'] ?? '').toString(),
      mode: (j['mode'] ?? '').toString(),
      state: (j['state'] ?? '').toString(),
      freqMhz: (j['freq'] as num?)?.toInt() ?? 0,
      rssiDbm: (j['rssi'] as num?)?.toInt() ?? 0,
      linkSpeedMbps: (j['linkspeed'] as num?)?.toInt() ?? 0,
      connected: j['connected'] == true,
      bindStatus: j['bind_status'] == true,
      connectedDevCnt: (j['connected_dev_cnt'] as num?)?.toInt() ?? 0,
      version: (j['version'] ?? '').toString(),
    );
  }
}

class M2ActionResult {
  final bool success;
  final String message;

  const M2ActionResult({required this.success, required this.message});

  factory M2ActionResult.fromJson(Map<String, dynamic> j) {
    return M2ActionResult(
      success: j['success'] == true,
      message: (j['message'] ?? '').toString(),
    );
  }
}

class M2ApClient {
  String host;
  int port;
  final Duration timeout;

  M2ApClient({
    this.host = '192.168.2.100',
    this.port = 8000,
    this.timeout = const Duration(seconds: 5),
  });

  Uri _uri(String path) => Uri.parse('http://$host:$port$path');

  static Uri buildManualBindUri({
    required String devHost,
    int devPort = 8000,
    required String targetSsid,
    bool keepExist = true,
  }) {
    return Uri(
      scheme: 'http',
      host: devHost,
      port: devPort,
      path: '/manual_bind',
      queryParameters: {
        'ssid': targetSsid,
        'keep_exist': keepExist ? 'true' : 'false',
      },
    );
  }

  Future<M2WifiInfo> fetchWifiInfo() async {
    final res = await http.get(_uri('/wifi_info')).timeout(timeout);
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected /wifi_info payload');
    }
    return M2WifiInfo.fromJson(decoded);
  }

  /// Bind a target M2 DEV board (e.g. 192.168.2.103:8000) to the current M2 AP SSID
  /// using keep_exist=true so the M2 AP never rotates bind_id and existing devices stay connected.
  Future<M2ActionResult> bindDevToSsid({
    required String devHost,
    int devPort = 8000,
    required String targetSsid,
    bool keepExist = true,
  }) async {
    final uri = buildManualBindUri(
      devHost: devHost,
      devPort: devPort,
      targetSsid: targetSsid,
      keepExist: keepExist,
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected /manual_bind payload');
    }
    return M2ActionResult.fromJson(decoded);
  }
}
