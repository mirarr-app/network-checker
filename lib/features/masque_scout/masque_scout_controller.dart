import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/services/masque_scout_scanner.dart';
import '../../core/services/masque_sni_scanner.dart';
import 'data/masque_ip_ranges.dart';
import 'data/masque_sni_presets.dart';

/// Top-level sections inside Masque Scout.
enum MasqueScoutMode {
  h3,
  h2,
  sni,
}

class MasqueScoutController extends ChangeNotifier {
  // Active section
  MasqueScoutMode _mode = MasqueScoutMode.h3;
  MasqueScoutMode get mode => _mode;

  // ── Endpoint Scanner State (H3 / H2) ────────────────────────────────────────
  MasqueScoutConfig _config = const MasqueScoutConfig();
  MasqueScoutConfig get config => _config;

  String _inputText = '';
  String get inputText => _inputText;

  List<String> _parsedEndpoints = [];
  List<String> get parsedEndpoints => _parsedEndpoints;
  int get parsedCount => _parsedEndpoints.length;

  bool _isScanning = false;
  bool get isScanning => _isScanning;

  bool _isPreparingScan = false;
  bool get isPreparingScan => _isPreparingScan;

  int _scannedCount = 0;
  int get scannedCount => _scannedCount;

  int _successCount = 0;
  int get successCount => _successCount;

  int get failureCount => _scannedCount - _successCount;

  double get progress =>
      _parsedEndpoints.isNotEmpty ? _scannedCount / _parsedEndpoints.length : 0;

  List<MasqueScoutResult> _workingEndpoints = [];
  List<MasqueScoutResult> get workingEndpoints => _workingEndpoints;

  StreamSubscription? _scanSubscription;

  // ── SNI Scanner State (Aether --masque-sni) ─────────────────────────────────
  MasqueSniConfig _sniConfig = const MasqueSniConfig();
  MasqueSniConfig get sniConfig => _sniConfig;

  String _sniInputText = '';
  String get sniInputText => _sniInputText;

  List<String> _parsedSnis = [];
  List<String> get parsedSnis => _parsedSnis;
  int get parsedSniCount => _parsedSnis.length;

  bool _isSniScanning = false;
  bool get isSniScanning => _isSniScanning;

  bool _isPreparingSniScan = false;
  bool get isPreparingSniScan => _isPreparingSniScan;

  int _sniScannedCount = 0;
  int get sniScannedCount => _sniScannedCount;

  int _sniSuccessCount = 0;
  int get sniSuccessCount => _sniSuccessCount;

  int _sniThrottledCount = 0;
  int get sniThrottledCount => _sniThrottledCount;

  int get sniFailureCount => _sniScannedCount - _sniSuccessCount;

  double get sniProgress =>
      _parsedSnis.isNotEmpty ? _sniScannedCount / _parsedSnis.length : 0;

  List<MasqueSniResult> _workingSnis = [];
  List<MasqueSniResult> get workingSnis => _workingSnis;

  String? _sniStatusMessage;
  String? get sniStatusMessage => _sniStatusMessage;

  H2GatewayProbeResult? _resolvedGateway;
  H2GatewayProbeResult? get resolvedGateway => _resolvedGateway;

  bool _sniCancelRequested = false;

  StreamSubscription? _sniScanSubscription;

  bool get isAnyScanning => _isScanning || _isSniScanning;

  MasqueScoutController() {
    loadPreset(MasqueIpRanges.seedsPresetText);
    loadSniPreset(MasqueSniPresets.aetherPoolPresetText);
  }

  /// Switch active section (H3, H2, or SNI Scan)
  void setMode(MasqueScoutMode newMode) {
    if (_mode == newMode) return;
    _mode = newMode;
    if (newMode == MasqueScoutMode.h3) {
      _config = _config.copyWith(protocol: MasqueProtocol.h3);
      _reparse();
    } else if (newMode == MasqueScoutMode.h2) {
      _config = _config.copyWith(protocol: MasqueProtocol.h2);
      _reparse();
    }
    notifyListeners();
  }

