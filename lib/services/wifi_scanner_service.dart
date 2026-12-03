import 'dart:io';
import 'package:flutter/services.dart';

class WifiNetworkInfo {
  final String ssid;
  final String bssid;
  final int rssiDbm;
  final int signalPercent;
  final int channel;
  final int frequencyMhz;
  final String security;
  final bool inUse;
  final bool wpsPbcActive;

  const WifiNetworkInfo({
    required this.ssid,
    required this.bssid,
    required this.rssiDbm,
    required this.signalPercent,
    required this.channel,
    required this.frequencyMhz,
    required this.security,
    required this.inUse,
    this.wpsPbcActive = false,
  });

  String get displaySsid => ssid.isEmpty ? '<Hidden Network>' : ssid;

  String get bandLabel {
    if (frequencyMhz >= 5925) return '6 GHz';
    if (frequencyMhz >= 4900) return '5 GHz';
    if (frequencyMhz >= 2400) return '2.4 GHz';
    if (channel >= 36) return '5 GHz';
    if (channel >= 1 && channel <= 14) return '2.4 GHz';
    return '-';
  }

  static int percentToDbm(int pct) {
    final clamped = pct.clamp(0, 100);
    return (clamped ~/ 2) - 100;
  }

  static int channelToFreqMhz(int ch) {
    if (ch == 14) return 2484;
    if (ch >= 1 && ch <= 13) return 2407 + ch * 5;
    if (ch >= 36 && ch <= 177) return 5000 + ch * 5;
    return 0;
  }
}

class WifiScannerService {
  static const _channel =
      MethodChannel('com.f9pntrip.f9p_ntrip_console/wifi_scanner');

  Future<List<WifiNetworkInfo>> scan() async {
    if (Platform.isAndroid) {
      return _scanAndroid();
    } else if (Platform.isLinux) {
      return _scanLinux();
    } else if (Platform.isWindows) {
      return _scanWindows();
    }
    throw UnsupportedError(
        'Wi-Fi scanning is only supported on Android, Linux, and Windows');
  }

  Future<List<WifiNetworkInfo>> _scanAndroid() async {
    final rawList = await _channel.invokeMethod<List<dynamic>>('scanWifi');
    final results = <WifiNetworkInfo>[];
    if (rawList != null) {
      for (final item in rawList) {
        if (item is Map) {
          results.add(WifiNetworkInfo(
            ssid: (item['ssid'] ?? '').toString(),
            bssid: (item['bssid'] ?? '').toString().toUpperCase(),
            rssiDbm: (item['rssiDbm'] as num?)?.toInt() ?? -100,
            signalPercent: (item['signalPercent'] as num?)?.toInt() ?? 0,
            channel: (item['channel'] as num?)?.toInt() ?? 0,
            frequencyMhz: (item['frequencyMhz'] as num?)?.toInt() ?? 0,
            security: (item['security'] ?? 'Open').toString(),
            inUse: item['inUse'] == true,
            wpsPbcActive: item['wpsPbcActive'] == true,
          ));
        }
      }
    }
    return _sortResults(results, requireWpsPbc: true);
  }

  Future<List<WifiNetworkInfo>> _scanLinux() async {
    // 1. Prefer wpa_cli scan_results because it directly reports [WPS-PBC] active state
    try {
      await Process.run('wpa_cli', ['scan']);
      await Future.delayed(const Duration(milliseconds: 600));
      final wpaRes = await Process.run('wpa_cli', ['scan_results']);
      if (wpaRes.exitCode == 0) {
        final out = wpaRes.stdout.toString();
        if (out.contains('bssid / frequency')) {
          return parseWpaCliScanResults(out);
        }
      }
    } catch (_) {}

    // 2. NetworkManager nmcli + D-Bus AccessPoint.Flags (works without root on desktop Linux)
    // NM_802_11_AP_FLAGS_WPS_PBC = 0x04 (Selected Registrar active)
    ProcessResult res = await Process.run(
      'nmcli',
      [
        '-t',
        '-f',
        'SSID,BSSID,SIGNAL,CHAN,FREQ,SECURITY,IN-USE,DBUS-PATH',
        'dev',
        'wifi',
        'list',
        '--rescan',
        'yes',
      ],
    );
    if (res.exitCode != 0) {
      res = await Process.run(
        'nmcli',
        [
          '-t',
          '-f',
          'SSID,BSSID,SIGNAL,CHAN,FREQ,SECURITY,IN-USE,DBUS-PATH',
          'dev',
          'wifi',
          'list',
          '--rescan',
          'no',
        ],
      );
    }
    if (res.exitCode != 0) {
      final err = res.stderr.toString().trim();
      throw Exception(
          err.isEmpty ? 'nmcli failed with exit code ${res.exitCode}' : err);
    }
    return _parseNmcliWithDbusWpsPbc(res.stdout.toString());
  }

