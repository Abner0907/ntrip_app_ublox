import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../models/f9p_models.dart';
import '../services/f9p_api_client.dart';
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
  final WifiScannerService _scanner = WifiScannerService();

  bool _isBusy = false;
  bool _isScanning = false;
  bool _hasScanned = false;
  bool _autoScan = false;
  Timer? _autoScanTimer;
  String? _bindingBssid;
  String? _errorMsg;
  DateTime? _lastScanAt;
  List<WifiNetworkInfo> _networks = const [];

  @override
  void dispose() {
    _autoScanTimer?.cancel();
    super.dispose();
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

  void _toggleAutoScan(bool enable) {
    _autoScanTimer?.cancel();
    _autoScanTimer = null;
    setState(() => _autoScan = enable);
    if (enable) {
      _scanDevices(silent: true);
      _autoScanTimer = Timer.periodic(const Duration(seconds: 6), (_) {
        if (!_isScanning && !_isBusy) {
          _scanDevices(silent: true);
        }
      });
    }
  }

  Future<void> _scanDevices({bool silent = false}) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _errorMsg = null;
    });
    try {
      final results = await _scanner.scan();
      if (!mounted) return;
      setState(() {
        _networks = results;
        _hasScanned = true;
        _lastScanAt = DateTime.now();
      });
      if (!silent) {
        _showSnack(
          results.isEmpty
              ? 'Scan finished: no WPS-ready M2_* (WPA2) devices found'
              : 'Found ${results.length} M2_* (WPA2) device(s)',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString();
        _hasScanned = true;
      });
      if (!silent) {
        _showSnack('Wi-Fi scan failed: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _wpsBindDevice(WifiNetworkInfo ap) async {
    setState(() {
      _isBusy = true;
      _bindingBssid = ap.bssid;
      _errorMsg = null;
    });
    try {
      await _scanner.wpsBind(ap);
      if (!mounted) return;
      _showSnack('WPS binding initiated for ${ap.displaySsid} (${ap.bssid})');
      await Future.delayed(const Duration(seconds: 1));
      await _scanDevices(silent: true);
      await widget.onRefreshStatus();
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = e.toString());
      _showSnack('WPS bind failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _bindingBssid = null;
        });
      }
    }
  }

  Future<void> _disconnectDevice(WifiNetworkInfo ap) async {
    setState(() {
      _isBusy = true;
      _errorMsg = null;
    });
    try {
      await _scanner.disconnect(ap.ssid);
      if (!mounted) return;
      _showSnack('Disconnected from ${ap.displaySsid}');
      await _scanDevices(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = e.toString());
      _showSnack('Disconnect failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _clearBoardBinding() async {
    setState(() {
      _isBusy = true;
      _errorMsg = null;
    });
    try {
      final res = await widget.api.wifiAction('unbind');
      if (!mounted) return;
      if (res.ok) {
        _showSnack('Cleared board Wi-Fi binding (board remains in STA Mode)');
        await widget.onRefreshStatus();
      } else {
        final err = res.error ?? 'Unknown error';
        setState(() => _errorMsg = err);
        _showSnack(err, isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = e.toString());
      _showSnack('Request failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Color _signalColor(int pct) {
    if (pct >= 65) return AppColors.success;
    if (pct >= 35) return AppColors.warning;
    return AppColors.danger;
  }

  IconData _signalIcon(int pct) {
    if (pct >= 70) return Icons.wifi;
    if (pct >= 35) return Icons.wifi_2_bar;
    return Icons.wifi_1_bar;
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

  String _formatScanTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.boardWifi;
    final bindActive = w?.bindModeActive ?? false;
    final isBound = w?.bound ?? false;
    final isConnecting = w?.wpsConnecting ?? false;

    String modeBadge = 'WPS Scanner Ready';
    Color modeColor = AppColors.accentCyan;
    if (w != null) {
      if (isConnecting) {
        modeBadge = 'WPS Binding...';
        modeColor = AppColors.warning;
      } else if (bindActive) {
        modeBadge = 'WPS Bind Mode (AP)';
        modeColor = AppColors.accentCyan;
      } else if (isBound) {
        modeBadge = 'STA Mode (Bound)';
        modeColor = AppColors.success;
      } else {
        modeBadge = 'STA Mode (Unbound)';
        modeColor = AppColors.warning;
      }
    }

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: bindActive ? AppColors.accentCyan : AppColors.border,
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
                    '7. WPS Wi-Fi Scanner & Binding (M2_* WPA2)',
                    style: TextStyle(
                      color: Color(0xFF60A5FA),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _badge(modeBadge, modeColor),
              ],
            ),
            const Divider(color: AppColors.border, height: 20),
            const Text(
              'Press the physical WPS button on the target board to enter WPS AP pairing mode. Then scan below to discover WPS-ready M2_* (WPA2) devices and click "WPS Bind" to pair and switch back to STA mode.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),

            // Read-only Board Wi-Fi Status Box (when connected to board API)
            if (w != null) ...[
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
                    _kvRow('Board Wi-Fi Mode', w.mode, valueColor: modeColor),
                    _kvRow(
                      'Active SSID / BSSID',
                      '${w.currentSsid.isEmpty ? "-" : w.currentSsid}${w.currentBssid.isNotEmpty ? " (${w.currentBssid})" : ""}',
                    ),
                    if (w.currentRssiDbm != 0)
                      _kvRow('STA Link Signal', '${w.currentRssiDbm} dBm',
                          valueColor: AppColors.success),
                    _kvRow('Status Message', w.stateMsg,
                        valueColor: AppColors.accentCyan),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Scan & Control buttons (NO "Enter WPS Bind Mode" button — triggered by hardware button)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: (_isScanning || _isBusy)
                      ? null
                      : () => _scanDevices(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accentCyan,
                    foregroundColor: AppColors.bg,
                  ),
                  icon: _isScanning
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.bg,
                          ),
                        )
                      : const Icon(Icons.radar, size: 17),
                  label: Text(
                    _isScanning ? 'Scanning WPS...' : 'Scan WPS Devices',
                  ),
                ),
                FilterChip(
                  selected: _autoScan,
                  onSelected: _toggleAutoScan,
                  avatar: Icon(
                    _autoScan ? Icons.sync : Icons.sync_disabled,
                    size: 16,
                    color: _autoScan ? AppColors.accentCyan : AppColors.muted,
                  ),
                  label: const Text('Auto-Scan (6s)'),
                  selectedColor: AppColors.accentCyan.withValues(alpha: 0.18),
                  checkmarkColor: AppColors.accentCyan,
                  side: BorderSide(
                    color: _autoScan ? AppColors.accentCyan : AppColors.border,
                  ),
                ),
                if (isBound)
                  OutlinedButton.icon(
                    onPressed: (_isBusy || isConnecting)
                        ? null
                        : _clearBoardBinding,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger),
                    ),
                    icon: const Icon(Icons.link_off, size: 16),
                    label: const Text('Clear Binding'),
                  ),
                if (_lastScanAt != null)
                  Text(
                    'Last scan: ${_formatScanTime(_lastScanAt!)} · ${_networks.length} found',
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
                  'Wi-Fi error: $_errorMsg',
                  style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Scan results table
            if (!_hasScanned)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    'Press the physical WPS button on the target device, then click "Scan WPS Devices".',
                    style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                  ),
                ),
              )
            else if (_networks.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    'No WPS-ready M2_* (WPA2) devices found. Trigger the physical WPS button on the device and scan again.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                  ),
                ),
              )
            else
              SingleChildScrollView(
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
                    DataColumn(label: Text('Action')),
                    DataColumn(label: Text('Signal')),
                    DataColumn(label: Text('SSID')),
                    DataColumn(label: Text('BSSID (MAC)')),
                    DataColumn(label: Text('Band / Ch')),
                    DataColumn(label: Text('WPS / Security')),
                  ],
                  rows: _networks.map((ap) {
                    final sigColor = _signalColor(ap.signalPercent);
                    final isThisBinding = _bindingBssid == ap.bssid;
                    return DataRow(
                      cells: [
                        DataCell(
                          ap.inUse
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _badge('Connected', AppColors.success),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: 'Disconnect',
                                      onPressed: _isBusy
                                          ? null
                                          : () => _disconnectDevice(ap),
                                      icon: const Icon(Icons.link_off,
                                          size: 16, color: AppColors.danger),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                )
                              : ElevatedButton.icon(
                                  onPressed: _isBusy
                                      ? null
                                      : () => _wpsBindDevice(ap),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.success,
                                    foregroundColor: AppColors.bg,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: isThisBinding
                                      ? const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.bg,
                                          ),
                                        )
                                      : const Icon(Icons.wifi_protected_setup,
                                          size: 14),
                                  label: Text(
                                    isThisBinding ? 'Binding...' : 'WPS Bind',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                        ),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_signalIcon(ap.signalPercent),
                                  color: sigColor, size: 17),
                              const SizedBox(width: 6),
                              Text(
                                '${ap.rssiDbm} dBm (${ap.signalPercent}%)',
                                style: TextStyle(
                                  color: sigColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        DataCell(
                          Text(
                            ap.displaySsid,
                            style: const TextStyle(
                              fontFamily: 'sans-serif',
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        DataCell(SelectableText(ap.bssid)),
                        DataCell(Text('${ap.bandLabel} · CH ${ap.channel}')),
                        DataCell(
                          ap.wpsPbcActive
                              ? _badge('WPS-PBC Active', AppColors.success)
                              : Text(ap.security),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