  // ── Endpoint Scanner Methods ────────────────────────────────────────────────

  void _reparse() {
    _parsedEndpoints = MasqueScoutScanner.parseEndpointInput(
      _inputText,
      defaultPort: _config.defaultPort,
      multiPort: _config.multiPort,
      multiPorts: _config.ports,
    );
  }

  /// Update input text and parse endpoints
  void updateInput(String text) {
    _inputText = text;
    _reparse();
    notifyListeners();
  }

  /// Load a preset text
  void loadPreset(String presetText) {
    _inputText = presetText;
    _reparse();
    notifyListeners();
  }

  /// Shuffle input lines
  void shuffleInput() {
    final lines = _inputText
        .split('\n')
        .where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#'))
        .toList();
    if (lines.length <= 1) return;
    lines.shuffle();
    _inputText = lines.join('\n');
    _reparse();
    notifyListeners();
  }

  /// Switch protocol (H3 vs H2)
  void setProtocol(MasqueProtocol protocol) {
    _mode = protocol == MasqueProtocol.h3
        ? MasqueScoutMode.h3
        : MasqueScoutMode.h2;
    _config = _config.copyWith(protocol: protocol);
    _reparse();
    notifyListeners();
  }

  /// Toggle multi-port scanning (443, 500, 1701, 4500, 4443, 8443, 8095)
  void setMultiPort(bool enabled) {
    _config = _config.copyWith(multiPort: enabled);
    _reparse();
    notifyListeners();
  }

  /// Update configuration
  void updateConfig({
    MasqueProtocol? protocol,
    int? customPort,
    bool? multiPort,
    List<int>? ports,
    Duration? timeout,
    int? maxWorkers,
    String? sni,
  }) {
    _config = _config.copyWith(
      protocol: protocol,
      customPort: customPort,
      multiPort: multiPort,
      ports: ports,
      timeout: timeout,
      maxWorkers: maxWorkers,
      sni: sni,
    );
    _reparse();
    notifyListeners();
  }

  /// Start scanning all parsed endpoints
  Future<void> startScan() async {
    if (_isScanning || _isPreparingScan || _parsedEndpoints.isEmpty) return;

    _isPreparingScan = true;
    _isScanning = true;
    _scannedCount = 0;
    _successCount = 0;
    _workingEndpoints = [];
    notifyListeners();

    final scanner = MasqueScoutScanner(config: _config);

    _scanSubscription = scanner.scanEndpoints(_parsedEndpoints).listen(
      (progress) {
        _isPreparingScan = false;
        _scannedCount = progress.completed;
        final hadNewSuccess = progress.successful > _successCount;
        _successCount = progress.successful;
        if (hadNewSuccess || _workingEndpoints.isEmpty) {
          _workingEndpoints = progress.workingEndpoints.toList()
            ..sort((a, b) => (a.latencyMs ?? double.infinity)
                .compareTo(b.latencyMs ?? double.infinity));
        }
        notifyListeners();
      },
      onDone: () {
        _isScanning = false;
        _isPreparingScan = false;
        _scanSubscription = null;
        notifyListeners();
      },
      onError: (error) {
        debugPrint('Masque Scout scan error: $error');
        _isScanning = false;
        _isPreparingScan = false;
        _scanSubscription = null;
        notifyListeners();
      },
    );
  }

  /// Stop current endpoint scan
  void stopScan() {
    _scanSubscription?.cancel();
    _scanSubscription = null;
    _isScanning = false;
    _isPreparingScan = false;
    notifyListeners();
  }

  /// Reset endpoint scan results
  void resetResults() {
    _scannedCount = 0;
    _successCount = 0;
    _workingEndpoints = [];
    notifyListeners();
  }

  /// Clear endpoint input and results
  void clearAll() {
    _inputText = '';
    _parsedEndpoints = [];
    _scannedCount = 0;
    _successCount = 0;
    _workingEndpoints = [];
    notifyListeners();
  }

  /// Copy working endpoints list (one per line)
  String getWorkingEndpointsText() {
    return _workingEndpoints.map((r) => r.endpoint).join('\n');
  }