  /// Parse `gdbus ... Properties.Get ... AccessPoint Flags` output.
  /// NM_802_11_AP_FLAGS_WPS_PBC == 0x04.
  static bool parseNmApFlagsHasWpsPbc(String gdbusOutput) {
    final m = RegExp(r'uint32\s+(\d+)').firstMatch(gdbusOutput);
    if (m == null) return false;
    final flags = int.tryParse(m.group(1)!) ?? 0;
    return (flags & 0x04) != 0;
  }

  Future<List<WifiNetworkInfo>> _parseNmcliWithDbusWpsPbc(String output) async {
    final splitRegex = RegExp(r'(?<!\\):');
    final results = <WifiNetworkInfo>[];

    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final parts = line.split(splitRegex);
      if (parts.length < 7) continue;

      String unescape(String s) => s.replaceAll(r'\:', ':').trim();

      final ssid = unescape(parts[0]);
      final secRaw = unescape(parts[5]);
      final security = (secRaw.isEmpty || secRaw == '--') ? 'Open' : secRaw;

      // Fast pre-filter before querying D-Bus
      if (!ssid.startsWith('M2_') || !security.toUpperCase().contains('WPA2')) {
        continue;
      }

      final bssid = unescape(parts[1]).toUpperCase();
      final signalPct = int.tryParse(unescape(parts[2])) ?? 0;
      final channel = int.tryParse(unescape(parts[3])) ?? 0;
      final freqStr = unescape(parts[4]).replaceAll(RegExp(r'[^0-9]'), '');
      final freqMhz =
          int.tryParse(freqStr) ?? WifiNetworkInfo.channelToFreqMhz(channel);
      final inUse = unescape(parts[6]) == '*';
      final dbusPath = parts.length >= 8 ? unescape(parts[7]) : '';

      bool wpsPbcActive = false;
      if (dbusPath.startsWith('/org/freedesktop/NetworkManager/AccessPoint/')) {
        try {
          final gRes = await Process.run('gdbus', [
            'call',
            '--system',
            '--dest',
            'org.freedesktop.NetworkManager',
            '--object-path',
            dbusPath,
            '--method',
            'org.freedesktop.DBus.Properties.Get',
            'org.freedesktop.NetworkManager.AccessPoint',
            'Flags',
          ]);
          if (gRes.exitCode == 0) {
            wpsPbcActive = parseNmApFlagsHasWpsPbc(gRes.stdout.toString());
          }
        } catch (_) {}
      }

      results.add(WifiNetworkInfo(
        ssid: ssid,
        bssid: bssid,
        rssiDbm: WifiNetworkInfo.percentToDbm(signalPct),
        signalPercent: signalPct.clamp(0, 100),
        channel: channel,
        frequencyMhz: freqMhz,
        security: wpsPbcActive ? 'WPA2 (WPS-PBC)' : security,
        inUse: inUse,
        wpsPbcActive: wpsPbcActive,
      ));
    }

