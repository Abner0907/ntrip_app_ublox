class F9pStatusData {
  final bool connected;
  final int currentBaudrate;
  final String moduleName;
  final String fwVersion;
  final String protoVersion;
  final String hwVersion;
  final int fixType;
  final int numSv;
  final double latitudeDeg;
  final double longitudeDeg;
  final double altitudeEllipsoidM;
  final double altitudeMslM;
  final double hAccM;
  final double vAccM;
  final double pdop;
  final bool svinActive;
  final bool svinValid;
  final int svinDurS;
  final double svinMeanAccM;
  final int svinObs;
  final double svinLatDeg;
  final double svinLonDeg;
  final double svinAltM;
  final int totalRtcmBytes;
  final int totalRtcmPackets;
  final String lastConfigResult;
  final Map<String, int> rtcmCounts;

  const F9pStatusData({
    required this.connected,
    required this.currentBaudrate,
    required this.moduleName,
    required this.fwVersion,
    required this.protoVersion,
    required this.hwVersion,
    required this.fixType,
    required this.numSv,
    required this.latitudeDeg,
    required this.longitudeDeg,
    required this.altitudeEllipsoidM,
    required this.altitudeMslM,
    required this.hAccM,
    required this.vAccM,
    required this.pdop,
    required this.svinActive,
    required this.svinValid,
    required this.svinDurS,
    required this.svinMeanAccM,
    required this.svinObs,
    required this.svinLatDeg,
    required this.svinLonDeg,
    required this.svinAltM,
    required this.totalRtcmBytes,
    required this.totalRtcmPackets,
    required this.lastConfigResult,
    required this.rtcmCounts,
  });

  factory F9pStatusData.fromJson(Map<String, dynamic> j) {
    final rawCounts = j['rtcm_counts'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        counts[k.toString()] = (v as num?)?.toInt() ?? 0;
      });
    }
    return F9pStatusData(
      connected: j['connected'] == true,
      currentBaudrate: (j['current_baudrate'] as num?)?.toInt() ?? 0,
      moduleName: (j['module_name'] ?? '-').toString(),
      fwVersion: (j['fw_version'] ?? '-').toString(),
      protoVersion: (j['proto_version'] ?? '-').toString(),
      hwVersion: (j['hw_version'] ?? '-').toString(),
      fixType: (j['fix_type'] as num?)?.toInt() ?? 0,
      numSv: (j['num_sv'] as num?)?.toInt() ?? 0,
      latitudeDeg: (j['latitude_deg'] as num?)?.toDouble() ?? 0.0,
      longitudeDeg: (j['longitude_deg'] as num?)?.toDouble() ?? 0.0,
      altitudeEllipsoidM: (j['altitude_ellipsoid_m'] as num?)?.toDouble() ?? 0.0,
      altitudeMslM: (j['altitude_msl_m'] as num?)?.toDouble() ?? 0.0,
      hAccM: (j['h_acc_m'] as num?)?.toDouble() ?? 0.0,
      vAccM: (j['v_acc_m'] as num?)?.toDouble() ?? 0.0,
      pdop: (j['pdop'] as num?)?.toDouble() ?? 0.0,
      svinActive: j['svin_active'] == true,
      svinValid: j['svin_valid'] == true,
      svinDurS: (j['svin_dur_s'] as num?)?.toInt() ?? 0,
      svinMeanAccM: (j['svin_mean_acc_m'] as num?)?.toDouble() ?? 0.0,
      svinObs: (j['svin_obs'] as num?)?.toInt() ?? 0,
      svinLatDeg: (j['svin_lat_deg'] as num?)?.toDouble() ?? 0.0,
      svinLonDeg: (j['svin_lon_deg'] as num?)?.toDouble() ?? 0.0,
      svinAltM: (j['svin_alt_m'] as num?)?.toDouble() ?? 0.0,
      totalRtcmBytes: (j['total_rtcm_bytes'] as num?)?.toInt() ?? 0,
      totalRtcmPackets: (j['total_rtcm_packets'] as num?)?.toInt() ?? 0,
      lastConfigResult: (j['last_config_result'] ?? '-').toString(),
      rtcmCounts: counts,
    );
  }

  String get fixTypeLabel {
    switch (fixType) {
      case 0:
        return '0 - No Fix';
      case 1:
        return '1 - Dead Reckoning (DR)';
      case 2:
        return '2 - 2D Fix';
      case 3:
        return '3 - 3D Standalone Fix';
      case 4:
        return '4 - DGPS / Time Base Mode';
      case 5:
        return '5 - RTK Float';
      case 6:
        return '6 - RTK Fixed (cm-level)';
      default:
        return 'Fix $fixType';
    }
  }
}

