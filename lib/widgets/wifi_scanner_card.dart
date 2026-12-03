import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/wifi_scanner_service.dart';
import '../theme/app_theme.dart';

class WifiScannerCard extends StatefulWidget {
  const WifiScannerCard({super.key});

  @override
  State<WifiScannerCard> createState() => _WifiScannerCardState();
}

class _WifiScannerCardState extends State<WifiScannerCard> {
  final WifiScannerService _scanner = WifiScannerService();
  final TextEditingController _filterCtrl = TextEditingController();

  List<WifiNetworkInfo> _networks = [];
  bool _isScanning = false;
  bool _isConnecting = false;
  String? _connectingBssid;
  bool _autoScan = false;
  String _bandFilter = 'ALL'; // ALL, 2.4 GHz, 5 GHz
  String? _errorMsg;
  DateTime? _lastScanAt;
  Timer? _autoTimer;

  String? _boundSsid;
  String? _boundBssid;

  @override
  void initState() {
    super.initState();
    _loadBoundWifi();
  }

  Future<void> _loadBoundWifi() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _boundSsid = prefs.getString('bound_wifi_ssid');
      _boundBssid = prefs.getString('bound_wifi_bssid');
    });
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _filterCtrl.dispose();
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

  void _toggleAutoScan(bool enabled) {
    _autoTimer?.cancel();
    setState(() => _autoScan = enabled);
    if (enabled) {
      _runScan();
      _autoTimer = Timer.periodic(const Duration(seconds: 6), (_) {
        if (!_isScanning && !_isConnecting) {
          _runScan();
        }
      });
    }
  }

  Future<void> _runScan() async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _errorMsg = null;
    });
    try {
      final list = await _scanner.scan();
      if (!mounted) return;
      setState(() {
        _networks = list;
        _lastScanAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _promptAndBindWifi(WifiNetworkInfo ap) async {
    if (ap.ssid.isEmpty) {
      _showSnack('Hidden networks without an SSID cannot be bound directly',
          isError: true);
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final savedPass = prefs.getString('wifi_pass_${ap.ssid}') ?? '';
    final passCtrl = TextEditingController(text: savedPass);
    bool obscure = true;
    bool bindBssid = true;
    final needsPassword = ap.security.toUpperCase() != 'OPEN';

    if (!mounted) {
      passCtrl.dispose();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.card,
              title: Row(
                children: [
                  const Icon(Icons.wifi_lock, color: AppColors.accentCyan, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bind & Connect: ${ap.displaySsid}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BSSID: ${ap.bssid}\nBand: ${ap.bandLabel} · CH ${ap.channel}   |   Security: ${ap.security}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (needsPassword) ...[
                      TextField(
                        controller: passCtrl,
                        obscureText: obscure,
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: 'Wi-Fi Password',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure ? Icons.visibility_off : Icons.visibility,
                              size: 18,
                            ),
                            onPressed: () =>
                                setDialogState(() => obscure = !obscure),
                          ),
                        ),
                        onSubmitted: (_) => Navigator.of(ctx).pop(true),
                      ),
                      const SizedBox(height: 10),
                    ],
                    CheckboxListTile(
                      value: bindBssid,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Bind to exact BSSID (MAC address)',
                        style: TextStyle(fontSize: 13),
                      ),
                      subtitle: const Text(
                        'Ensures connection to this exact access point if multiple APs share the same SSID',
                        style: TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => bindBssid = v ?? true),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.link, size: 16),
                  label: const Text('Bind & Connect'),
                ),
              ],
            );
          },
        );
      },
    );

    final password = passCtrl.text;
    passCtrl.dispose();

    if (confirmed != true || !mounted) return;

    setState(() {
      _isConnecting = true;
      _connectingBssid = ap.bssid;
      _errorMsg = null;
    });

    try {
      await _scanner.connect(
        ap,
        password: needsPassword ? password : '',
        bindBssid: bindBssid,
      );
      if (needsPassword && password.isNotEmpty) {
        await prefs.setString('wifi_pass_${ap.ssid}', password);
      }
      await prefs.setString('bound_wifi_ssid', ap.ssid);
      await prefs.setString('bound_wifi_bssid', ap.bssid);
      if (!mounted) return;
      setState(() {
        _boundSsid = ap.ssid;
        _boundBssid = ap.bssid;
      });
      _showSnack('Connected & bound to ${ap.ssid} (${ap.bssid})');
      await _runScan();
    } catch (e) {
      if (!mounted) return;
      final err = e.toString().replaceFirst('Exception: ', '');
      setState(() => _errorMsg = err);
      _showSnack('Connect failed: $err', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isConnecting = false;
          _connectingBssid = null;
        });
      }
    }
  }

  Future<void> _disconnectWifi(String ssid) async {
    setState(() {
      _isConnecting = true;
      _errorMsg = null;
    });
    try {
      await _scanner.disconnect(ssid);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('bound_wifi_ssid');
      await prefs.remove('bound_wifi_bssid');
      if (!mounted) return;
      setState(() {
        _boundSsid = null;
        _boundBssid = null;
      });
      _showSnack('Disconnected from $ssid');
      await _runScan();
    } catch (e) {
      if (!mounted) return;
      final err = e.toString().replaceFirst('Exception: ', '');
      setState(() => _errorMsg = err);
      _showSnack('Disconnect failed: $err', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isConnecting = false);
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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

  String _formatTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final query = _filterCtrl.text.trim().toLowerCase();
    final filtered = _networks.where((n) {
      if (_bandFilter != 'ALL' && n.bandLabel != _bandFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        return n.ssid.toLowerCase().contains(query) ||
            n.bssid.toLowerCase().contains(query) ||
            n.security.toLowerCase().contains(query);
      }
      return true;
    }).toList();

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
                const Icon(Icons.wifi_find, color: AppColors.accentCyan, size: 19),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '7. Nearby M2_* Wi-Fi Devices (WPA2 Only)',
                    style: TextStyle(
                      color: Color(0xFF60A5FA),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _badge('${filtered.length} M2 APs', AppColors.accentCyan),
              ],
            ),
            const Divider(color: AppColors.border, height: 20),

            if (_boundSsid != null && _boundSsid!.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.success),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.link, color: AppColors.success, size: 17),
                    Text(
                      'Bound Wi-Fi: $_boundSsid (${_boundBssid ?? "-"})',
                      style: const TextStyle(
                        color: AppColors.success,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isConnecting
                          ? null
                          : () => _disconnectWifi(_boundSsid!),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: AppColors.danger),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.link_off, size: 14),
                      label: const Text('Unbind / Disconnect',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ],

            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: (_isScanning || _isConnecting) ? null : _runScan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: _isScanning
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.radar, size: 17),
                  label: Text(_isScanning ? 'Scanning...' : 'Scan Wi-Fi'),
                ),
                FilterChip(
                  label: const Text('Auto-Scan (6s)', style: TextStyle(fontSize: 12)),
                  selected: _autoScan,
                  onSelected: _toggleAutoScan,
                ),
                ChoiceChip(
                  label: const Text('All Bands', style: TextStyle(fontSize: 11.5)),
                  selected: _bandFilter == 'ALL',
                  onSelected: (_) => setState(() => _bandFilter = 'ALL'),
                ),
                ChoiceChip(
                  label: const Text('2.4 GHz', style: TextStyle(fontSize: 11.5)),
                  selected: _bandFilter == '2.4 GHz',
                  onSelected: (_) => setState(() => _bandFilter = '2.4 GHz'),
                ),
                ChoiceChip(
                  label: const Text('5 GHz', style: TextStyle(fontSize: 11.5)),
                  selected: _bandFilter == '5 GHz',
                  onSelected: (_) => setState(() => _bandFilter = '5 GHz'),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    controller: _filterCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Filter SSID / BSSID',
                      prefixIcon: Icon(Icons.search, size: 16),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (_lastScanAt != null)
                  Text(
                    'Last scan: ${_formatTime(_lastScanAt!)}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12),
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
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    _lastScanAt == null
                        ? 'Click "Scan Wi-Fi" to discover nearby M2_* (WPA2) devices'
                        : 'No nearby M2_* (WPA2) Wi-Fi devices found',
                    style: const TextStyle(color: AppColors.muted),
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
                    DataColumn(label: Text('Freq')),
                    DataColumn(label: Text('Security')),
                  ],
                  rows: filtered.map((ap) {
                    final sigColor = _signalColor(ap.signalPercent);
                    final isThisConnecting =
                        _isConnecting && _connectingBssid == ap.bssid;
                    final isBoundThis =
                        _boundBssid != null && _boundBssid == ap.bssid;
                    return DataRow(
                      cells: [
                        DataCell(
                          ap.inUse
                              ? OutlinedButton.icon(
                                  onPressed: _isConnecting
                                      ? null
                                      : () => _disconnectWifi(ap.ssid),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.danger,
                                    side: const BorderSide(color: AppColors.danger),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(Icons.link_off, size: 14),
                                  label: const Text('Disconnect',
                                      style: TextStyle(fontSize: 12)),
                                )
                              : ElevatedButton.icon(
                                  onPressed: (_isConnecting || ap.ssid.isEmpty)
                                      ? null
                                      : () => _promptAndBindWifi(ap),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isBoundThis
                                        ? AppColors.success
                                        : AppColors.primary,
                                    foregroundColor: isBoundThis
                                        ? AppColors.bg
                                        : Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: isThisConnecting
                                      ? const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.link, size: 14),
                                  label: Text(
                                    isThisConnecting ? 'Binding...' : 'Bind',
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
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                ap.displaySsid,
                                style: const TextStyle(
                                  fontFamily: 'sans-serif',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (ap.inUse) ...[
                                const SizedBox(width: 6),
                                _badge('Connected', AppColors.success),
                              ] else if (isBoundThis) ...[
                                const SizedBox(width: 6),
                                _badge('Bound', AppColors.accentCyan),
                              ],
                            ],
                          ),
                        ),
                        DataCell(SelectableText(ap.bssid)),
                        DataCell(Text('${ap.bandLabel} · CH ${ap.channel}')),
                        DataCell(Text(
                            ap.frequencyMhz > 0 ? '${ap.frequencyMhz} MHz' : '-')),
                        DataCell(
                          _badge(
                            ap.security,
                            ap.security == 'Open'
                                ? AppColors.warning
                                : AppColors.primary,
                          ),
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
