import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/f9p_models.dart';
import '../services/f9p_api_client.dart';
import '../services/m2_ap_client.dart';
import '../services/wifi_scanner_service.dart';
import '../theme/app_theme.dart';

class WifiScannerCard extends StatefulWidget {
  final F9pApiClient api;
  final BoardWifiStatus? boardWifi;
  final Future<void> Function() onRefreshStatus;

  const WifiScannerCard({
    super.key,
    required this.api,
    required this.boardWifi,
    required this.onRefreshStatus,
  });

  @override
  State<WifiScannerCard> createState() => _WifiScannerCardState();
}

class _WifiScannerCardState extends State<WifiScannerCard> {
  static const _prefApHostKey = 'm2_ap_host';
  static const _prefApPortKey = 'm2_ap_port';
  static const _prefDevHostKey = 'm2_dev_host';
  static const _prefLastApSsidKey = 'm2_last_ap_ssid';

  final M2ApClient _m2Client = M2ApClient();
  final WifiScannerService _wifiScanner = WifiScannerService();

  final TextEditingController _apHostCtrl =
      TextEditingController(text: '192.168.2.100');
  final TextEditingController _apPortCtrl = TextEditingController(text: '8000');
  final TextEditingController _devHostCtrl =
      TextEditingController(text: '192.168.2.103');
  final TextEditingController _targetSsidCtrl = TextEditingController();

  bool _isLoadingAp = false;
  bool _isBinding = false;
  bool _isScanningWireless = false;
  bool _hasScannedWireless = false;
  bool _autoPoll = true;
  Timer? _pollTimer;

  M2WifiInfo? _m2Info;
  List<WifiNetworkInfo> _wpsAps = const [];
  String? _errorMsg;
  String? _infoNote;
  DateTime? _lastUpdatedAt;

