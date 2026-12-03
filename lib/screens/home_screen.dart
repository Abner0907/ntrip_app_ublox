import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/f9p_models.dart';
import '../services/f9p_api_client.dart';
import '../services/local_http_proxy.dart';
import '../theme/app_theme.dart';
import '../widgets/wifi_scanner_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final F9pApiClient _api = F9pApiClient();
  late final LocalHttpProxyService _localProxy;

  Timer? _pollTimer;
  bool _autoPoll = true;
  bool _isFetching = false;
  bool _firstSyncDone = false;
  bool _lastCalibCompleted = false;
  bool _isLocking = false;
  bool _isBusyAction = false;
  bool _hasSavedExtPrefs = false;
  bool _wantExtLoggedIn = false;
  bool _extConnectedOnce = false;
  DateTime? _lastAutoReconnectAt;
  int _navIndex = 0;

  FullServerSnapshot? _snapshot;
  String? _connectionError;

  // Server connection controllers
  final _srvHostCtrl = TextEditingController(text: '192.168.2.133');
  final _srvPortCtrl = TextEditingController(text: '8002');

  // External NTRIP calibration controllers (only keeps last-entered values)
  final _extHostCtrl = TextEditingController(text: '103.143.19.54');
  final _extPortCtrl = TextEditingController(text: '8002');
  final _extMountCtrl = TextEditingController(text: 'RTCM33GRCEJpro');
  final _extUserCtrl = TextEditingController(text: 'xnny94649');
  final _extPassCtrl = TextEditingController(text: '78366');

  // Local RTCM / Mountpoint config controllers
  String _cfgMountpoint = 'RTCM33GRCE';
  int _cfgMsmMode = 4;
  bool _cfgGps = true;
  bool _cfgGlo = true;
  bool _cfgBds = true;
  bool _cfgGal = true;
  int _cfgBaud = 460800;
  final _cfgMsmRateCtrl = TextEditingController(text: '1');
  final _cfg1005RateCtrl = TextEditingController(text: '1');

  // Base station mode (TMODE3) & local NTRIP auth
  // 1 = Survey-In, 2 = Fixed (Locked/Live), 3 = Fixed (Manual Custom)
  int _cfgBaseMode = 1;
  final _cfgSvinDurCtrl = TextEditingController(text: '60');
  final _cfgSvinAccCtrl = TextEditingController(text: '2.0');
  final _cfgFixLatCtrl = TextEditingController(text: '30.0');
  final _cfgFixLonCtrl = TextEditingController(text: '120.0');
  final _cfgFixAltCtrl = TextEditingController(text: '10.0');
  final _cfgManualLatCtrl = TextEditingController(text: '30.00000000');
  final _cfgManualLonCtrl = TextEditingController(text: '120.00000000');
  final _cfgManualAltCtrl = TextEditingController(text: '10.0000');
  final _cfgNtripUserCtrl = TextEditingController(text: 'ntrip_univer');
  final _cfgNtripPassCtrl = TextEditingController(text: '1001');

  @override
  void initState() {
    super.initState();
    _localProxy = LocalHttpProxyService(
      onStateChanged: () {
        if (mounted) setState(() {});
      },
    );
    _initPrefsAndStart();
  }

  Future<void> _initPrefsAndStart() async {
    final prefs = await SharedPreferences.getInstance();
    final savedHost = prefs.getString('server_host') ?? '192.168.2.133';
    final savedPort = prefs.getInt('server_port') ?? 8002;
    _srvHostCtrl.text = savedHost;
    _srvPortCtrl.text = savedPort.toString();
    _api.host = savedHost;
    _api.port = savedPort;

    // Restore last-entered external NTRIP account/node/mountpoint if saved
    final savedExtHost = prefs.getString('ext_host');
    if (savedExtHost != null && savedExtHost.isNotEmpty) {
      _hasSavedExtPrefs = true;
      _extHostCtrl.text = savedExtHost;
      _extPortCtrl.text = (prefs.getInt('ext_port') ?? 8002).toString();
      _extMountCtrl.text = prefs.getString('ext_mount') ?? 'RTCM33GRCEJpro';
      _extUserCtrl.text = prefs.getString('ext_user') ?? '';
      _extPassCtrl.text = prefs.getString('ext_pass') ?? '';
    }

    // Restore saved manual fixed base coordinates if available
    final savedManLat = prefs.getString('manual_fix_lat');
    if (savedManLat != null && savedManLat.isNotEmpty) {
      _cfgManualLatCtrl.text = savedManLat;
      _cfgManualLonCtrl.text = prefs.getString('manual_fix_lon') ?? '120.00000000';
      _cfgManualAltCtrl.text = prefs.getString('manual_fix_alt') ?? '10.0000';
    }

    if (mounted) setState(() {});

    _fetchStatus();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_autoPoll) {
        _fetchStatus();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _localProxy.stop(notify: false);
    _api.dispose();
    for (final c in [
      _srvHostCtrl,
      _srvPortCtrl,
      _extHostCtrl,
      _extPortCtrl,
      _extMountCtrl,
      _extUserCtrl,
      _extPassCtrl,
      _cfgMsmRateCtrl,
      _cfg1005RateCtrl,
      _cfgSvinDurCtrl,
      _cfgSvinAccCtrl,
      _cfgFixLatCtrl,
      _cfgFixLonCtrl,
      _cfgFixAltCtrl,
      _cfgManualLatCtrl,
      _cfgManualLonCtrl,
      _cfgManualAltCtrl,
      _cfgNtripUserCtrl,
      _cfgNtripPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: TextStyle(
            color: isError ? Colors.white : AppColors.bg,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: isError ? AppColors.danger : AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _applyServerEndpoint() async {
    final host = _srvHostCtrl.text.trim();
    final port = int.tryParse(_srvPortCtrl.text.trim()) ?? 8002;
    if (host.isEmpty) {
      _showToast('Please enter a valid server IP', isError: true);
      return;
    }
    _api.host = host;
    _api.port = port;
    _firstSyncDone = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_host', host);
    await prefs.setInt('server_port', port);
    _showToast('Switched to http://$host:$port');
    await _fetchStatus();
  }

  Future<void> _fetchStatus() async {
    if (_isFetching) return;
    _isFetching = true;
    try {
      final snap = await _api.fetchStatus();
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _connectionError = null;

        if (!_firstSyncDone) {
          _firstSyncDone = true;
          _syncFormFromSnapshot(snap);
        }

        if (snap.extNtrip.active && snap.extNtrip.connected) {
          _extConnectedOnce = true;
        }

        // Auto-sync fixed coordinates when locked on server
        if (snap.extNtrip.calibrationCompleted && !_lastCalibCompleted) {
          _lastCalibCompleted = true;
          _syncLockedCoordsToBaseForm(snap);
          _wantExtLoggedIn = false;
          _extConnectedOnce = false;
          if (_localProxy.isRunning) {
            _localProxy.stop(notify: false);
          }
          _showToast('Calibrated position locked as Fixed Base Station!');
        } else if (!snap.extNtrip.calibrationCompleted) {
          _lastCalibCompleted = false;
        }
      });

      // Keep logged in & correcting if an established connection drops unexpectedly
      if (_wantExtLoggedIn &&
          _extConnectedOnce &&
          !snap.extNtrip.active &&
          !_isBusyAction) {
        final now = DateTime.now();
        if (_lastAutoReconnectAt == null ||
            now.difference(_lastAutoReconnectAt!).inSeconds >= 4) {
          _lastAutoReconnectAt = now;
          _startExtCalibration(isAutoReconnect: true);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionError = e.toString();
      });
    } finally {
      _isFetching = false;
    }
  }

  void _syncFormFromSnapshot(FullServerSnapshot snap) {
    final cfg = snap.config;
    _cfgMountpoint =
        (cfg.activeMountpoint == 'RTCM33GRC') ? 'RTCM33GRC' : 'RTCM33GRCE';
    _cfgMsmMode = (cfg.msmMode == 7) ? 7 : 4;
    _cfgGps = cfg.enableGps;
    _cfgGlo = cfg.enableGlonass;
    _cfgBds = cfg.enableBeidou;
    _cfgGal = cfg.enableGalileo;
    const allowedBauds = [460800, 230400, 115200, 921600, 38400];
    _cfgBaud = allowedBauds.contains(cfg.targetBaudrate)
        ? cfg.targetBaudrate
        : 460800;
    _cfgMsmRateCtrl.text = cfg.rtcmMsmRate.toString();
    _cfg1005RateCtrl.text = cfg.rtcm1005Rate.toString();
    _cfgBaseMode = (cfg.baseMode == 2) ? 2 : 1;
    _cfgSvinDurCtrl.text = cfg.svinMinDurS.toString();
    _cfgSvinAccCtrl.text = cfg.svinAccLimitM.toString();
    _cfgFixLatCtrl.text = cfg.fixedLatDeg.toStringAsFixed(8);
    _cfgFixLonCtrl.text = cfg.fixedLonDeg.toStringAsFixed(8);
    _cfgFixAltCtrl.text = cfg.fixedAltM.toStringAsFixed(4);
    _cfgNtripUserCtrl.text = snap.server.username;
    _cfgNtripPassCtrl.text = snap.server.password;

    // Only sync board's external NTRIP fields if user has never saved local credentials
    if (!_hasSavedExtPrefs && snap.extNtrip.active) {
      final ext = snap.extNtrip;
      _extHostCtrl.text = ext.host;
      _extPortCtrl.text = ext.port.toString();
      _extMountCtrl.text = ext.mountpoint;
      _extUserCtrl.text = ext.username;
      _extPassCtrl.text = ext.password;
    }
  }

  Future<void> _saveExtPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ext_host', _extHostCtrl.text.trim());
    await prefs.setInt('ext_port', int.tryParse(_extPortCtrl.text.trim()) ?? 8002);
    await prefs.setString('ext_mount', _extMountCtrl.text.trim());
    await prefs.setString('ext_user', _extUserCtrl.text.trim());
    await prefs.setString('ext_pass', _extPassCtrl.text.trim());
    _hasSavedExtPrefs = true;
  }

  Future<void> _startExtCalibration({bool isAutoReconnect = false}) async {
    setState(() => _isBusyAction = true);
    try {
      await _saveExtPrefs();
      if (!isAutoReconnect) {
        _wantExtLoggedIn = true;
        _extConnectedOnce = false;
      }

      // Automatically use the current platform's network (Wi-Fi / 4G / Ethernet)
      final relayPort = await _localProxy.start(0);
      final localIp = await _localProxy.detectLocalIpTo(
        _api.host,
        _api.port,
        serverReportedClientIp: _snapshot?.extNtrip.gatewayPcIp,
      );

      final useAutoRelay = (localIp != null && localIp.isNotEmpty);
      final res = await _api.startExtCalibration(
        host: _extHostCtrl.text.trim(),
        port: int.tryParse(_extPortCtrl.text.trim()) ?? 8002,
        mountpoint: _extMountCtrl.text.trim(),
        username: _extUserCtrl.text.trim(),
        password: _extPassCtrl.text.trim(),
        useProxy: useAutoRelay,
        proxyHost: localIp ?? '',
        proxyPort: relayPort,
        // Always stay logged in & continuously correcting until manual logout
        autoApplyFixed: false,
        requiredFixedEpochs: 5,
      );
      if (res.ok) {
        if (!isAutoReconnect) {
          _showToast('Logged in to External NTRIP. Continuous correction active until manual logout.');
        }
        await _fetchStatus();
      } else {
        _wantExtLoggedIn = false;
        await _localProxy.stop(notify: false);
        _showToast('Login failed: ${res.error ?? "Unknown error"}', isError: true);
      }
    } catch (e) {
      if (!isAutoReconnect) {
        _wantExtLoggedIn = false;
      }
      await _localProxy.stop(notify: false);
      _showToast('Request failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusyAction = false);
    }
  }

  Future<void> _stopExtCalibration() async {
    setState(() {
      _isBusyAction = true;
      _wantExtLoggedIn = false;
      _extConnectedOnce = false;
    });
    try {
      final res = await _api.stopExtCalibration();
      await _localProxy.stop(notify: false);
      if (res.ok) {
        _showToast('Logged out of External NTRIP and restored Base Station mode');
        await _fetchStatus();
      } else {
        _showToast('Logout failed: ${res.error ?? "Unknown error"}', isError: true);
      }
    } catch (e) {
      _showToast('Request failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusyAction = false);
    }
  }

  void _syncLockedCoordsToBaseForm(FullServerSnapshot snap) {
    final useConfigFixed = snap.config.baseMode == 2 &&
        (snap.config.fixedLatDeg != 0 || snap.config.fixedLonDeg != 0);
    final lat = useConfigFixed
        ? snap.config.fixedLatDeg
        : snap.extNtrip.calibratedLatDeg;
    final lon = useConfigFixed
        ? snap.config.fixedLonDeg
        : snap.extNtrip.calibratedLonDeg;
    final alt = useConfigFixed
        ? snap.config.fixedAltM
        : snap.extNtrip.calibratedAltM;

    _cfgBaseMode = 2;
    if (lat != 0 || lon != 0) {
      _cfgFixLatCtrl.text = lat.toStringAsFixed(8);
      _cfgFixLonCtrl.text = lon.toStringAsFixed(8);
      _cfgFixAltCtrl.text = alt.toStringAsFixed(4);
    }
  }

  Future<void> _lockCurrentPosAsBase() async {
    if (_isLocking) return;
    setState(() => _isLocking = true);
    try {
      final res = await _api.lockCurrentPositionAsBase();
      if (res.ok) {
        _wantExtLoggedIn = false;
        _extConnectedOnce = false;
        await _localProxy.stop(notify: false);

        // Fetch fresh server snapshot so Section 5 gets the exact locked converged coordinates
        try {
          final fresh = await _api.fetchStatus();
          if (mounted) {
            setState(() {
              _snapshot = fresh;
              _connectionError = null;
              _lastCalibCompleted = fresh.extNtrip.calibrationCompleted;
              _syncLockedCoordsToBaseForm(fresh);
            });
          }
        } catch (_) {
          // Fallback to existing converged coordinates if immediate fetch fails
          final snap = _snapshot;
          if (mounted && snap != null) {
            setState(() {
              _syncLockedCoordsToBaseForm(snap);
            });
          }
        }
        _showToast('Locked converged RTK Fixed coordinates as Fixed Base Position!');
      } else {
        _showToast('Failed to lock coordinates: ${res.error ?? "Unknown error"}', isError: true);
      }
    } catch (e) {
      _showToast('Request failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isLocking = false);
    }
  }

  void _fillCurrentGpsPos() {
    final st = _snapshot?.status;
    if (st != null && (st.latitudeDeg != 0 || st.longitudeDeg != 0)) {
      _cfgFixLatCtrl.text = st.latitudeDeg.toStringAsFixed(8);
      _cfgFixLonCtrl.text = st.longitudeDeg.toStringAsFixed(8);
      _cfgFixAltCtrl.text = st.altitudeEllipsoidM.toStringAsFixed(4);
    }
  }

  Future<void> _applyF9pConfig({required bool restartTmode}) async {
    setState(() => _isBusyAction = true);
    try {
      final isManual = _cfgBaseMode == 3;
      final wireBaseMode = (_cfgBaseMode == 1) ? 1 : 2;
      final latText = isManual ? _cfgManualLatCtrl.text.trim() : _cfgFixLatCtrl.text.trim();
      final lonText = isManual ? _cfgManualLonCtrl.text.trim() : _cfgFixLonCtrl.text.trim();
      final altText = isManual ? _cfgManualAltCtrl.text.trim() : _cfgFixAltCtrl.text.trim();

      final fixedLat = double.tryParse(latText);
      final fixedLon = double.tryParse(lonText);
      final fixedAlt = double.tryParse(altText);
      if (wireBaseMode == 2 &&
          (fixedLat == null || fixedLon == null || fixedAlt == null)) {
        _showToast('Please enter valid numeric Latitude, Longitude, and Height', isError: true);
        return;
      }

      if (isManual) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('manual_fix_lat', latText);
        await prefs.setString('manual_fix_lon', lonText);
        await prefs.setString('manual_fix_alt', altText);
      }

      final res = await _api.applyConfig(
        activeMountpoint: _cfgMountpoint,
        msmMode: _cfgMsmMode,
        enableGps: _cfgGps,
        enableGlonass: _cfgGlo,
        enableBeidou: _cfgBds,
        enableGalileo: _cfgGal,
        targetBaudrate: _cfgBaud,
        rtcmMsmRate: int.tryParse(_cfgMsmRateCtrl.text.trim()) ?? 1,
        rtcm1005Rate: int.tryParse(_cfg1005RateCtrl.text.trim()) ?? 1,
        baseMode: wireBaseMode,
        svinMinDurS: int.tryParse(_cfgSvinDurCtrl.text.trim()) ?? 60,
        svinAccLimitM: double.tryParse(_cfgSvinAccCtrl.text.trim()) ?? 2.0,
        fixedLatDeg: fixedLat ?? 30.0,
        fixedLonDeg: fixedLon ?? 120.0,
        fixedAltM: fixedAlt ?? 10.0,
        ntripUser: _cfgNtripUserCtrl.text.trim(),
        ntripPass: _cfgNtripPassCtrl.text.trim(),
        restartTmode: restartTmode,
      );
      if (res.ok) {
        _showToast(isManual
            ? 'Manual Fixed Position applied to ZED-F9P and saved!'
            : 'Configuration applied to ZED-F9P and saved!');
        await _fetchStatus();
      } else {
        _showToast('Configuration failed: ${res.error ?? "Unknown error"}', isError: true);
      }
    } catch (e) {
      _showToast('Request failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusyAction = false);
    }
  }

  Future<void> _restartSurveyInNow() async {
    setState(() => _cfgBaseMode = 1);
    await _applyF9pConfig(restartTmode: true);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 960;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.card,
        elevation: 0,
        titleSpacing: 12,
        title: Row(
          children: [
            const Icon(Icons.satellite_alt, color: AppColors.accentCyan, size: 22),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'ZED-F9P NTRIP Console',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
            const SizedBox(width: 10),
            _buildConnBadge(),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _autoPoll ? 'Pause Auto-Refresh' : 'Resume Auto-Refresh (1s)',
            icon: Icon(
              _autoPoll ? Icons.pause_circle_outline : Icons.play_circle_outline,
              color: _autoPoll ? AppColors.success : AppColors.warning,
            ),
            onPressed: () => setState(() => _autoPoll = !_autoPoll),
          ),
          IconButton(
            tooltip: 'Refresh & Sync Now',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _firstSyncDone = false;
              _fetchStatus();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _buildServerBar(isWide),
          Expanded(
            child: isWide ? _buildDesktopBody() : _buildMobileBody(),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.card,
              selectedIndex: _navIndex,
              onDestinationSelected: (i) => setState(() => _navIndex = i),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: 'Status',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.my_location_outlined),
                  selectedIcon: Icon(Icons.my_location),
                  label: 'CORS',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune),
                  label: 'Config',
                ),
                NavigationDestination(
                  icon: Badge(
                    label: Text('${_snapshot?.clients.length ?? 0}'),
                    child: const Icon(Icons.devices_outlined),
                  ),
                  selectedIcon: Badge(
                    label: Text('${_snapshot?.clients.length ?? 0}'),
                    child: const Icon(Icons.devices),
                  ),
                  label: 'Clients',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.wifi_find_outlined),
                  selectedIcon: Icon(Icons.wifi_find),
                  label: 'Wi-Fi',
                ),
              ],
            ),
    );
  }

  Widget _buildConnBadge() {
    if (_connectionError != null) {
      return _badge('Offline', AppColors.danger);
    }
    final st = _snapshot?.status;
    if (st == null) {
      return _badge('Connecting...', AppColors.warning);
    }
    if (st.connected) {
      return _badge('F9P ${st.currentBaudrate} bps', AppColors.success);
    }
    return _badge('Serial Probing', AppColors.danger);
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildServerBar(bool isWide) {
    final cfg = _snapshot?.config;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF162033),
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 155,
            child: TextField(
              controller: _srvHostCtrl,
              decoration: const InputDecoration(labelText: 'Server IP'),
              onSubmitted: (_) => _applyServerEndpoint(),
            ),
          ),
          SizedBox(
            width: 82,
            child: TextField(
              controller: _srvPortCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Port'),
              onSubmitted: (_) => _applyServerEndpoint(),
            ),
          ),
          ElevatedButton.icon(
            onPressed: _applyServerEndpoint,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.link, size: 16),
            label: const Text('Connect'),
          ),
          ChoiceChip(
            label: const Text('8002 WGS84', style: TextStyle(fontSize: 11)),
            selected: _srvPortCtrl.text.trim() == '8002',
            onSelected: (_) {
              _srvPortCtrl.text = '8002';
              _applyServerEndpoint();
            },
          ),
          ChoiceChip(
            label: const Text('8003 CGCS2000', style: TextStyle(fontSize: 11)),
            selected: _srvPortCtrl.text.trim() == '8003',
            onSelected: (_) {
              _srvPortCtrl.text = '8003';
              _applyServerEndpoint();
            },
          ),
          if (isWide && cfg != null)
            Text(
              'Serial: ${cfg.serialPort} @ ${_snapshot?.status.currentBaudrate ?? 0} bps',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          if (_connectionError != null)
            Text(
              'Connection error: $_connectionError',
              style: const TextStyle(color: AppColors.danger, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopBody() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildF9pStatusCard()),
                  const SizedBox(width: 16),
                  Expanded(child: _buildBaseAndRtcmCard()),
                ],
              ),
              const SizedBox(height: 16),
              _buildExternalCalibrationCard(isWide: true),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildRtcmConfigCard()),
                  const SizedBox(width: 16),
                  Expanded(child: _buildBaseModeAndAuthCard()),
                ],
              ),
              const SizedBox(height: 16),
              _buildClientsCard(),
              const SizedBox(height: 16),
              WifiScannerCard(
                api: _api,
                boardWifi: _snapshot?.wifi,
                onRefreshStatus: _fetchStatus,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileBody() {
    final pages = [
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _buildF9pStatusCard(),
            const SizedBox(height: 12),
            _buildBaseAndRtcmCard(),
          ],
        ),
      ),
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: _buildExternalCalibrationCard(isWide: false),
      ),
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _buildRtcmConfigCard(),
            const SizedBox(height: 12),
            _buildBaseModeAndAuthCard(),
          ],
        ),
      ),
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: _buildClientsCard(),
      ),
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: WifiScannerCard(
          api: _api,
          boardWifi: _snapshot?.wifi,
          onRefreshStatus: _fetchStatus,
        ),
      ),
    ];
    return IndexedStack(index: _navIndex, children: pages);
  }

  Widget _sectionCard({
    required String title,
    Widget? trailing,
    Color? borderColor,
    required Widget child,
  }) {
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor ?? AppColors.border, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFF60A5FA),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const Divider(color: AppColors.border, height: 20),
            child,
          ],
        ),
      ),
    );
  }

  Widget _kvRow(String label, String value, {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Color(0x66334155), width: 0.8),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label,
                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: valueColor ?? AppColors.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 1. F9P Receiver Status
  Widget _buildF9pStatusCard() {
    final st = _snapshot?.status;
    return _sectionCard(
      title: '1. F9P Module & Live GNSS Position Status',
      child: Column(
        children: [
          _kvRow('Module / Firmware',
              st == null ? '-' : '${st.moduleName} / ${st.fwVersion}'),
          _kvRow('Protocol / Hardware',
              st == null ? '-' : 'PROT ${st.protoVersion} (${st.hwVersion})'),
          _kvRow(
            'GNSS Fix Status',
            st?.fixTypeLabel ?? '-',
            valueColor: st?.fixType == 6
                ? AppColors.success
                : AppColors.accentCyan,
          ),
          _kvRow(
            'Satellites Used (numSV)',
            st == null
                ? '-'
                : '${st.numSv} sats (PDOP: ${st.pdop.toStringAsFixed(2)})',
          ),
          _kvRow('Live Latitude',
              st == null ? '-' : '${st.latitudeDeg.toStringAsFixed(8)}°'),
          _kvRow('Live Longitude',
              st == null ? '-' : '${st.longitudeDeg.toStringAsFixed(8)}°'),
          _kvRow(
            'Ellipsoid / MSL Altitude',
            st == null
                ? '-'
                : '${st.altitudeEllipsoidM.toStringAsFixed(4)} m / ${st.altitudeMslM.toStringAsFixed(4)} m',
          ),
          _kvRow(
            'Accuracy (hAcc / vAcc)',
            st == null
                ? '-'
                : 'H: ${st.hAccM.toStringAsFixed(4)} m / V: ${st.vAccM.toStringAsFixed(4)} m',
            valueColor: AppColors.success,
          ),
          _kvRow('Last Config Result', st?.lastConfigResult ?? '-'),
        ],
      ),
    );
  }

  // 2. Base Station & RTCM Status
  Widget _buildBaseAndRtcmCard() {
    final st = _snapshot?.status;
    final cfg = _snapshot?.config;
    final ext = _snapshot?.extNtrip;

    String svState = 'Not Started';
    if (ext != null && ext.active) {
      svState = 'Calibrating via External NTRIP (Rover RTK Mode)...';
    } else if (cfg != null && cfg.baseMode == 2) {
      svState = 'Fixed Position Base Mode (Broadcasting RTCM 1005)';
    } else if (st != null && st.svinValid && !st.svinActive) {
      svState = 'Survey-In Completed (Valid - Broadcasting RTCM)';
    } else if (st != null && st.svinActive) {
      svState = 'Survey-In In Progress (Active)...';
    }

    String arpPos = '-';
    if (cfg != null && cfg.baseMode == 2) {
      arpPos =
          '${cfg.fixedLatDeg.toStringAsFixed(7)}°, ${cfg.fixedLonDeg.toStringAsFixed(7)}°, ${cfg.fixedAltM.toStringAsFixed(3)}m (Fixed)';
    } else if (st != null) {
      arpPos =
          '${st.svinLatDeg.toStringAsFixed(7)}°, ${st.svinLonDeg.toStringAsFixed(7)}°, ${st.svinAltM.toStringAsFixed(3)}m';
    }

    final rtcmEntries = (st?.rtcmCounts.entries.toList() ?? [])
      ..sort((a, b) => a.key.compareTo(b.key));

    return _sectionCard(
      title: '2. Base Station (TMODE3) & RTCM3 Broadcast Status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kvRow('Base Operating State', svState,
              valueColor: AppColors.accentCyan),
          _kvRow(
            'Survey-In Duration / Epochs',
            st == null ? '-' : '${st.svinDurS} s / ${st.svinObs} epochs',
          ),
          _kvRow(
            'Base Position Accuracy',
            st == null ? '-' : '${st.svinMeanAccM.toStringAsFixed(4)} m',
          ),
          _kvRow('Active Base Station ARP', arpPos),
          _kvRow(
            'Total RTCM3 Broadcast',
            st == null
                ? '-'
                : '${st.totalRtcmPackets} frames (${(st.totalRtcmBytes / 1024).toStringAsFixed(1)} KB)',
          ),
          const SizedBox(height: 10),
          const Text(
            'Local RTCM3 Output Message Counts (Msg ID: Frames):',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          if (rtcmEntries.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.border),
              ),
              child: const Text(
                'Waiting for RTCM3 output...',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: rtcmEntries.map((e) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: AppColors.text,
                      ),
                      children: [
                        const TextSpan(text: 'RTCM '),
                        TextSpan(
                          text: e.key,
                          style: const TextStyle(
                            color: AppColors.accentCyan,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        TextSpan(text: ': ${e.value}'),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  // 3. External NTRIP Calibration + Built-in HTTP Proxy
  Widget _buildExternalCalibrationCard({required bool isWide}) {
    final ext = _snapshot?.extNtrip;
    final st = _snapshot?.status;

    final isActive = ext?.active ?? false;
    final isConnected = ext?.connected ?? false;
    final hasConverged = (ext?.fixedSamplesCount ?? 0) > 0;
    final canLockNow = isActive &&
        isConnected &&
        ((st?.fixType == 6) || hasConverged) &&
        !_isLocking;

    String badgeText = 'Logged Out';
    Color badgeColor = AppColors.warning;
    if (isActive || _wantExtLoggedIn) {
      badgeText = isConnected ? 'Logged In · Correcting' : 'Connecting External NTRIP...';
      badgeColor = isConnected ? AppColors.success : AppColors.accentCyan;
    } else if (ext?.calibrationCompleted == true) {
      badgeText = 'Fixed Base Locked';
      badgeColor = AppColors.success;
    }

    final hasCalibPos = ext != null && ext.calibratedLatDeg != 0;
    final livePosStr = (st != null && (st.latitudeDeg != 0 || st.longitudeDeg != 0))
        ? '${st.latitudeDeg.toStringAsFixed(8)}°, ${st.longitudeDeg.toStringAsFixed(8)}°, ${st.altitudeEllipsoidM.toStringAsFixed(3)} m'
        : '-';
    final calibPosStr = hasCalibPos
        ? '${ext.calibratedLatDeg.toStringAsFixed(8)}°, ${ext.calibratedLonDeg.toStringAsFixed(8)}°, ${ext.calibratedAltM.toStringAsFixed(3)} m (avg hAcc=${ext.calibratedHaccM.toStringAsFixed(3)} m)'
        : '-';

    return _sectionCard(
      title: '3. External NTRIP Login & Live Correction (CORS)',
      borderColor: AppColors.primary,
      trailing: _badge(badgeText, badgeColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Automatically saves your last-entered host, port, mountpoint, username, and password. Once logged in, stays connected and continuously correcting via this device\'s network until manual logout.',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 14),

          // External NTRIP server inputs (last-entered only)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: isWide ? 180 : 185,
                child: TextField(
                  controller: _extHostCtrl,
                  decoration: const InputDecoration(labelText: 'CORS Host / IP'),
                ),
              ),
              SizedBox(
                width: 95,
                child: TextField(
                  controller: _extPortCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
              ),
              SizedBox(
                width: isWide ? 185 : 190,
                child: TextField(
                  controller: _extMountCtrl,
                  decoration: const InputDecoration(labelText: 'Mountpoint'),
                ),
              ),
              SizedBox(
                width: isWide ? 150 : 160,
                child: TextField(
                  controller: _extUserCtrl,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
              ),
              SizedBox(
                width: isWide ? 150 : 160,
                child: TextField(
                  controller: _extPassCtrl,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Action buttons
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (!isActive && !_wantExtLoggedIn)
                ElevatedButton.icon(
                  onPressed: _isBusyAction ? null : () => _startExtCalibration(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.login, size: 18),
                  label: const Text('Login External NTRIP & Start Correction'),
                )
              else
                ElevatedButton.icon(
                  onPressed: _isBusyAction ? null : _stopExtCalibration,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text('Logout (Stop Correction)'),
                ),
              ElevatedButton.icon(
                onPressed: canLockNow ? _lockCurrentPosAsBase : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: AppColors.bg,
                ),
                icon: const Icon(Icons.push_pin, size: 16),
                label: Text(
                  _isLocking
                      ? 'Locking Fixed Base Position...'
                      : (hasConverged
                          ? 'Lock Converged Position as Base (avg ${ext!.fixedSamplesCount} epochs)'
                          : 'Lock Live F9P Position as Fixed Base'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live correction status & result box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (isActive && isConnected)
                    ? AppColors.success
                    : const Color(0xFF1E40AF),
              ),
            ),
            child: Column(
              children: [
                _kvRow(
                  'Login & Correction State',
                  ext?.stateMsg ?? '-',
                  valueColor: (isActive && isConnected)
                      ? AppColors.success
                      : AppColors.accentCyan,
                ),
                _kvRow(
                  'Live Fix Status (FixType / Sats)',
                  st == null
                      ? '-'
                      : '${st.fixTypeLabel}  |  ${st.numSv} sats (PDOP ${st.pdop.toStringAsFixed(2)})',
                  valueColor: st?.fixType == 6
                      ? AppColors.success
                      : (st?.fixType == 5 ? AppColors.warning : AppColors.accentCyan),
                ),
                _kvRow(
                  'Live Accuracy (hAcc / vAcc)',
                  st == null
                      ? '-'
                      : 'H: ${st.hAccM.toStringAsFixed(4)} m  /  V: ${st.vAccM.toStringAsFixed(4)} m',
                  valueColor: (st != null && st.hAccM < 0.05)
                      ? AppColors.success
                      : AppColors.text,
                ),
                _kvRow(
                  'RX RTCM Data / TX GGA',
                  ext == null
                      ? '0.0 KB / 0 sent'
                      : '${(ext.rxBytes / 1024).toStringAsFixed(1)} KB  /  ${ext.txGgaCount} sent',
                ),
                _kvRow(
                  'RTK Fixed Duration / Total Epochs',
                  ext == null
                      ? '0 s / 0 epochs'
                      : '${ext.fixedEpochCount} s  /  ${ext.fixedSamplesCount} epochs',
                  valueColor: AppColors.success,
                ),
                _kvRow('Live Position (Lat / Lon / H)', livePosStr),
                _kvRow(
                  'Converged Correction Result',
                  calibPosStr,
                  valueColor: hasCalibPos ? AppColors.success : AppColors.muted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 4. Local RTCM3 & Mountpoint Config
  Widget _buildRtcmConfigCard() {
    return _sectionCard(
      title: '4. Local RTCM3 Message Mode & Mountpoint Configuration',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _cfgMountpoint,
            decoration: const InputDecoration(labelText: 'Local CORS Mountpoint Preset'),
            items: const [
              DropdownMenuItem(
                value: 'RTCM33GRCE',
                child: Text('RTCM33GRCE (GPS+GLO+BDS+GAL 4-System)'),
              ),
              DropdownMenuItem(
                value: 'RTCM33GRC',
                child: Text('RTCM33GRC (GPS+GLO+BDS 3-System)'),
              ),
            ],
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _cfgMountpoint = val;
                _cfgGps = true;
                _cfgGlo = true;
                _cfgBds = true;
                _cfgGal = (val == 'RTCM33GRCE');
              });
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _cfgMsmMode,
            decoration: const InputDecoration(labelText: 'RTCM3 Observation Format (MSM4 / MSM7)'),
            items: const [
              DropdownMenuItem(
                value: 4,
                child: Text('MSM4 (Compact: 1074/1084/1094/1124 + 1005 + 1230)'),
              ),
              DropdownMenuItem(
                value: 7,
                child: Text('MSM7 (Full: 1077/1087/1097/1127 + 1005 + 1230)'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _cfgMsmMode = v);
            },
          ),
          const SizedBox(height: 12),
          const Text(
            'Enabled GNSS Constellations (RTCM3 Output)',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('GPS (G)'),
                selected: _cfgGps,
                onSelected: (v) => setState(() => _cfgGps = v),
              ),
              FilterChip(
                label: const Text('GLONASS (R)'),
                selected: _cfgGlo,
                onSelected: (v) => setState(() => _cfgGlo = v),
              ),
              FilterChip(
                label: const Text('BeiDou (C)'),
                selected: _cfgBds,
                onSelected: (v) => setState(() => _cfgBds = v),
              ),
              FilterChip(
                label: const Text('Galileo (E)'),
                selected: _cfgGal,
                onSelected: (v) => setState(() => _cfgGal = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  initialValue: _cfgBaud,
                  decoration: const InputDecoration(labelText: 'Serial Baudrate'),
                  items: const [
                    DropdownMenuItem(value: 460800, child: Text('460800 (Recommended)')),
                    DropdownMenuItem(value: 230400, child: Text('230400')),
                    DropdownMenuItem(value: 115200, child: Text('115200')),
                    DropdownMenuItem(value: 921600, child: Text('921600')),
                    DropdownMenuItem(value: 38400, child: Text('38400')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _cfgBaud = v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _cfgMsmRateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'MSM Period (s)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _cfg1005RateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '1005 Period (s)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed:
                _isBusyAction ? null : () => _applyF9pConfig(restartTmode: false),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.save, size: 16),
            label: const Text('Apply RTCM / Mountpoint Config (Keep Base Coordinates)'),
          ),
        ],
      ),
    );
  }

  // 5. Base Station Coordinate Mode (TMODE3) & Local NTRIP Auth
  Widget _buildBaseModeAndAuthCard() {
    return _sectionCard(
      title: '5. Base Station Coordinate Mode (TMODE3) & Local NTRIP Account',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _cfgBaseMode,
            decoration: const InputDecoration(labelText: 'Base Station Operating Mode'),
            items: const [
              DropdownMenuItem(
                value: 1,
                child: Text('Survey-In Autonomous Convergence Mode'),
              ),
              DropdownMenuItem(
                value: 2,
                child: Text('Fixed Position - Locked / Live Position (Immediate RTCM 1005)'),
              ),
              DropdownMenuItem(
                value: 3,
                child: Text('Fixed Position - Manual Custom Coordinates (Immediate RTCM 1005)'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _cfgBaseMode = v);
            },
          ),
          const SizedBox(height: 12),
          if (_cfgBaseMode == 1)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cfgSvinDurCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Survey-In Min Duration (s)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _cfgSvinAccCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Survey-In Accuracy Limit (m)'),
                  ),
                ),
              ],
            )
          else if (_cfgBaseMode == 2)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cfgFixLatCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Locked Lat (deg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _cfgFixLonCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Locked Lon (deg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _cfgFixAltCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Ellip Height (m)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: () {
                    setState(_fillCurrentGpsPos);
                    _showToast('Filled with current live F9P coordinates');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: AppColors.bg,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  icon: const Icon(Icons.my_location, size: 15),
                  label: const Text('Fill with Current Live F9P Coordinates'),
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter custom reference coordinates manually (saved locally, independent of live locked coordinates):',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cfgManualLatCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Manual Lat (deg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _cfgManualLonCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Manual Lon (deg)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _cfgManualAltCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Manual Height (m)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: _isBusyAction
                      ? null
                      : () => _applyF9pConfig(restartTmode: true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accentCyan,
                    foregroundColor: AppColors.bg,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  icon: const Icon(Icons.edit_location_alt, size: 15),
                  label: const Text('Apply Manual Fixed Coordinates Now'),
                ),
              ],
            ),
          const Divider(color: AppColors.border, height: 24),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cfgNtripUserCtrl,
                  decoration: const InputDecoration(labelText: 'Local NTRIP Username'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _cfgNtripPassCtrl,
                  decoration: const InputDecoration(labelText: 'Local NTRIP Password'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _isBusyAction
                    ? null
                    : () => _applyF9pConfig(restartTmode: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.check_circle, size: 16),
                label: const Text('Apply All & Restart Base Mode'),
              ),
              ElevatedButton.icon(
                onPressed: _isBusyAction ? null : _restartSurveyInNow,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.warning,
                  foregroundColor: AppColors.bg,
                ),
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Restart Survey-In'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 6. Connected NTRIP Clients
  Widget _buildClientsCard() {
    final clients = _snapshot?.clients ?? [];
    return _sectionCard(
      title: '6. Connected NTRIP Clients (${clients.length})',
      child: clients.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No NTRIP clients connected',
                  style: TextStyle(color: AppColors.muted),
                ),
              ),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: const TextStyle(
                  color: AppColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
                dataTextStyle: const TextStyle(
                  color: AppColors.text,
                  fontSize: 12.5,
                  fontFamily: 'monospace',
                ),
                columns: const [
                  DataColumn(label: Text('Client Address')),
                  DataColumn(label: Text('Port')),
                  DataColumn(label: Text('Mountpoint')),
                  DataColumn(label: Text('Username')),
                  DataColumn(label: Text('User-Agent')),
                  DataColumn(label: Text('Data Sent')),
                  DataColumn(label: Text('Uptime')),
                ],
                rows: clients.map((c) {
                  return DataRow(
                    cells: [
                      DataCell(Text('${c.ip}:${c.port}')),
                      DataCell(Text('${c.serverPort}')),
                      DataCell(_badge(c.mountpoint, AppColors.success)),
                      DataCell(Text(c.username.isEmpty ? '-' : c.username)),
                      DataCell(Text(c.userAgent.isEmpty ? '-' : c.userAgent)),
                      DataCell(Text(
                          '${c.packetsSent} frames (${(c.bytesSent / 1024).toStringAsFixed(1)} KB)')),
                      DataCell(Text('${c.uptimeS} s')),
                    ],
                  );
                }).toList(),
              ),
            ),
    );
  }
}
