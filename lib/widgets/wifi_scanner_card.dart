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
  static const _prefHostKey = 'm2_ap_host';
  static const _prefPortKey = 'm2_ap_port';

  final M2ApClient _m2Client = M2ApClient();
  final TextEditingController _hostCtrl =
      TextEditingController(text: '192.168.2.100');
  final TextEditingController _portCtrl = TextEditingController(text: '8000');

  bool _isLoading = false;
  bool _isStartingWps = false;
  bool _autoPoll = true;
  Timer? _pollTimer;
  M2WifiInfo? _m2Info;
  String? _errorMsg;
  String? _wpsNote;
  DateTime? _lastUpdatedAt;

  @override
  void initState() {
    super.initState();
    _loadPrefsAndStart();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrefsAndStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedHost = prefs.getString(_prefHostKey);
      final savedPort = prefs.getInt(_prefPortKey);
      if (savedHost != null && savedHost.isNotEmpty) {
        _hostCtrl.text = savedHost;
      }
      if (savedPort != null && savedPort > 0) {
        _portCtrl.text = savedPort.toString();
      }
    } catch (_) {}
    _syncClientTarget();
    await _refreshM2Info(silent: true);
    _restartPollTimer();
  }

  void _syncClientTarget() {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 8000;
    _m2Client.host = host.isEmpty ? '192.168.2.100' : host;
    _m2Client.port = port;
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefHostKey, _m2Client.host);
      await prefs.setInt(_prefPortKey, _m2Client.port);
    } catch (_) {}
  }

  void _restartPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_autoPoll) {
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_isLoading && !_isStartingWps) {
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
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      if (!silent) _errorMsg = null;
    });
    try {
      final info = await _m2Client.fetchWifiInfo();
      if (!mounted) return;
      final wasBinding = _m2Info?.isWpsBinding ?? false;
      setState(() {
        _m2Info = info;
        _errorMsg = null;
        _lastUpdatedAt = DateTime.now();
        if (wasBinding && !info.isWpsBinding && info.connectedDevCnt > 0) {
          _wpsNote =
              'Pairing completed! ${info.connectedDevCnt} DEV device(s) connected to ${info.ssid}.';
        }
      });
      if (!silent) {
        _showSnack('Connected to M2 AP (${info.mode} · ${info.ssid})');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg =
            'Cannot reach M2 AP at http://${_m2Client.host}:${_m2Client.port}/wifi_info ($e)';
      });
      if (!silent) {
        _showSnack('M2 AP unreachable: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _startM2ApWpsPairing() async {
    _syncClientTarget();
    await _savePrefs();
    setState(() {
      _isStartingWps = true;
      _errorMsg = null;
      _wpsNote = null;
    });
    try {
      final res = await _m2Client.startWpsPairing();
      if (!mounted) return;
      if (res.success) {
        final note =
            'M2 AP WPS-PBC active (120s window)${res.message.isNotEmpty ? " on ${res.message}" : ""}. Press and hold the physical WPS button on the 103 DEV board to pair.';
        setState(() => _wpsNote = note);
        _showSnack('M2 AP entered WPS-PBC pairing mode');
        await _refreshM2Info(silent: true);
        await widget.onRefreshStatus();
      } else {
        final err =
            res.message.isEmpty ? 'M2 AP rejected WPS request' : res.message;
        setState(() => _errorMsg = err);
        _showSnack(err, isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = 'M2 AP WPS request failed: $e');
      _showSnack('M2 AP WPS request failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isStartingWps = false);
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
    final isWps = info?.isWpsBinding ?? false;

    String statusBadge = 'M2 AP Offline';
    Color statusColor = AppColors.muted;
    if (info != null) {
      if (isWps) {
        statusBadge = 'M2 AP · WPS Pairing Active';
        statusColor = AppColors.accentCyan;
      } else if (info.connected || info.connectedDevCnt > 0) {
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
        side: BorderSide(
          color: isWps ? AppColors.accentCyan : AppColors.border,
          width: 1,
        ),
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
                    '7. M2 AP WPS Pairing (Direct M2 AP -> DEV Link)',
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
              'Pairs the 103 M2 DEV board directly with your local M2 AP module (does NOT use phone/PC Wi-Fi):\n'
              '1. Press and hold the physical WPS button on the 103 M2 DEV board until its LED flashes.\n'
              '2. Click "Start M2 AP WPS Pairing" below to trigger WPS-PBC on the local M2 AP.\n'
              '3. Once paired, 103 saves credentials to wpa.conf and stays permanently connected in STA Mode.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.45),
            ),
            const SizedBox(height: 14),

            // M2 AP Host / Port inputs
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 185,
                  child: TextField(
                    controller: _hostCtrl,
                    decoration: const InputDecoration(
                      labelText: 'M2 AP IP Address',
                      hintText: '192.168.2.100',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _refreshM2Info(),
                  ),
                ),
                SizedBox(
                  width: 95,
                  child: TextField(
                    controller: _portCtrl,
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
                  onPressed: _isLoading ? null : () => _refreshM2Info(),
                  icon: _isLoading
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
              ],
            ),
            const SizedBox(height: 14),

            // Primary M2 AP WPS Pairing button
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: (_isStartingWps || isWps)
                      ? null
                      : _startM2ApWpsPairing,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: AppColors.bg,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 11),
                  ),
                  icon: (_isStartingWps || isWps)
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.bg,
                          ),
                        )
                      : const Icon(Icons.wifi_protected_setup, size: 18),
                  label: Text(
                    _isStartingWps
                        ? 'Starting M2 AP WPS...'
                        : (isWps
                            ? 'M2 AP WPS Pairing Active (Waiting for 103)...'
                            : 'Start M2 AP WPS Pairing'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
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

            if (_wpsNote != null) ...[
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
                  _wpsNote!,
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
                    'M2 AP SSID',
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