  @override
  void initState() {
    super.initState();
    _loadPrefsAndStart();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _apHostCtrl.dispose();
    _apPortCtrl.dispose();
    _devHostCtrl.dispose();
    _targetSsidCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrefsAndStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedApHost = prefs.getString(_prefApHostKey);
      final savedApPort = prefs.getInt(_prefApPortKey);
      final savedDevHost = prefs.getString(_prefDevHostKey);
      final savedApSsid = prefs.getString(_prefLastApSsidKey);

      if (savedApHost != null && savedApHost.isNotEmpty) {
        _apHostCtrl.text = savedApHost;
      }
      if (savedApPort != null && savedApPort > 0) {
        _apPortCtrl.text = savedApPort.toString();
      }
      if (savedDevHost != null && savedDevHost.isNotEmpty) {
        _devHostCtrl.text = savedDevHost;
      }
      if (savedApSsid != null && savedApSsid.isNotEmpty) {
        _targetSsidCtrl.text = savedApSsid;
      }
    } catch (_) {}
    _syncClientTarget();
    await _refreshM2Info(silent: true);
    _restartPollTimer();
  }

  void _syncClientTarget() {
    final host = _apHostCtrl.text.trim();
    final port = int.tryParse(_apPortCtrl.text.trim()) ?? 8000;
    _m2Client.host = host.isEmpty ? '192.168.2.100' : host;
    _m2Client.port = port;
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefApHostKey, _m2Client.host);
      await prefs.setInt(_prefApPortKey, _m2Client.port);
      await prefs.setString(_prefDevHostKey, _devHostCtrl.text.trim());
      if (_targetSsidCtrl.text.trim().isNotEmpty) {
        await prefs.setString(_prefLastApSsidKey, _targetSsidCtrl.text.trim());
      }
    } catch (_) {}
  }

  void _restartPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_autoPoll) {
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_isLoadingAp && !_isBinding) {
          _refreshM2Info(silent: true);
        }
      });
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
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

  Future<void> _refreshM2Info({bool silent = false}) async {
    _syncClientTarget();
    if (!silent) {
      await _savePrefs();
    }
    if (_isLoadingAp) return;
    setState(() {
      _isLoadingAp = true;
      if (!silent) _errorMsg = null;
    });
    try {
      final info = await _m2Client.fetchWifiInfo();
      if (!mounted) return;
      if (info.ssid.isNotEmpty) {
        _targetSsidCtrl.text = info.ssid;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_prefLastApSsidKey, info.ssid);
        } catch (_) {}
      }
      setState(() {
        _m2Info = info;
        _errorMsg = null;
        _lastUpdatedAt = DateTime.now();
      });
      if (!silent) {
        _showSnack('M2 AP synced (${info.mode} · ${info.ssid})');
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _errorMsg =
              'Cannot reach M2 AP at http://${_m2Client.host}:${_m2Client.port}/wifi_info ($e)';
        });
        _showSnack('M2 AP unreachable: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingAp = false);
      }
    }
  }

  Future<void> _bindDevKeepExisting() async {
    final targetSsid = _targetSsidCtrl.text.trim();
    final devHost = _devHostCtrl.text.trim().isEmpty
        ? '192.168.2.103'
        : _devHostCtrl.text.trim();

    if (targetSsid.isEmpty) {
      _showSnack(
          'Target M2 AP SSID is empty. Refresh M2 AP first or enter SSID.',
          isError: true);
      return;
    }

    await _savePrefs();
    setState(() {
      _isBinding = true;
      _errorMsg = null;
      _infoNote = null;
    });

    try {
      final res = await _m2Client.bindDevToSsid(
        devHost: devHost,
        devPort: 8000,
        targetSsid: targetSsid,
        keepExist: true,
      );
      if (!mounted) return;
      if (res.success) {
        final msg =
            'Bound $devHost to $targetSsid (keep_exist=true). Existing M2 AP devices were NOT disconnected. 103 is joining $targetSsid in STA Mode...';
        setState(() => _infoNote = msg);
        _showSnack('103 bound to $targetSsid (existing bindings preserved)');
        await Future.delayed(const Duration(seconds: 2));
        await _refreshM2Info(silent: true);
        await widget.onRefreshStatus();
      } else {
        final err =
            res.message.isEmpty ? '103 rejected manual_bind request' : res.message;
        setState(() => _errorMsg = err);
        _showSnack(err, isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg =
            'Failed to reach 103 at http://$devHost:8000/manual_bind ($e). Connect 103 via LAN or use Wireless Setup below.';
      });
      _showSnack('Bind failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isBinding = false);
      }
    }
  }

  Future<void> _scanWirelessWpsAp() async {
    if (_isScanningWireless) return;
    setState(() {
      _isScanningWireless = true;
      _errorMsg = null;
    });
    try {
      final list = await _wifiScanner.scan();
      if (!mounted) return;
      setState(() {
        _wpsAps = list;
        _hasScannedWireless = true;
      });
      _showSnack(
        list.isEmpty
            ? 'No WPS-active 103 temporary AP found (hold 103 physical button for 2s)'
            : 'Found ${list.length} WPS-active M2_* temporary AP(s)',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Wireless WPS scan failed: $e';
        _hasScannedWireless = true;
      });
      _showSnack('Wireless scan failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isScanningWireless = false);
      }
    }
  }

  Future<void> _wirelessConnectAndBind(WifiNetworkInfo ap) async {
    final targetSsid = _targetSsidCtrl.text.trim();
    if (targetSsid.isEmpty) {
      _showSnack(
          'Target M2 AP SSID is empty. Refresh M2 AP first so the App remembers its SSID.',
          isError: true);
      return;
    }

    setState(() {
      _isBinding = true;
      _errorMsg = null;
      _infoNote =
          'Connecting temporarily to ${ap.displaySsid} via WPS-PBC to deliver $targetSsid...';
    });

    try {
      await _wifiScanner.wpsBind(ap);
      if (!mounted) return;
      await Future.delayed(const Duration(seconds: 2));
      await _bindDevKeepExisting();
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = 'Wireless WPS connect failed: $e');
      _showSnack('Wireless WPS connect failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isBinding = false);
      }
    }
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

  Widget _kvRow(String label, String value, {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x66334155), width: 0.8)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(label,
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
          ),
          Expanded(
            flex: 6,
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: valueColor ?? AppColors.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final info = _m2Info;

    String statusBadge = 'M2 AP Offline';
    Color statusColor = AppColors.muted;
    if (info != null) {
      if (info.connected || info.connectedDevCnt > 0) {
        statusBadge = 'M2 AP · ${info.connectedDevCnt} DEV Connected';
        statusColor = AppColors.success;
      } else {
        statusBadge = 'M2 AP · Ready (${info.state})';
        statusColor = AppColors.warning;
      }
    }

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppColors.border, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.wifi_protected_setup,
                    color: AppColors.accentCyan, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '7. M2 AP Binding (Preserve Existing Devices)',
                    style: TextStyle(
                      color: Color(0xFF60A5FA),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _badge(statusBadge, statusColor),
              ],
            ),
            const Divider(color: AppColors.border, height: 20),
            const Text(
              'Adds 103 to your current M2 AP SSID using keep_exist=true WITHOUT triggering M2 AP /wps (so existing bound devices NEVER disconnect):\n'
              '• LAN / Existing Link: Refresh M2 AP to auto-fill its SSID, then click "Bind 103 to Current M2 AP".\n'
              '• Wireless Setup (no cable): Hold 103 physical button (~2s) until LED flashes, scan WPS-Active 103 AP below, and click "Wireless Bind".',
              style:
                  TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.45),
            ),
            const SizedBox(height: 14),

            // M2 AP & 103 DEV address inputs
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 165,
                  child: TextField(
                    controller: _apHostCtrl,
                    decoration: const InputDecoration(
                      labelText: 'M2 AP IP',
                      hintText: '192.168.2.100',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _refreshM2Info(),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: TextField(
                    controller: _apPortCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Port',
                      hintText: '8000',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _refreshM2Info(),
                  ),
                ),
                SizedBox(
                  width: 165,
                  child: TextField(
                    controller: _devHostCtrl,
                    decoration: const InputDecoration(
                      labelText: '103 DEV IP',
                      hintText: '192.168.2.103',
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 215,
                  child: TextField(
                    controller: _targetSsidCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Target M2 AP SSID',
                      hintText: 'Auto-filled from M2 AP',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Action buttons
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _isBinding ? null : _bindDevKeepExisting,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: AppColors.bg,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 15, vertical: 10),
                  ),
                  icon: _isBinding
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.bg,
                          ),
                        )
                      : const Icon(Icons.add_link, size: 18),
                  label: Text(
                    _isBinding
                        ? 'Binding 103...'
                        : 'Bind 103 to Current M2 AP (Keep Existing)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _isLoadingAp ? null : () => _refreshM2Info(),
                  icon: _isLoadingAp
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 17),
                  label: const Text('Refresh M2 AP'),
                ),
                FilterChip(
                  selected: _autoPoll,
                  onSelected: (v) {
                    setState(() => _autoPoll = v);
                    _restartPollTimer();
                  },
                  avatar: Icon(
                    _autoPoll ? Icons.sync : Icons.sync_disabled,
                    size: 16,
                    color: _autoPoll ? AppColors.accentCyan : AppColors.muted,
                  ),
                  label: const Text('Auto-Poll (3s)'),
                  selectedColor: AppColors.accentCyan.withValues(alpha: 0.18),
                  checkmarkColor: AppColors.accentCyan,
                  side: BorderSide(
                    color: _autoPoll ? AppColors.accentCyan : AppColors.border,
                  ),
                ),
                if (_lastUpdatedAt != null)
                  Text(
                    'Updated: ${_formatTime(_lastUpdatedAt!)}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
              ],
            ),

            if (_infoNote != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.accentCyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.accentCyan),
                ),
                child: Text(
                  _infoNote!,
                  style: const TextStyle(
                      color: AppColors.accentCyan, fontSize: 12.5),
                ),
              ),
            ],

            if (_errorMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.danger),
                ),
                child: Text(
                  _errorMsg!,
                  style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Live M2 AP Status Panel
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  _kvRow(
                    'M2 AP Mode / State',
                    info == null ? '-' : '${info.mode} / ${info.state}',
                    valueColor: statusColor,
                  ),
                  _kvRow(
                    'M2 AP SSID (Preserved)',
                    info == null || info.ssid.isEmpty ? '-' : info.ssid,
                  ),
                  _kvRow(
                    'Connected DEV Devices',
                    info == null ? '-' : '${info.connectedDevCnt}',
                    valueColor: (info?.connectedDevCnt ?? 0) > 0
                        ? AppColors.success
                        : AppColors.warning,
                  ),
                  _kvRow(
                    'RF Frequency / Link Speed',
                    info == null
                        ? '-'
                        : '${info.freqMhz} MHz · ${info.linkSpeedMbps} Mbps',
                  ),
                  _kvRow(
                    'Link Signal (RSSI)',
                    info == null || info.rssiDbm == 0
                        ? '-'
                        : '${info.rssiDbm} dBm',
                    valueColor: (info?.rssiDbm ?? -100) >= -70
                        ? AppColors.success
                        : AppColors.warning,
                  ),
                  _kvRow(
                    'M2 Firmware Version',
                    info == null || info.version.isEmpty ? '-' : info.version,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Secondary Wireless Setup section (strictly WPS-PBC active M2_* temporary APs only)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Wireless Setup (when 103 has no cable — WPS-Active 103 AP only)',
                style: TextStyle(
                    color: AppColors.accentCyan,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ElevatedButton.icon(
                      onPressed: (_isScanningWireless || _isBinding)
                          ? null
                          : _scanWirelessWpsAp,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentCyan,
                        foregroundColor: AppColors.bg,
                      ),
                      icon: _isScanningWireless
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.bg,
                              ),
                            )
                          : const Icon(Icons.radar, size: 17),
                      label: Text(_isScanningWireless
                          ? 'Scanning WPS-Active 103...'
                          : 'Scan WPS-Active 103 AP'),
                    ),
                  ),
                ),
                if (_hasScannedWireless && _wpsAps.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No WPS-PBC active M2_* device found. Hold the physical WPS button on 103 for ~2 seconds until LED flashes, then scan again.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  )
                else if (_wpsAps.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Action')),
                        DataColumn(label: Text('Signal')),
                        DataColumn(label: Text('SSID')),
                        DataColumn(label: Text('BSSID')),
                        DataColumn(label: Text('WPS')),
                      ],
                      rows: _wpsAps.map((ap) {
                        return DataRow(cells: [
                          DataCell(
                            ElevatedButton.icon(
                              onPressed: _isBinding
                                  ? null
                                  : () => _wirelessConnectAndBind(ap),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.success,
                                foregroundColor: AppColors.bg,
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.link, size: 14),
                              label: const Text('Wireless Bind',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ),
                          DataCell(Text('${ap.rssiDbm} dBm (${ap.signalPercent}%)')),
                          DataCell(Text(ap.displaySsid)),
                          DataCell(SelectableText(ap.bssid)),
                          DataCell(_badge('WPS-PBC Active', AppColors.success)),
                        ]);
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