class F9pConfigData {
  final String serialPort;
  final int targetBaudrate;
  final int msmMode;
  final String activeMountpoint;
  final bool enableGps;
  final bool enableGlonass;
  final bool enableBeidou;
  final bool enableGalileo;
  final int rtcm1005Rate;
  final int rtcmMsmRate;
  final int baseMode; // 1 = Survey-In, 2 = Fixed LLA
  final int svinMinDurS;
  final double svinAccLimitM;
  final double fixedLatDeg;
  final double fixedLonDeg;
  final double fixedAltM;

  const F9pConfigData({
    required this.serialPort,
    required this.targetBaudrate,
    required this.msmMode,
    required this.activeMountpoint,
    required this.enableGps,
    required this.enableGlonass,
    required this.enableBeidou,
    required this.enableGalileo,
    required this.rtcm1005Rate,
    required this.rtcmMsmRate,
    required this.baseMode,
    required this.svinMinDurS,
    required this.svinAccLimitM,
    required this.fixedLatDeg,
    required this.fixedLonDeg,
    required this.fixedAltM,
  });

  factory F9pConfigData.fromJson(Map<String, dynamic> j) {
    return F9pConfigData(
      serialPort: (j['serial_port'] ?? '/dev/ttyLP7').toString(),
      targetBaudrate: (j['target_baudrate'] as num?)?.toInt() ?? 460800,
      msmMode: (j['msm_mode'] as num?)?.toInt() ?? 4,
      activeMountpoint: (j['active_mountpoint'] ?? 'RTCM33GRCE').toString(),
      enableGps: j['enable_gps'] != false,
      enableGlonass: j['enable_glonass'] != false,
      enableBeidou: j['enable_beidou'] != false,
      enableGalileo: j['enable_galileo'] != false,
      rtcm1005Rate: (j['rtcm_1005_rate'] as num?)?.toInt() ?? 1,
      rtcmMsmRate: (j['rtcm_msm_rate'] as num?)?.toInt() ?? 1,
      baseMode: (j['base_mode'] as num?)?.toInt() ?? 1,
      svinMinDurS: (j['svin_min_dur_s'] as num?)?.toInt() ?? 60,
      svinAccLimitM: (j['svin_acc_limit_m'] as num?)?.toDouble() ?? 2.0,
      fixedLatDeg: (j['fixed_lat_deg'] as num?)?.toDouble() ?? 30.0,
      fixedLonDeg: (j['fixed_lon_deg'] as num?)?.toDouble() ?? 120.0,
      fixedAltM: (j['fixed_alt_m'] as num?)?.toDouble() ?? 10.0,
    );
  }
}

class ServerInfoData {
  final int portWgs84;
  final int portCgcs2000;
  final String username;
  final String password;

  const ServerInfoData({
    required this.portWgs84,
    required this.portCgcs2000,
    required this.username,
    required this.password,
  });

  factory ServerInfoData.fromJson(Map<String, dynamic> j) {
    return ServerInfoData(
      portWgs84: (j['port_wgs84'] as num?)?.toInt() ?? 8002,
      portCgcs2000: (j['port_cgcs2000'] as num?)?.toInt() ?? 8003,
      username: (j['username'] ?? 'ntrip_univer').toString(),
      password: (j['password'] ?? '1001').toString(),
    );
  }
}

class ExtNtripData {
  final String host;
  final int port;
  final String mountpoint;
  final String username;
  final String password;
  final bool useProxy;
  final String proxyHost;
  final int proxyPort;
  final bool autoApplyFixed;
  final int requiredFixedEpochs;
  final String gatewayPcIp;
  final bool active;
  final bool connected;
  final String stateMsg;
  final int rxBytes;
  final int txGgaCount;
  final int fixedEpochCount;
  final int fixedSamplesCount;
  final double calibratedLatDeg;
  final double calibratedLonDeg;
  final double calibratedAltM;
  final double calibratedHaccM;
  final bool calibrationCompleted;