  /// Copy working endpoints with latency details
  String getWorkingEndpointsDetailedText() {
    final buffer = StringBuffer();
    buffer.writeln('# Masque Scout Results');
    buffer.writeln('# Protocol: ${_config.protocol.displayName}');
    buffer.writeln(
        '# Multi-Port: ${_config.multiPort ? "Enabled (${_config.ports.join(', ')})" : "Disabled"}');
    buffer.writeln('# SNI: ${_config.sni}');
    buffer.writeln('# Total scanned: $_scannedCount');
    buffer.writeln('# Working endpoints: ${_workingEndpoints.length}');
    buffer.writeln('# Timestamp: ${DateTime.now().toIso8601String()}');
    buffer.writeln('');

    for (final result in _workingEndpoints) {
      final latency = result.latencyMs?.toStringAsFixed(1) ?? 'N/A';
      final details = result.details ?? '';
      buffer.writeln('${result.endpoint} | Latency: ${latency}ms | $details');
    }

    return buffer.toString();
  }

  // ── SNI Scanner Methods ─────────────────────────────────────────────────────

  void _reparseSnis() {
    _parsedSnis = MasqueSniScanner.parseDomainInput(_sniInputText);
  }

  /// Update SNI input text and parse domains
  void updateSniInput(String text) {
    _sniInputText = text;
    _reparseSnis();
    notifyListeners();
  }

  /// Load an SNI preset text
  void loadSniPreset(String presetText) {
    _sniInputText = presetText;
    _reparseSnis();
    notifyListeners();
  }

  /// Shuffle SNI input lines
  void shuffleSniInput() {
    final lines = _sniInputText
        .split('\n')
        .where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#'))
        .toList();
    if (lines.length <= 1) return;
    lines.shuffle();
    _sniInputText = lines.join('\n');
    _reparseSnis();
    notifyListeners();
  }

  /// Update SNI scanner configuration
  void updateSniConfig({
    String? gatewayHost,
    int? gatewayPort,
    Duration? timeout,
    int? maxWorkers,
    int? uploadSizeKb,
    double? minUploadKbps,
    bool? requireCloudflareTrace,
    bool? autoSelectGateway,
  }) {
    _sniConfig = _sniConfig.copyWith(
      gatewayHost: gatewayHost,
      gatewayPort: gatewayPort,
      timeout: timeout,
      maxWorkers: maxWorkers,
      uploadSizeKb: uploadSizeKb,
      minUploadKbps: minUploadKbps,
      requireCloudflareTrace: requireCloudflareTrace,
      autoSelectGateway: autoSelectGateway,
    );
    notifyListeners();
  }

  /// Parses an `ip` or `ip:port` or `[ipv6]:port` string and sets it as the SNI gateway.
  /// Returns `true` if parsed and applied.
  bool setSniGatewayFromText(String raw, {bool disableAutoSelect = true}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;

    String host = trimmed;
    int port = _sniConfig.gatewayPort;

    if (InternetAddress.tryParse(trimmed) != null) {
      host = trimmed;
      port = 443;
    } else if (trimmed.startsWith('[')) {
      final close = trimmed.indexOf(']');
      if (close == -1) return false;
      host = trimmed.substring(1, close);
      final colon = trimmed.indexOf(':', close);
      if (colon != -1) {
        final p = int.tryParse(trimmed.substring(colon + 1));
        if (p == null || p <= 0 || p > 65535) return false;
        port = p;
      } else {
        port = 443;
      }
    } else {
      final colon = trimmed.lastIndexOf(':');
      if (colon != -1) {
        final p = int.tryParse(trimmed.substring(colon + 1));
        if (p == null || p <= 0 || p > 65535) return false;
        host = trimmed.substring(0, colon);
        port = p;
      } else {
        port = 443;
      }
    }

    if (host.isEmpty) return false;
    _sniConfig = _sniConfig.copyWith(
      gatewayHost: host,
      gatewayPort: port,
      autoSelectGateway: disableAutoSelect ? false : _sniConfig.autoSelectGateway,
    );
    _resolvedGateway = null;
    notifyListeners();
    return true;
  }

