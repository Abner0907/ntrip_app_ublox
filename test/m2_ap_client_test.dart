import 'package:flutter_test/flutter_test.dart';
import 'package:f9p_ntrip_console/services/m2_ap_client.dart';

void main() {
  test('M2WifiInfo.fromJson parses /wifi_info response accurately', () {
    final info = M2WifiInfo.fromJson({
      'ssid': 'M2_3fd00033_000005',
      'mode': 'AP_P2P',
      'state': 'WPS_BINDING',
      'freq': 5280,
      'rssi': -45,
      'linkspeed': 130,
      'connected': true,
      'bind_status': true,
      'connected_dev_cnt': 1,
      'version': '2.1.0',
    });

    expect(info.ssid, 'M2_3fd00033_000005');
    expect(info.mode, 'AP_P2P');
    expect(info.state, 'WPS_BINDING');
    expect(info.freqMhz, 5280);
    expect(info.rssiDbm, -45);
    expect(info.linkSpeedMbps, 130);
    expect(info.connected, isTrue);
    expect(info.isWpsBinding, isTrue);
    expect(info.connectedDevCnt, 1);
    expect(info.version, '2.1.0');
  });

  test('M2ActionResult.fromJson parses /wps response accurately', () {
    final ok = M2ActionResult.fromJson({
      'success': true,
      'message': 'M2_3fd00033_000005',
    });
    expect(ok.success, isTrue);
    expect(ok.message, 'M2_3fd00033_000005');
  });
}