  const ExtNtripData({
    required this.host,
    required this.port,
    required this.mountpoint,
    required this.username,
    required this.password,
    required this.useProxy,
    required this.proxyHost,
    required this.proxyPort,
    required this.autoApplyFixed,
    required this.requiredFixedEpochs,
    required this.gatewayPcIp,
    required this.active,
    required this.connected,
    required this.stateMsg,
    required this.rxBytes,
    required this.txGgaCount,
    required this.fixedEpochCount,
    required this.fixedSamplesCount,
    required this.calibratedLatDeg,
    required this.calibratedLonDeg,
    required this.calibratedAltM,
    required this.calibratedHaccM,
    required this.calibrationCompleted,
  });

  factory ExtNtripData.fromJson(Map<String, dynamic> j) {
    return ExtNtripData(
      host: (j['host'] ?? '114.111.30.88').toString(),
      port: (j['port'] as num?)?.toInt() ?? 8002,
      mountpoint: (j['mountpoint'] ?? 'RTCM33GRCE').toString(),
      username: (j['username'] ?? '').toString(),
      password: (j['password'] ?? '').toString(),
      useProxy: j['use_proxy'] == true,
      proxyHost: (j['proxy_host'] ?? '192.168.1.90').toString(),
      proxyPort: (j['proxy_port'] as num?)?.toInt() ?? 8080,
      autoApplyFixed: j['auto_apply_fixed'] != false,
      requiredFixedEpochs: (j['required_fixed_epochs'] as num?)?.toInt() ?? 5,
      gatewayPcIp: (j['gateway_pc_ip'] ?? '-').toString(),
      active: j['active'] == true,
      connected: j['connected'] == true,
      stateMsg: (j['state_msg'] ?? '-').toString(),
      rxBytes: (j['rx_bytes'] as num?)?.toInt() ?? 0,
      txGgaCount: (j['tx_gga_count'] as num?)?.toInt() ?? 0,
      fixedEpochCount: (j['fixed_epoch_count'] as num?)?.toInt() ?? 0,
      fixedSamplesCount: (j['fixed_samples_count'] as num?)?.toInt() ?? 0,
      calibratedLatDeg: (j['calibrated_lat_deg'] as num?)?.toDouble() ?? 0.0,
      calibratedLonDeg: (j['calibrated_lon_deg'] as num?)?.toDouble() ?? 0.0,
      calibratedAltM: (j['calibrated_alt_m'] as num?)?.toDouble() ?? 0.0,
      calibratedHaccM: (j['calibrated_hacc_m'] as num?)?.toDouble() ?? 0.0,
      calibrationCompleted: j['calibration_completed'] == true,
    );
  }
}

class NtripClientData {
  final String ip;
  final int port;
  final int serverPort;
  final String mountpoint;
  final String username;
  final String userAgent;
  final int bytesSent;
  final int packetsSent;
  final int uptimeS;

  const NtripClientData({
    required this.ip,
    required this.port,
    required this.serverPort,
    required this.mountpoint,
    required this.username,
    required this.userAgent,
    required this.bytesSent,
    required this.packetsSent,
    required this.uptimeS,
  });

  factory NtripClientData.fromJson(Map<String, dynamic> j) {
    return NtripClientData(
      ip: (j['ip'] ?? '').toString(),
      port: (j['port'] as num?)?.toInt() ?? 0,
      serverPort: (j['server_port'] as num?)?.toInt() ?? 0,
      mountpoint: (j['mountpoint'] ?? '').toString(),
      username: (j['username'] ?? '-').toString(),
      userAgent: (j['user_agent'] ?? '-').toString(),
      bytesSent: (j['bytes_sent'] as num?)?.toInt() ?? 0,
      packetsSent: (j['packets_sent'] as num?)?.toInt() ?? 0,
      uptimeS: (j['uptime_s'] as num?)?.toInt() ?? 0,
    );
  }
}

class BoardWpsAp {
  final String ssid;
  final String bssid;
  final int rssiDbm;
  final int signalPercent;
  final int freqMhz;
  final int channel;
  final String security;
  final bool wpsPbcActive;

  const BoardWpsAp({
    required this.ssid,
    required this.bssid,
    required this.rssiDbm,
    required this.signalPercent,
    required this.freqMhz,
    required this.channel,
    required this.security,
    required this.wpsPbcActive,
  });