  /// Builds the deduplicated list of MASQUE H2 gateway candidates to race.
  List<(String, int)> _buildGatewayCandidates() {
    final seen = <String>{};
    final candidates = <(String, int)>[];

    void addCandidate(String host, int port) {
      final key = '$host:$port';
      if (seen.add(key)) {
        candidates.add((host, port));
      }
    }

    // 1. Prefer any working endpoints already discovered in the H2/H3 tab
    for (final ep in _workingEndpoints.take(6)) {
      addCandidate(ep.ip, ep.port);
    }

    // 2. Currently configured gateway
    addCandidate(_sniConfig.gatewayHost, _sniConfig.gatewayPort);

    // 3. Aether MASQUE IPv4 seeds on port 443
    for (final seed in MasqueIpRanges.masqueSeedsV4) {
      addCandidate(seed, 443);
    }

    return candidates;
  }

  /// Builds up to 3 probe SNIs for the fast H2 gateway pre-check.
  List<String> _buildProbeSnis() {
    final snis = <String>[];
    for (final s in _parsedSnis.take(3)) {
      if (!snis.contains(s)) snis.add(s);
    }
    for (final fallback in const ['www.cloudflare.com', 'cdnjs.cloudflare.com']) {
      if (snis.length >= 3) break;
      if (!snis.contains(fallback)) snis.add(fallback);
    }
    return snis;
  }

  /// Start scanning all parsed SNI domains.
  /// Always performs a fast parallel H2 gateway pre-check first so we never
  /// scan SNIs against an unreachable gateway IP.
  Future<void> startSniScan() async {
    if (_isSniScanning || _isPreparingSniScan || _parsedSnis.isEmpty) return;

    _sniCancelRequested = false;
    _isPreparingSniScan = true;
    _isSniScanning = true;
    _sniScannedCount = 0;
    _sniSuccessCount = 0;
    _sniThrottledCount = 0;
    _workingSnis = [];
    _resolvedGateway = null;
    _sniStatusMessage = 'Testing MASQUE H2 gateways...';
    notifyListeners();

    final probeSnis = _buildProbeSnis();
    final probeTimeout = Duration(
      seconds: _sniConfig.timeout.inSeconds.clamp(2, 4),
    );

    H2GatewayProbeResult? bestGateway;

    // If the user explicitly chose a manual gateway, verify it first
    if (!_sniConfig.autoSelectGateway) {
      bestGateway = await MasqueSniScanner.findFastestH2Gateway(
        candidates: [(_sniConfig.gatewayHost, _sniConfig.gatewayPort)],
        probeSnis: probeSnis,
        timeout: probeTimeout,
        isCancelled: () => _sniCancelRequested,
      );
    }

    // Auto mode (or manual gateway failed): race MASQUE seeds + working endpoints
    if (bestGateway == null && !_sniCancelRequested) {
      if (!_sniConfig.autoSelectGateway) {
        _sniStatusMessage =
            'Selected gateway unreachable — finding fastest H2 seed...';
        notifyListeners();
      }
      bestGateway = await MasqueSniScanner.findFastestH2Gateway(
        candidates: _buildGatewayCandidates(),
        probeSnis: probeSnis,
        timeout: probeTimeout,
        isCancelled: () => _sniCancelRequested,
      );
    }

    if (_sniCancelRequested) {
      _isSniScanning = false;
      _isPreparingSniScan = false;
      _sniStatusMessage = null;
      notifyListeners();
      return;
    }

    if (bestGateway == null) {
      _isSniScanning = false;
      _isPreparingSniScan = false;
      _sniStatusMessage =
          'No reachable MASQUE H2 gateway found. Try scanning H2 IP ranges first or set a working gateway IP.';
      notifyListeners();
      return;
    }

    _resolvedGateway = bestGateway;
    _sniConfig = _sniConfig.copyWith(
      gatewayHost: bestGateway.host,
      gatewayPort: bestGateway.port,
    );
    _sniStatusMessage = null;
    notifyListeners();

    final scanner = MasqueSniScanner(config: _sniConfig);

    _sniScanSubscription = scanner.scanSnis(_parsedSnis).listen(
      (progress) {
        _isPreparingSniScan = false;
        _sniScannedCount = progress.completed;
        _sniThrottledCount = progress.throttled;
        final hadNewSuccess = progress.successful > _sniSuccessCount;
        _sniSuccessCount = progress.successful;
        if (hadNewSuccess || _workingSnis.isEmpty) {
          _workingSnis = progress.workingSnis.toList()
            ..sort((a, b) {
              final speedCmp = (b.uploadSpeedKbps ?? 0)
                  .compareTo(a.uploadSpeedKbps ?? 0);
              if (speedCmp != 0) return speedCmp;
              return (a.latencyMs ?? double.infinity)
                  .compareTo(b.latencyMs ?? double.infinity);
            });
        }
        notifyListeners();
      },
      onDone: () {
        _isSniScanning = false;
        _isPreparingSniScan = false;
        _sniScanSubscription = null;
        notifyListeners();
      },
      onError: (error) {
        debugPrint('Masque SNI scan error: $error');
        _isSniScanning = false;
        _isPreparingSniScan = false;
        _sniScanSubscription = null;
        notifyListeners();
      },
    );
  }

