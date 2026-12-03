import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/f9p_models.dart';
import '../services/f9p_api_client.dart';
import '../services/m2_ap_client.dart';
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

  final M2ApClient _m2Client = M2ApClient();
  final TextEditingController _apHostCtrl =
      TextEditingController(text: '192.168.2.100');
  final TextEditingController _apPortCtrl = TextEditingController(text: '8000');

  bool _isLoadingAp = false;
  bool _autoPoll = true;
  Timer? _pollTimer;

  M2WifiInfo? _m2Info;
  String? _errorMsg;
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
    super.dispose();
  }

  Future<void> _loadPrefsAndStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedApHost = prefs.getString(_prefApHostKey);
      final savedApPort = prefs.getInt(_prefApPortKey);
      if (savedApHost != null && savedApHost.isNotEmpty) {
        _apHostCtrl.text = savedApHost;
      }
      if (savedApPort != null && savedApPort > 0) {
        _apPortCtrl.text = savedApPort.toString();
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
    } catch (_) {}
  }

  void _restartPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_autoPoll) {
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_isLoadingAp) {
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
      final prevCnt = _m2Info?.connectedDevCnt ?? 0;
      setState(() {
        _m2Info = info;
        _errorMsg = null;
        _lastUpdatedAt = DateTime.now();
      });
      if (!silent) {
        _showSnack('M2 AP synced (${info.mode} · ${info.ssid})');
      } else if (info.connectedDevCnt > prevCnt && prevCnt >= 0) {
        await widget.onRefreshStatus();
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
                    '7. M2 AP Link Status & Proximity Auto-Bind',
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
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.accentCyan.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: AppColors.accentCyan.withValues(alpha: 0.45)),
              ),
              child: const Text(
                'How to add 103 without disconnecting existing M2 AP devices:\n'
                '1. Place the 103 M2 DEV board close to your local M2 AP (so its signal is strongest).\n'
                '2. Press and hold the physical WPS button on 103 for ~2 seconds until its LED flashes.\n'
                '3. 103 automatically scans nearby M2_* APs, binds to the strongest M2 AP (tracking any SSID change), saves credentials, and stays permanently connected in STA Mode. Existing M2 AP devices NEVER disconnect.',
                style: TextStyle(
                    color: AppColors.text, fontSize: 12.5, height: 1.45),
              ),
            ),
            const SizedBox(height: 14),

            // Local M2 AP Host / Port & Refresh controls
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 175,
                  child: TextField(
                    controller: _apHostCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Local M2 AP IP',
                      hintText: '192.168.2.100',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _refreshM2Info(),
                  ),
                ),
                SizedBox(
                  width: 90,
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
                    'M2 AP Current SSID',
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
          ],
        ),
      ),
    );
  }
}