  factory BoardWpsAp.fromJson(Map<String, dynamic> j) {
    return BoardWpsAp(
      ssid: (j['ssid'] ?? '').toString(),
      bssid: (j['bssid'] ?? '').toString().toUpperCase(),
      rssiDbm: (j['rssi_dbm'] as num?)?.toInt() ?? -100,
      signalPercent: (j['signal_percent'] as num?)?.toInt() ?? 0,
      freqMhz: (j['freq_mhz'] as num?)?.toInt() ?? 0,
      channel: (j['channel'] as num?)?.toInt() ?? 0,
      security: (j['security'] ?? 'WPA2 (WPS)').toString(),
      wpsPbcActive: j['wps_pbc_active'] == true,
    );
  }

  String get bandLabel {
    if (freqMhz >= 5925) return '6 GHz';
    if (freqMhz >= 4900) return '5 GHz';
    if (freqMhz >= 2400) return '2.4 GHz';
    return '-';
  }
}

class BoardWifiStatus {
  final String mode; // AP, STA, CONNECTING, NONE
  final bool bound;
  final bool bindModeActive;
  final bool wpsConnecting;
  final String currentSsid;
  final String currentBssid;
  final int currentRssiDbm;
  final String apSsid;
  final String stateMsg;
  final List<BoardWpsAp> wpsScanResults;

  const BoardWifiStatus({
    required this.mode,
    required this.bound,
    required this.bindModeActive,
    required this.wpsConnecting,
    required this.currentSsid,
    required this.currentBssid,
    required this.currentRssiDbm,
    required this.apSsid,
    required this.stateMsg,
    required this.wpsScanResults,
  });

  factory BoardWifiStatus.fromJson(Map<String, dynamic> j) {
    final rawList = j['wps_scan_results'];
    final aps = <BoardWpsAp>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map<String, dynamic>) {
          aps.add(BoardWpsAp.fromJson(item));
        }
      }
    }
    return BoardWifiStatus(
      mode: (j['mode'] ?? 'AP').toString(),
      bound: j['bound'] == true,
      bindModeActive: j['bind_mode_active'] == true,
      wpsConnecting: j['wps_connecting'] == true,
      currentSsid: (j['current_ssid'] ?? '').toString(),
      currentBssid: (j['current_bssid'] ?? '').toString(),
      currentRssiDbm: (j['current_rssi_dbm'] as num?)?.toInt() ?? 0,
      apSsid: (j['ap_ssid'] ?? '').toString(),
      stateMsg: (j['state_msg'] ?? '-').toString(),
      wpsScanResults: aps,
    );
  }
}

class FullServerSnapshot {
  final F9pStatusData status;
  final F9pConfigData config;
  final ServerInfoData server;
  final ExtNtripData extNtrip;
  final List<NtripClientData> clients;
  final BoardWifiStatus? wifi;

  const FullServerSnapshot({
    required this.status,
    required this.config,
    required this.server,
    required this.extNtrip,
    required this.clients,
    this.wifi,
  });

  factory FullServerSnapshot.fromJson(Map<String, dynamic> j) {
    final rawClients = j['clients'];
    final clients = <NtripClientData>[];
    if (rawClients is List) {
      for (final item in rawClients) {
        if (item is Map<String, dynamic>) {
          clients.add(NtripClientData.fromJson(item));
        }
      }
    }
    final rawWifi = j['wifi'];
    return FullServerSnapshot(
      status: F9pStatusData.fromJson((j['status'] as Map<String, dynamic>?) ?? {}),
      config: F9pConfigData.fromJson((j['config'] as Map<String, dynamic>?) ?? {}),
      server: ServerInfoData.fromJson((j['server'] as Map<String, dynamic>?) ?? {}),
      extNtrip: ExtNtripData.fromJson((j['ext_ntrip'] as Map<String, dynamic>?) ?? {}),
      clients: clients,
      wifi: rawWifi is Map<String, dynamic> ? BoardWifiStatus.fromJson(rawWifi) : null,
    );
  }
}

class ApiActionResult {
  final bool ok;
  final String? error;

  const ApiActionResult({required this.ok, this.error});

  factory ApiActionResult.fromJson(Map<String, dynamic> j) {
    return ApiActionResult(
      ok: j['ok'] == true,
      error: j['error']?.toString(),
    );
  }
}