    return _sortResults(results, requireWpsPbc: true);
  }

  /// Parse `wpa_cli scan_results` — strictly keeps ONLY [WPS-PBC] + WPA2 + M2_*
  static List<WifiNetworkInfo> parseWpaCliScanResults(String output) {
    final results = <WifiNetworkInfo>[];
    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('bssid') || line.startsWith('Selected')) {
        continue;
      }
      final parts = line.split('\t');
      if (parts.length < 5) continue;
      final bssid = parts[0].trim().toUpperCase();
      final freq = int.tryParse(parts[1].trim()) ?? 0;
      final rssi = int.tryParse(parts[2].trim()) ?? -100;
      final flags = parts[3].trim();
      final ssid = parts.sublist(4).join('\t').trim();
      final flagsUpper = flags.toUpperCase();
      final wpsPbc = flagsUpper.contains('[WPS-PBC]');
      final hasWpa2 = flagsUpper.contains('WPA2');
      final pct = ((rssi + 100) * 2).clamp(0, 100);

      results.add(WifiNetworkInfo(
        ssid: ssid,
        bssid: bssid,
        rssiDbm: rssi,
        signalPercent: pct,
        channel: _freqToChannel(freq),
        frequencyMhz: freq,
        security: hasWpa2 ? (wpsPbc ? 'WPA2 (WPS-PBC)' : 'WPA2') : flags,
        inUse: false,
        wpsPbcActive: wpsPbc,
      ));
    }
    return _sortResults(results, requireWpsPbc: true);
  }

  static int _freqToChannel(int freqMhz) {
    if (freqMhz == 2484) return 14;
    if (freqMhz >= 2412 && freqMhz <= 2472) return (freqMhz - 2407) ~/ 5;
    if (freqMhz >= 5180 && freqMhz <= 5885) return (freqMhz - 5000) ~/ 5;
    if (freqMhz >= 5955 && freqMhz <= 7115) return (freqMhz - 5950) ~/ 5;
    return 0;
  }

  Future<List<WifiNetworkInfo>> _scanWindows() async {
    final res = await Process.run(
      'cmd',
      ['/c', 'chcp 65001 >nul && netsh wlan show networks mode=bssid'],
    );
    if (res.exitCode != 0) {
      final err = res.stderr.toString().trim();
      throw Exception(
          err.isEmpty ? 'netsh failed with exit code ${res.exitCode}' : err);
    }
    return parseNetshOutput(res.stdout.toString());
  }

  /// Parse `nmcli -t -f SSID,BSSID,SIGNAL,CHAN,FREQ,SECURITY,IN-USE dev wifi list`
  static List<WifiNetworkInfo> parseNmcliOutput(String output) {
    final results = <WifiNetworkInfo>[];
    final splitRegex = RegExp(r'(?<!\\):');
    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final parts = line.split(splitRegex);
      if (parts.length < 7) continue;

      String unescape(String s) => s.replaceAll(r'\:', ':').trim();

      final ssid = unescape(parts[0]);
      final bssid = unescape(parts[1]).toUpperCase();
      final signalPct = int.tryParse(unescape(parts[2])) ?? 0;
      final channel = int.tryParse(unescape(parts[3])) ?? 0;
      final freqStr = unescape(parts[4]).replaceAll(RegExp(r'[^0-9]'), '');
      final freqMhz =
          int.tryParse(freqStr) ?? WifiNetworkInfo.channelToFreqMhz(channel);
      final secRaw = unescape(parts[5]);
      final security = (secRaw.isEmpty || secRaw == '--') ? 'Open' : secRaw;
      final inUse = unescape(parts[6]) == '*';

      results.add(WifiNetworkInfo(
        ssid: ssid,
        bssid: bssid,
        rssiDbm: WifiNetworkInfo.percentToDbm(signalPct),
        signalPercent: signalPct.clamp(0, 100),
        channel: channel,
        frequencyMhz: freqMhz,
        security: security,
        inUse: inUse,
      ));
    }
    return _sortResults(results);
  }

  /// Parse `netsh wlan show networks mode=bssid` (supports English & localized Windows)
  static List<WifiNetworkInfo> parseNetshOutput(String output) {
    final results = <WifiNetworkInfo>[];
    String currentSsid = '';
    String currentAuth = 'Open';
    String? currentBssid;
    int currentSignal = 0;
    int currentChannel = 0;

    void flushBssid() {
      if (currentBssid == null) return;
      results.add(WifiNetworkInfo(
        ssid: currentSsid,
        bssid: currentBssid!.toUpperCase(),
        rssiDbm: WifiNetworkInfo.percentToDbm(currentSignal),
        signalPercent: currentSignal.clamp(0, 100),
        channel: currentChannel,
        frequencyMhz: WifiNetworkInfo.channelToFreqMhz(currentChannel),
        security: currentAuth.isEmpty ? 'Open' : currentAuth,
        inUse: false,
      ));
      currentBssid = null;
      currentSignal = 0;
      currentChannel = 0;
    }

    final bssidMacRegex = RegExp(r'([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}');

    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final colonIdx = line.indexOf(':');
      if (colonIdx <= 0) continue;
      final key = line.substring(0, colonIdx).trim();
      final val = line.substring(colonIdx + 1).trim();
      final keyLower = key.toLowerCase();

      if (keyLower.startsWith('ssid ') && !keyLower.startsWith('bssid')) {
        flushBssid();
        currentSsid = val;
        currentAuth = 'Open';
      } else if (keyLower.startsWith('authentication') ||
          key.contains('\u8eab\u4efd\u9a8c\u8bc1')) {
        currentAuth = val.isEmpty ? 'Open' : val;
      } else if (keyLower.startsWith('bssid')) {
        flushBssid();
        final macMatch = bssidMacRegex.firstMatch(val);
        currentBssid = macMatch?.group(0) ?? val;
      } else if (keyLower.startsWith('signal') || key.contains('\u4fe1\u53f7')) {
        final digits = val.replaceAll(RegExp(r'[^0-9]'), '');
        currentSignal = int.tryParse(digits) ?? 0;
      } else if (keyLower.startsWith('channel') || key.contains('\u4fe1\u9053')) {
        final digits = val.replaceAll(RegExp(r'[^0-9]'), '');
        currentChannel = int.tryParse(digits) ?? 0;
      }
    }
    flushBssid();
    return _sortResults(results);
  }

  Future<void> connect(
    WifiNetworkInfo ap, {
    String password = '',
    bool bindBssid = true,
  }) async {
    if (ap.ssid.isEmpty) {
      throw Exception('Cannot connect to a hidden network without SSID');
    }
    if (Platform.isAndroid) {
      await _channel.invokeMethod('connectWifi', {
        'ssid': ap.ssid,
        'bssid': ap.bssid,
        'password': password,
        'security': ap.security,
        'bindBssid': bindBssid,
      });
      return;
    }
    if (Platform.isLinux) {
      final args = <String>['dev', 'wifi', 'connect', ap.ssid];
      if (password.isNotEmpty) {
        args.addAll(['password', password]);
      }
      if (bindBssid && ap.bssid.isNotEmpty) {
        args.addAll(['bssid', ap.bssid]);
      }
      final res = await Process.run('nmcli', args);
      if (res.exitCode != 0) {
        final msg = (res.stderr.toString().trim().isNotEmpty
                ? res.stderr.toString()
                : res.stdout.toString())
            .trim();
        throw Exception(
            msg.isEmpty ? 'nmcli connect failed (code ${res.exitCode})' : msg);
      }
      return;
    }
    if (Platform.isWindows) {
      final xml = buildWindowsWlanProfileXml(
        ssid: ap.ssid,
        password: password,
        security: ap.security,
      );
      final tmpDir = Directory.systemTemp;
      final tmpFile = File(
          '${tmpDir.path}${Platform.pathSeparator}f9p_wifi_${DateTime.now().millisecondsSinceEpoch}.xml');
      try {
        await tmpFile.writeAsString(xml);
        final addRes = await Process.run(
          'netsh',
          ['wlan', 'add', 'profile', 'filename=${tmpFile.path}'],
        );
        if (addRes.exitCode != 0) {
          throw Exception(
              'netsh add profile failed: ${addRes.stderr} ${addRes.stdout}'.trim());
        }
        final connRes = await Process.run(
          'netsh',
          ['wlan', 'connect', 'name=${ap.ssid}', 'ssid=${ap.ssid}'],
        );
        if (connRes.exitCode != 0) {
          throw Exception(
              'netsh connect failed: ${connRes.stderr} ${connRes.stdout}'.trim());
        }
      } finally {
        if (await tmpFile.exists()) {
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
      }
      return;
    }
    throw UnsupportedError('Wi-Fi connect not supported on this platform');
  }

  Future<void> disconnect(String ssid) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod('disconnectWifi');
      return;
    }
    if (Platform.isLinux) {
      final res = await Process.run('nmcli', ['con', 'down', ssid]);
      if (res.exitCode != 0) {
        final msg = res.stderr.toString().trim();
        throw Exception(
            msg.isEmpty ? 'nmcli disconnect failed (code ${res.exitCode})' : msg);
      }
      return;
    }
    if (Platform.isWindows) {
      final res = await Process.run('netsh', ['wlan', 'disconnect']);
      if (res.exitCode != 0) {
        throw Exception('netsh disconnect failed: ${res.stderr}'.trim());
      }
      return;
    }
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String buildWindowsWlanProfileXml({
    required String ssid,
    required String password,
    required String security,
  }) {
    final safeSsid = _xmlEscape(ssid);
    final safePass = _xmlEscape(password);
    final secUpper = security.toUpperCase();
    final isOpen = password.isEmpty || secUpper == 'OPEN';
    final auth = isOpen
        ? 'open'
        : (secUpper.contains('WPA3') ? 'WPA3SAE' : 'WPA2PSK');
    final enc = isOpen ? 'none' : 'AES';

    final keyBlock = isOpen
        ? ''
        : '''
      <sharedKey>
        <keyType>passPhrase</keyType>
        <protected>false</protected>
        <keyMaterial>$safePass</keyMaterial>
      </sharedKey>''';

    return '''<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$safeSsid</name>
  <SSIDConfig>
    <SSID>
      <name>$safeSsid</name>
    </SSID>
  </SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>auto</connectionMode>
  <MSM>
    <security>
      <authEncryption>
        <authentication>$auth</authentication>
        <encryption>$enc</encryption>
        <useOneX>false</useOneX>
      </authEncryption>$keyBlock
    </security>
  </MSM>
</WLANProfile>
''';
  }

  Future<void> wpsBind(WifiNetworkInfo ap) async {
    if (Platform.isLinux) {
      // 1. Try direct wpa_cli wps_pbc (works when wpa_supplicant socket is accessible)
      try {
        final res = await Process.run('wpa_cli', ['wps_pbc', ap.bssid]);
        if (res.exitCode == 0 && res.stdout.toString().contains('OK')) {
          return;
        }
      } catch (_) {}

      // 2. NetworkManager native passwordless WPS-PBC (wifi-sec.wps-method pbc, NO PSK)
      final conName = 'wps_${ap.ssid}';
      await Process.run('nmcli', ['connection', 'delete', conName]);
      await Process.run('nmcli', ['connection', 'delete', ap.ssid]);

      final addArgs = <String>[
        'connection',
        'add',
        'type',
        'wifi',
        'con-name',
        conName,
        'ssid',
        ap.ssid,
        if (ap.bssid.isNotEmpty) ...['802-11-wireless.bssid', ap.bssid],
        'wifi-sec.key-mgmt',
        'wpa-psk',
        'wifi-sec.wps-method',
        'pbc',
        // Temporary WPS AP on M2 board has no DHCP server and switches back to STA after pairing;
        // link-local IPv4 + disabled IPv6 lets nmcli finish immediately once WPS-PBC 4-way handshake succeeds.
        'ipv4.method',
        'link-local',
        'ipv6.method',
        'disabled',
        'connection.autoconnect',
        'no',
      ];
      final addRes = await Process.run('nmcli', addArgs);
      if (addRes.exitCode != 0) {
        final msg = (addRes.stderr.toString().trim().isNotEmpty
                ? addRes.stderr.toString()
                : addRes.stdout.toString())
            .trim();
        throw Exception(
            msg.isEmpty ? 'nmcli WPS profile add failed' : msg);
      }

      final upRes = await Process.run(
        'nmcli',
        ['--wait', '25', 'connection', 'up', conName],
      );
      if (upRes.exitCode != 0) {
        // Check if WPS-PBC actually succeeded and saved credentials before AP switched back to STA
        final checkRes = await Process.run(
          'nmcli',
          ['-s', '-g', '802-11-wireless-security.psk', 'connection', 'show', conName],
        );
        final savedPsk = checkRes.stdout.toString().trim();
        if (checkRes.exitCode == 0 && savedPsk.isNotEmpty) {
          return;
        }
        final msg = (upRes.stderr.toString().trim().isNotEmpty
                ? upRes.stderr.toString()
                : upRes.stdout.toString())
            .trim();
        throw Exception(
            msg.isEmpty ? 'nmcli WPS-PBC bind failed (code ${upRes.exitCode})' : msg);
      }
      return;
    }
    // On Android / Windows, connect using SSID + BSSID
    await connect(ap, password: '', bindBssid: true);
  }

  static bool isTargetM2Wpa2(WifiNetworkInfo ap) {
    return ap.ssid.startsWith('M2_') &&
        ap.security.toUpperCase().contains('WPA2');
  }

  static List<WifiNetworkInfo> _sortResults(
    List<WifiNetworkInfo> list, {
    bool requireWpsPbc = false,
  }) {
    final filtered = list.where((ap) {
      if (!isTargetM2Wpa2(ap)) return false;
      if (requireWpsPbc && !ap.wpsPbcActive) return false;
      return true;
    }).toList();
    filtered.sort((a, b) {
      if (a.inUse != b.inUse) return a.inUse ? -1 : 1;
      return b.rssiDbm.compareTo(a.rssiDbm);
    });
    return filtered;
  }
}
