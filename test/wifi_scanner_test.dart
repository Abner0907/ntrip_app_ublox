import 'package:flutter_test/flutter_test.dart';
import 'package:f9p_ntrip_console/services/wifi_scanner_service.dart';

void main() {
  test('parseNmcliOutput keeps only M2_* WPA2 devices sorted by active & signal', () {
    const sample = '''
M2_VPS_oversea:14\\:5D\\:34\\:5C\\:6C\\:19:69:36:5180 MHz:WPA2:*
M2_BASE_02:AA\\:BB\\:CC\\:DD\\:EE\\:FF:88:6:2437 MHz:WPA2 WPA3:
M2_OPEN_TEST:22\\:33\\:44\\:55\\:66\\:77:95:11:2462 MHz:--:
Other_WiFi:11\\:22\\:33\\:44\\:55\\:66:90:11:2462 MHz:WPA2:
:33\\:44\\:55\\:66\\:77\\:88:70:1:2412 MHz:WPA2:
''';
    final list = WifiScannerService.parseNmcliOutput(sample);
    expect(list.length, 2);

    // Connected M2_* AP sorts first
    expect(list[0].ssid, 'M2_VPS_oversea');
    expect(list[0].bssid, '14:5D:34:5C:6C:19');
    expect(list[0].inUse, isTrue);
    expect(list[0].signalPercent, 69);
    expect(list[0].bandLabel, '5 GHz');
    expect(list[0].security, 'WPA2');

    // Second M2_* WPA2 AP
    expect(list[1].ssid, 'M2_BASE_02');
    expect(list[1].signalPercent, 88);
    expect(list[1].bandLabel, '2.4 GHz');
  });

  test('parseNetshOutput keeps only M2_* WPA2 devices on Windows', () {
    const sample = '''
Interface name : Wi-Fi
There are 3 networks currently visible.

SSID 1 : M2_RC_5G
    Network type            : Infrastructure
    Authentication          : WPA2-Personal
    Encryption              : CCMP
    BSSID 1                 : 14:5d:34:5c:6c:19
         Signal             : 82%
         Radio type         : 802.11ax
         Channel            : 149

SSID 2 : M2_Guest_Open
    Network type            : Infrastructure
    Authentication          : Open
    Encryption              : None
    BSSID 1                 : aa:bb:cc:dd:ee:01
         Signal             : 90%
         Radio type         : 802.11n
         Channel            : 6

SSID 3 : Office_5G
    Network type            : Infrastructure
    Authentication          : WPA2-Personal
    Encryption              : CCMP
    BSSID 1                 : aa:bb:cc:dd:ee:02
         Signal             : 85%
         Radio type         : 802.11ax
         Channel            : 36
''';
    final list = WifiScannerService.parseNetshOutput(sample);
    expect(list.length, 1);
    expect(list[0].ssid, 'M2_RC_5G');
    expect(list[0].bssid, '14:5D:34:5C:6C:19');
    expect(list[0].signalPercent, 82);
    expect(list[0].channel, 149);
    expect(list[0].bandLabel, '5 GHz');
    expect(list[0].security, 'WPA2-Personal');
  });

  test('buildWindowsWlanProfileXml escapes XML and selects auth mode', () {
    final wpa2 = WifiScannerService.buildWindowsWlanProfileXml(
      ssid: 'M2_Lab&5G',
      password: 'p<a&s>s',
      security: 'WPA2',
    );
    expect(wpa2, contains('<name>M2_Lab&amp;5G</name>'));
    expect(wpa2, contains('<authentication>WPA2PSK</authentication>'));
    expect(wpa2, contains('<keyMaterial>p&lt;a&amp;s&gt;s</keyMaterial>'));

    final open = WifiScannerService.buildWindowsWlanProfileXml(
      ssid: 'OpenAP',
      password: '',
      security: 'Open',
    );
    expect(open, contains('<authentication>open</authentication>'));
    expect(open, isNot(contains('<sharedKey>')));
  });

  test('parseWpaCliScanResults strictly keeps only M2_* WPA2 with [WPS-PBC]', () {
    const sample = '''
Selected interface 'wlan0'
bssid / frequency / signal level / flags / ssid
14:5d:34:5c:6c:19\t5180\t-52\t[WPA2-PSK-CCMP][WPS-PBC][ESS]\tM2_3fd00033_000005
aa:bb:cc:dd:ee:01\t2437\t-45\t[WPA2-PSK-CCMP][WPS][ESS]\tM2_NOT_IN_PBC
aa:bb:cc:dd:ee:02\t2437\t-40\t[WPA2-PSK-CCMP][WPS-PBC][ESS]\tOther_Router_WPS
aa:bb:cc:dd:ee:03\t2462\t-60\t[WPS-PBC][ESS]\tM2_OPEN_WPS
''';
    final list = WifiScannerService.parseWpaCliScanResults(sample);
    expect(list.length, 1);
    expect(list[0].ssid, 'M2_3fd00033_000005');
    expect(list[0].bssid, '14:5D:34:5C:6C:19');
    expect(list[0].rssiDbm, -52);
    expect(list[0].channel, 36);
    expect(list[0].bandLabel, '5 GHz');
    expect(list[0].wpsPbcActive, isTrue);
  });

  test('parseNmApFlagsHasWpsPbc checks NM_802_11_AP_FLAGS_WPS_PBC (0x04)', () {
    // 0x01 = PRIVACY only
    expect(WifiScannerService.parseNmApFlagsHasWpsPbc('(<uint32 1>,)'), isFalse);
    // 0x03 = PRIVACY | WPS (WPS supported, NOT actively in PBC)
    expect(WifiScannerService.parseNmApFlagsHasWpsPbc('(<uint32 3>,)'), isFalse);
    // 0x07 = PRIVACY | WPS | WPS_PBC (physical WPS button pressed)
    expect(WifiScannerService.parseNmApFlagsHasWpsPbc('(<uint32 7>,)'), isTrue);
    // 0x04 = WPS_PBC
    expect(WifiScannerService.parseNmApFlagsHasWpsPbc('(<uint32 4>,)'), isTrue);
  });
}
