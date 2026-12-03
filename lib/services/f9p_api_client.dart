import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/f9p_models.dart';

class F9pApiClient {
  String host;
  int port;
  final http.Client _client;

  F9pApiClient({
    this.host = '192.168.2.133',
    this.port = 8002,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri _uri(String path) => Uri.parse('http://$host:$port$path');

  Future<FullServerSnapshot> fetchStatus() async {
    final resp = await _client
        .get(_uri('/api/status'))
        .timeout(const Duration(seconds: 3));
    if (resp.statusCode != 200) {
      throw Exception('HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    return FullServerSnapshot.fromJson(decoded);
  }

  Future<ApiActionResult> applyConfig({
    required String activeMountpoint,
    required int msmMode,
    required bool enableGps,
    required bool enableGlonass,
    required bool enableBeidou,
    required bool enableGalileo,
    required int targetBaudrate,
    required int rtcmMsmRate,
    required int rtcm1005Rate,
    required int baseMode,
    required int svinMinDurS,
    required double svinAccLimitM,
    required double fixedLatDeg,
    required double fixedLonDeg,
    required double fixedAltM,
    required String ntripUser,
    required String ntripPass,
    required bool restartTmode,
  }) async {
    final payload = {
      'active_mountpoint': activeMountpoint,
      'msm_mode': msmMode,
      'enable_gps': enableGps ? 1 : 0,
      'enable_glonass': enableGlonass ? 1 : 0,
      'enable_beidou': enableBeidou ? 1 : 0,
      'enable_galileo': enableGalileo ? 1 : 0,
      'target_baudrate': targetBaudrate,
      'rtcm_msm_rate': rtcmMsmRate,
      'rtcm_1005_rate': rtcm1005Rate,
      'base_mode': baseMode,
      'svin_min_dur_s': svinMinDurS,
      'svin_acc_limit_m': svinAccLimitM,
      'fixed_lat_deg': fixedLatDeg,
      'fixed_lon_deg': fixedLonDeg,
      'fixed_alt_m': fixedAltM,
      'ntrip_user': ntripUser,
      'ntrip_pass': ntripPass,
      'restart_tmode': restartTmode ? 1 : 0,
    };
    return _postJson('/api/config', payload);
  }

  Future<ApiActionResult> startExtCalibration({
    required String host,
    required int port,
    required String mountpoint,
    required String username,
    required String password,
    required bool useProxy,
    required String proxyHost,
    required int proxyPort,
    required bool autoApplyFixed,
    required int requiredFixedEpochs,
  }) async {
    final payload = {
      'action': 'start',
      'host': host,
      'port': port,
      'mountpoint': mountpoint,
      'username': username,
      'password': password,
      'use_proxy': useProxy ? 1 : 0,
      'proxy_host': proxyHost,
      'proxy_port': proxyPort,
      'auto_apply_fixed': autoApplyFixed ? 1 : 0,
      'required_fixed_epochs': requiredFixedEpochs,
    };
    return _postJson('/api/ext_ntrip', payload);
  }

  Future<ApiActionResult> stopExtCalibration() async {
    return _postJson('/api/ext_ntrip', {'action': 'stop'});
  }

  Future<ApiActionResult> lockCurrentPositionAsBase() async {
    return _postJson('/api/ext_ntrip', {'action': 'lock_now'}, timeoutSeconds: 8);
  }

  Future<ApiActionResult> wifiAction(
    String action, {
    String? bssid,
    String? ssid,
  }) async {
    final payload = <String, dynamic>{'action': action};
    if (bssid != null) payload['bssid'] = bssid;
    if (ssid != null) payload['ssid'] = ssid;
    return _postJson('/api/wifi', payload, timeoutSeconds: 12);
  }

  Future<ApiActionResult> _postJson(
    String path,
    Map<String, dynamic> payload, {
    int timeoutSeconds = 5,
  }) async {
    final resp = await _client
        .post(
          _uri(path),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(Duration(seconds: timeoutSeconds));
    if (resp.statusCode != 200) {
      return ApiActionResult(ok: false, error: 'HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    return ApiActionResult.fromJson(decoded);
  }

  void dispose() {
    _client.close();
  }
}
