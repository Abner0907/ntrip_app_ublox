import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:f9p_ntrip_console/models/f9p_models.dart';

void main() {
  test('FullServerSnapshot parses /api/status JSON accurately', () {
    const rawJson = '''
    {
      "status": {
        "connected": true,
        "current_baudrate": 460800,
        "module_name": "ZED-F9P",
        "fw_version": "HPG 1.32",
        "proto_version": "27.31",
        "hw_version": "00190000",
        "fix_type": 6,
        "num_sv": 28,
        "latitude_deg": 31.32601234,
        "longitude_deg": 120.91905678,
        "altitude_ellipsoid_m": 35.1234,
        "altitude_msl_m": 22.5,
        "h_acc_m": 0.014,
        "v_acc_m": 0.021,
        "pdop": 1.12,
        "svin_active": false,
        "svin_valid": true,
        "svin_dur_s": 60,
        "svin_mean_acc_m": 0.015,
        "svin_obs": 60,
        "svin_lat_deg": 31.326,
        "svin_lon_deg": 120.919,
        "svin_alt_m": 35.1,
        "total_rtcm_bytes": 102400,
        "total_rtcm_packets": 512,
        "last_config_result": "OK",
        "rtcm_counts": {"1005": 100, "1074": 200}
      },
      "config": {
        "serial_port": "/dev/ttyLP7",
        "target_baudrate": 460800,
        "msm_mode": 4,
        "active_mountpoint": "RTCM33GRCE",
        "enable_gps": true,
        "enable_glonass": true,
        "enable_beidou": true,
        "enable_galileo": true,
        "rtcm_1005_rate": 1,
        "rtcm_msm_rate": 1,
        "base_mode": 2,
        "svin_min_dur_s": 60,
        "svin_acc_limit_m": 2.0,
        "fixed_lat_deg": 31.326,
        "fixed_lon_deg": 120.919,
        "fixed_alt_m": 35.1
      },
      "server": {
        "port_wgs84": 8002,
        "port_cgcs2000": 8003,
        "username": "ntrip_univer",
        "password": "1001"
      },
      "ext_ntrip": {
        "host": "114.111.30.88",
        "port": 8002,
        "mountpoint": "RTCM33GRCE",
        "username": "qx12511",
        "password": "secret",
        "use_proxy": true,
        "proxy_host": "192.168.1.90",
        "proxy_port": 8080,
        "auto_apply_fixed": true,
        "required_fixed_epochs": 5,
        "gateway_pc_ip": "192.168.2.10",
        "active": true,
        "connected": true,
        "state_msg": "RTK Fixed Converging",
        "rx_bytes": 4096,
        "tx_gga_count": 3,
        "fixed_epoch_count": 4,
        "fixed_samples_count": 4,
        "calibrated_lat_deg": 31.32601234,
        "calibrated_lon_deg": 120.91905678,
        "calibrated_alt_m": 35.123,
        "calibrated_hacc_m": 0.014,
        "calibration_completed": false
      },
      "clients": [
        {
          "ip": "192.168.2.110",
          "port": 51234,
          "server_port": 8002,
          "mountpoint": "RTCM33GRCE",
          "username": "ntrip_univer",
          "user_agent": "NTRIP MAVLink/1.0",
          "bytes_sent": 20480,
          "packets_sent": 100,
          "uptime_s": 42
        }
      ]
    }
    ''';

    final snap = FullServerSnapshot.fromJson(
      jsonDecode(rawJson) as Map<String, dynamic>,
    );

    expect(snap.status.connected, isTrue);
    expect(snap.status.fixType, 6);
    expect(snap.status.fixTypeLabel, contains('RTK Fixed'));
    expect(snap.status.rtcmCounts['1005'], 100);
    expect(snap.config.baseMode, 2);
    expect(snap.server.portWgs84, 8002);
    expect(snap.extNtrip.useProxy, isTrue);
    expect(snap.extNtrip.fixedEpochCount, 4);
    expect(snap.clients.length, 1);
    expect(snap.clients.first.mountpoint, 'RTCM33GRCE');
  });
}