  /// Stop current SNI scan
  void stopSniScan() {
    _sniCancelRequested = true;
    _sniScanSubscription?.cancel();
    _sniScanSubscription = null;
    _isSniScanning = false;
    _isPreparingSniScan = false;
    _sniStatusMessage = null;
    notifyListeners();
  }

  /// Reset SNI scan results
  void resetSniResults() {
    _sniScannedCount = 0;
    _sniSuccessCount = 0;
    _sniThrottledCount = 0;
    _workingSnis = [];
    _sniStatusMessage = null;
    notifyListeners();
  }

  /// Clear SNI input and results
  void clearSniAll() {
    _sniInputText = '';
    _parsedSnis = [];
    _sniScannedCount = 0;
    _sniSuccessCount = 0;
    _sniThrottledCount = 0;
    _workingSnis = [];
    _sniStatusMessage = null;
    notifyListeners();
  }

  /// Copy working SNIs (one per line)
  String getWorkingSnisText() {
    return _workingSnis.map((r) => r.sni).join('\n');
  }

  /// Copy working SNIs formatted as Aether's `--masque-sni` CLI flag
  String getAetherMasqueSniFlag({int? maxCount}) {
    final list = maxCount != null
        ? _workingSnis.take(maxCount).map((r) => r.sni)
        : _workingSnis.map((r) => r.sni);
    return '--masque-sni ${list.join(',')}';
  }

  /// Copy working SNIs with upload speed & latency details
  String getWorkingSnisDetailedText() {
    final buffer = StringBuffer();
    buffer.writeln('# Masque Scout — Aether SNI Scan Results');
    buffer.writeln('# Gateway: ${_sniConfig.gatewayEndpoint}');
    buffer.writeln(
        '# Upload Size: ${_sniConfig.formattedUploadSize} | Min Upload: ${_sniConfig.minUploadKbps.toStringAsFixed(0)} KB/s');
    buffer.writeln('# Total scanned: $_sniScannedCount');
    buffer.writeln(
        '# Working SNIs: ${_workingSnis.length} (Throttled: $_sniThrottledCount)');
    buffer.writeln('# Timestamp: ${DateTime.now().toIso8601String()}');
    buffer.writeln('');

    for (final result in _workingSnis) {
      final latency = result.latencyMs?.toStringAsFixed(0) ?? 'N/A';
      final speed = result.formattedUploadSpeed;
      final details = result.details ?? '';
      buffer.writeln('${result.sni} | Upload: $speed | Latency: ${latency}ms | $details');
    }

    return buffer.toString();
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _sniScanSubscription?.cancel();
    super.dispose();
  }
}
