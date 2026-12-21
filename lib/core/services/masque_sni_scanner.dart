import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http2/http2.dart';

/// Configuration for the Aether MASQUE SNI Scanner.
class MasqueSniConfig {
  /// Cloudflare MASQUE gateway IP (or edge IP) to test SNIs against.
  final String gatewayHost;

  /// Target port on the gateway (default 443).
  final int gatewayPort;

  /// Per-phase timeout (connect, TLS handshake, trace, and per-chunk upload ack).
  final Duration timeout;

  /// Maximum concurrent SNI workers.
  /// Kept low by default (3) so concurrent uploads don't compete for uplink bandwidth.
  final int maxWorkers;

  /// Upload payload size presets in KiB (1 MB, 5 MB, 15 MB).
  static const List<int> uploadSizePresetsKb = [1024, 5120, 15360];

  /// Formats a size in KiB cleanly (e.g. `512 KB`, `1 MB`, `5 MB`, `15 MB`).
  static String formatSizeKb(int kb) {
    if (kb >= 1024) {
      final mb = kb / 1024;
      return mb == mb.roundToDouble()
          ? '${mb.round()} MB'
          : '${mb.toStringAsFixed(1)} MB';
    }
    return '$kb KB';
  }

  /// Total upload payload size per SNI in KiB (e.g. 1024, 5120, 15360).
  final int uploadSizeKb;

  /// Minimum upload speed in KB/s required to mark an SNI as working.
  /// Failing/throttled SNIs often connect over TLS but stall or upload very slowly.
  final double minUploadKbps;

  /// When true, verifies `/cdn-cgi/trace` responds with Cloudflare edge markers.
  final bool requireCloudflareTrace;

  /// When true, automatically runs a fast parallel H2 pre-check across MASQUE
  /// seeds (and any working H2/H3 endpoints) before scanning SNIs to pick the
  /// fastest reachable gateway.
  final bool autoSelectGateway;

  const MasqueSniConfig({
    this.gatewayHost = '162.159.196.1',
    this.gatewayPort = 443,
    this.timeout = const Duration(seconds: 6),
    this.maxWorkers = 3,
    this.uploadSizeKb = 5120,
    this.minUploadKbps = 50.0,
    this.requireCloudflareTrace = true,
    this.autoSelectGateway = true,
  });

  String get formattedUploadSize => formatSizeKb(uploadSizeKb);

  String get gatewayEndpoint {
    final isV6 = gatewayHost.contains(':');
    return isV6 ? '[$gatewayHost]:$gatewayPort' : '$gatewayHost:$gatewayPort';
  }

  MasqueSniConfig copyWith({
    String? gatewayHost,
    int? gatewayPort,
    Duration? timeout,
    int? maxWorkers,
    int? uploadSizeKb,
    double? minUploadKbps,
    bool? requireCloudflareTrace,
    bool? autoSelectGateway,
  }) {
    return MasqueSniConfig(
      gatewayHost: gatewayHost ?? this.gatewayHost,
      gatewayPort: gatewayPort ?? this.gatewayPort,
      timeout: timeout ?? this.timeout,
      maxWorkers: maxWorkers ?? this.maxWorkers,
      uploadSizeKb: uploadSizeKb ?? this.uploadSizeKb,
      minUploadKbps: minUploadKbps ?? this.minUploadKbps,
      requireCloudflareTrace:
          requireCloudflareTrace ?? this.requireCloudflareTrace,
      autoSelectGateway: autoSelectGateway ?? this.autoSelectGateway,
    );
  }
}

/// Result of a fast H2 gateway pre-check.
class H2GatewayProbeResult {
  final String host;
  final int port;
  final double latencyMs;
  final String probeSni;

  const H2GatewayProbeResult({
    required this.host,
    required this.port,
    required this.latencyMs,
    required this.probeSni,
  });

  String get endpoint {
    final isV6 = host.contains(':');
    return isV6 ? '[$host]:$port' : '$host:$port';
  }
}

/// Result of scanning a single candidate SNI for Aether `--masque-sni`.
class MasqueSniResult {
  final String sni;
  final String gateway;
  final bool success;
  final bool connected;
  final bool isCloudflare;
  final String? colo;
  final String? negotiatedProtocol;
  final double? latencyMs;
  final double? uploadSpeedKbps;
  final int uploadedBytes;
  final String? details;
  final String? errorMessage;
  final DateTime timestamp;

  MasqueSniResult({
    required this.sni,
    required this.gateway,
    required this.success,
    this.connected = false,
    this.isCloudflare = false,
    this.colo,
    this.negotiatedProtocol,
    this.latencyMs,
    this.uploadSpeedKbps,
    this.uploadedBytes = 0,
    this.details,
    this.errorMessage,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// True when the TLS handshake succeeded but upload speed was below threshold or stalled.
  bool get isThrottled => connected && !success && (isCloudflare || errorMessage != null);

  String get formattedUploadSpeed {
    final kbps = uploadSpeedKbps;
    if (kbps == null) return 'N/A';
    if (kbps >= 1024) {
      return '${(kbps / 1024).toStringAsFixed(2)} MB/s';
    }
    return '${kbps.toStringAsFixed(0)} KB/s';
  }

  Map<String, dynamic> toMap() => {
        'sni': sni,
        'gateway': gateway,
        'success': success,
        'connected': connected,
        'isCloudflare': isCloudflare,
        'colo': colo,
        'negotiatedProtocol': negotiatedProtocol,
        'latencyMs': latencyMs,
        'uploadSpeedKbps': uploadSpeedKbps,
        'uploadedBytes': uploadedBytes,
        'details': details,
        'errorMessage': errorMessage,
        'timestamp': timestamp.toIso8601String(),
      };
}

/// Stream progress event emitted by [MasqueSniScanner].
class MasqueSniProgress {
  final MasqueSniResult? result;
  final int completed;
  final int total;
  final int successful;
  final int throttled;
  final List<MasqueSniResult> workingSnis;

  MasqueSniProgress({
    this.result,
    required this.completed,
    required this.total,
    required this.successful,
    required this.throttled,
    required this.workingSnis,
  });

  double get progress => total > 0 ? completed / total : 0;
  int get remaining => total - completed;
  bool get isComplete => completed >= total;
  int get failed => completed - successful;
}

/// Pure-Dart scanner for validating Cloudflare SNIs and measuring real uplink
/// throughput for Aether's `--masque-sni` parameter.
class MasqueSniScanner {
  final MasqueSniConfig config;

  /// Pre-generated 64 KiB pseudo-random upload chunk (avoids all-zero compression artifacts).
  static final Uint8List _uploadChunk64k = _generatePayloadChunk(64 * 1024);

  static Uint8List _generatePayloadChunk(int length) {
    final rng = Random(0xA374E2);
    final data = Uint8List(length);
    for (var i = 0; i < length; i++) {
      data[i] = rng.nextInt(256);
    }
    return data;
  }

  MasqueSniScanner({MasqueSniConfig? config})
      : config = config ?? const MasqueSniConfig();

  /// Parses user-entered domains (newline or comma separated).
  /// Supports comments (`#`), strips `http(s)://`, paths, ports, and trailing dots,
  /// rejects IP literals (matching Aether's `--masque-sni` validation), and deduplicates.
  static List<String> parseDomainInput(String input) {
    final domains = <String>[];
    final seen = <String>{};

    for (final rawLine in input.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      for (final rawPart in line.split(',')) {
        final cleaned = normalizeDomain(rawPart);
        if (cleaned != null && seen.add(cleaned)) {
          domains.add(cleaned);
        }
      }
    }

    return domains;
  }

  /// Normalizes and validates a single domain name. Returns `null` if invalid.
  static String? normalizeDomain(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.isEmpty || s.startsWith('#')) return null;

    // Strip scheme if pasted as a URL
    if (s.startsWith('https://')) {
      s = s.substring(8);
    } else if (s.startsWith('http://')) {
      s = s.substring(7);
    }

    // Strip path/query/fragment
    final slashIdx = s.indexOf('/');
    if (slashIdx != -1) s = s.substring(0, slashIdx);
    final queryIdx = s.indexOf('?');
    if (queryIdx != -1) s = s.substring(0, queryIdx);
    final hashIdx = s.indexOf('#');
    if (hashIdx != -1) s = s.substring(0, hashIdx);

    // Strip trailing port (e.g. example.com:443)
    if (!s.startsWith('[')) {
      final colonIdx = s.lastIndexOf(':');
      if (colonIdx != -1) {
        final portPart = s.substring(colonIdx + 1);
        if (int.tryParse(portPart) != null) {
          s = s.substring(0, colonIdx);
        }
      }
    }

    // Strip trailing dot (FQDN form)
    while (s.endsWith('.')) {
      s = s.substring(0, s.length - 1);
    }

    if (s.isEmpty || s.length > 253 || !s.contains('.')) return null;

    // Reject IP literals (Aether rejects IP addresses for --masque-sni)
    if (InternetAddress.tryParse(s) != null) return null;

    // Validate DNS labels
    final labels = s.split('.');
    if (labels.length < 2) return null;
    final labelRegex = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
    for (final label in labels) {
      if (label.isEmpty || !labelRegex.hasMatch(label)) {
        return null;
      }
    }

    // Reject numeric-only TLD
    if (RegExp(r'^\d+$').hasMatch(labels.last)) return null;

    return s;
  }

  /// Races all [candidates] `(host, port)` concurrently with a lightweight
  /// TCP + TLS (ALPN `h2`) + HTTP/2 SETTINGS probe, returning immediately as
  /// soon as the fastest working gateway responds.
  ///
  /// Tries [probeSnis] round by round (stopping at the first round that finds a
  /// working gateway) so even if the first SNI is blocked on the user's ISP,
  /// subsequent SNIs can still locate a reachable MASQUE H2 gateway.
  static Future<H2GatewayProbeResult?> findFastestH2Gateway({
    required List<(String, int)> candidates,
    required List<String> probeSnis,
    Duration timeout = const Duration(seconds: 3),
    bool Function()? isCancelled,
  }) async {
    if (candidates.isEmpty) return null;
    final snis = probeSnis.isNotEmpty ? probeSnis : const ['www.cloudflare.com'];

    for (final sni in snis) {
      if (isCancelled?.call() == true) return null;

      final winner = Completer<H2GatewayProbeResult?>();
      var pending = candidates.length;

      for (final (host, port) in candidates) {
        _probeH2Gateway(
          host: host,
          port: port,
          sni: sni,
          timeout: timeout,
        ).then((result) {
          pending--;
          if (result != null && !winner.isCompleted) {
            winner.complete(result);
          } else if (pending == 0 && !winner.isCompleted) {
            winner.complete(null);
          }
        }).catchError((_) {
          pending--;
          if (pending == 0 && !winner.isCompleted) {
            winner.complete(null);
          }
        });
      }

      final found = await winner.future.timeout(
        timeout + const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
      if (found != null) return found;
    }

    return null;
  }

  static Future<H2GatewayProbeResult?> _probeH2Gateway({
    required String host,
    required int port,
    required String sni,
    required Duration timeout,
  }) async {
    final sw = Stopwatch()..start();
    final deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final rem = deadline.difference(DateTime.now());
      return rem.isNegative ? const Duration(milliseconds: 50) : rem;
    }

    Socket? rawSocket;
    SecureSocket? secureSocket;
    ClientTransportConnection? transport;

    try {
      rawSocket = await Socket.connect(host, port, timeout: remaining());
      rawSocket.setOption(SocketOption.tcpNoDelay, true);

      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: sni,
        supportedProtocols: ['h2', 'http/1.1'],
        onBadCertificate: (_) => true,
      ).timeout(remaining());

      if (secureSocket.selectedProtocol == 'h2') {
        transport = ClientTransportConnection.viaSocket(secureSocket);
        await transport.onInitialPeerSettingsReceived.timeout(remaining());
      }

      sw.stop();
      return H2GatewayProbeResult(
        host: host,
        port: port,
        latencyMs: sw.elapsedMilliseconds.toDouble(),
        probeSni: sni,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await transport?.terminate();
      } catch (_) {}
      try {
        secureSocket?.destroy();
      } catch (_) {}
      try {
        rawSocket?.destroy();
      } catch (_) {}
    }
  }

  /// Tests a single SNI against [config.gatewayHost]:[config.gatewayPort]:
  /// 1. TCP + TLS handshake with `host: sni` and ALPN `['h2', 'http/1.1']`
  /// 2. Optional Cloudflare edge verification via `GET /cdn-cgi/trace`
  /// 3. Real uplink throughput test using chunked POST uploads + wire-level confirmation
  ///    (HTTP/2 PING ack after each chunk, or HTTP/1.1 response header after each chunk)
  Future<MasqueSniResult> testSni(String sni) async {
    final gateway = config.gatewayEndpoint;
    final handshakeSw = Stopwatch()..start();

    Socket? rawSocket;
    SecureSocket? secureSocket;
    ClientTransportConnection? transport;

    try {
      rawSocket = await Socket.connect(
        config.gatewayHost,
        config.gatewayPort,
        timeout: config.timeout,
      );
      rawSocket.setOption(SocketOption.tcpNoDelay, true);

      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: sni,
        supportedProtocols: ['h2', 'http/1.1'],
        onBadCertificate: (_) => true,
      ).timeout(config.timeout);

      handshakeSw.stop();
      final handshakeMs = handshakeSw.elapsedMilliseconds.toDouble();
      final negotiated = secureSocket.selectedProtocol ?? 'http/1.1';

      if (negotiated == 'h2') {
        return await _testOverHttp2(
          sni: sni,
          gateway: gateway,
          secureSocket: secureSocket,
          handshakeMs: handshakeMs,
          onTransportCreated: (t) => transport = t,
        );
      } else {
        return await _testOverHttp1(
          sni: sni,
          gateway: gateway,
          secureSocket: secureSocket,
          handshakeMs: handshakeMs,
          negotiatedProtocol: negotiated,
        );
      }
    } catch (e) {
      handshakeSw.stop();
      return MasqueSniResult(
        sni: sni,
        gateway: gateway,
        success: false,
        connected: false,
        latencyMs: handshakeSw.elapsedMilliseconds.toDouble(),
        errorMessage: _formatError(e),
      );
    } finally {
      try {
        await transport?.terminate();
      } catch (_) {}
      try {
        secureSocket?.destroy();
      } catch (_) {}
      try {
        rawSocket?.destroy();
      } catch (_) {}
    }
  }

  Future<MasqueSniResult> _testOverHttp2({
    required String sni,
    required String gateway,
    required SecureSocket secureSocket,
    required double handshakeMs,
    required void Function(ClientTransportConnection) onTransportCreated,
  }) async {
    final transport = ClientTransportConnection.viaSocket(secureSocket);
    onTransportCreated(transport);

    await transport.onInitialPeerSettingsReceived.timeout(config.timeout);

    // Phase A: Cloudflare edge check via GET /cdn-cgi/trace
    bool isCf = false;
    String? colo;
    try {
      final traceStream = transport.makeRequest([
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', '/cdn-cgi/trace'),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', sni),
        Header.ascii('user-agent', 'MasqueScout'),
      ], endStream: true);

      final bodyBuilder = BytesBuilder(copy: false);
      await for (final msg
          in traceStream.incomingMessages.timeout(config.timeout)) {
        if (msg is DataStreamMessage) {
          if (bodyBuilder.length < 4096) {
            bodyBuilder.add(msg.bytes);
          }
        }
      }
      final traceText = utf8.decode(bodyBuilder.toBytes(), allowMalformed: true);
      final parsed = _parseCloudflareTrace(traceText);
      isCf = parsed.$1;
      colo = parsed.$2;
    } catch (_) {
      isCf = false;
    }

    if (config.requireCloudflareTrace && !isCf) {
      return MasqueSniResult(
        sni: sni,
        gateway: gateway,
        success: false,
        connected: true,
        isCloudflare: false,
        negotiatedProtocol: 'h2',
        latencyMs: handshakeMs,
        errorMessage: 'Not behind Cloudflare CDN (/cdn-cgi/trace missing)',
      );
    }

    // Phase B: Real Upload Speed Test
    // Send 64 KiB POST streams followed by HTTP/2 PING on the same TCP+TLS
    // connection. Because TCP is strictly FIFO, PING ACK cannot arrive until
    // all DATA bytes preceding it have physically reached Cloudflare.
    final targetBytes = max(64 * 1024, config.uploadSizeKb * 1024);
    final chunkSize = _uploadChunk64k.length;
    final totalChunks = (targetBytes / chunkSize).ceil();
    final uploadBudget = Duration(
      seconds: max(config.timeout.inSeconds * 2, 10),
    );

    final uploadSw = Stopwatch()..start();
    var confirmedBytes = 0;
    String? uploadError;

    for (var i = 0; i < totalChunks; i++) {
      if (!transport.isOpen) {
        uploadError = 'HTTP/2 connection closed during upload';
        break;
      }
      final remainingBudget = uploadBudget - uploadSw.elapsed;
      if (remainingBudget <= Duration.zero) {
        break;
      }

      final bytesLeft = targetBytes - confirmedBytes;
      final thisChunkLen = min(chunkSize, bytesLeft);
      final chunk = thisChunkLen == chunkSize
          ? _uploadChunk64k
          : Uint8List.sublistView(_uploadChunk64k, 0, thisChunkLen);

      final stepTimeout = remainingBudget < config.timeout
          ? remainingBudget
          : config.timeout;

      try {
        final stream = transport.makeRequest([
          Header.ascii(':method', 'POST'),
          Header.ascii(':path', '/'),
          Header.ascii(':scheme', 'https'),
          Header.ascii(':authority', sni),
          Header.ascii('content-type', 'application/octet-stream'),
          Header.ascii('content-length', '$thisChunkLen'),
          Header.ascii('user-agent', 'MasqueScout'),
        ], endStream: false);

        // Drain server response silently (403/404/405/500 are expected for POST /)
        stream.incomingMessages.listen((_) {}, onError: (_) {});

        stream.sendData(chunk, endStream: true);
        await transport.ping().timeout(stepTimeout);
        confirmedBytes += thisChunkLen;
      } catch (e) {
        uploadError = _formatError(e);
        break;
      }
    }

    uploadSw.stop();
    return _buildUploadVerdict(
      sni: sni,
      gateway: gateway,
      isCf: isCf,
      colo: colo,
      negotiatedProtocol: 'h2',
      handshakeMs: handshakeMs,
      confirmedBytes: confirmedBytes,
      uploadElapsed: uploadSw.elapsed,
      uploadError: uploadError,
    );
  }

  Future<MasqueSniResult> _testOverHttp1({
    required String sni,
    required String gateway,
    required SecureSocket secureSocket,
    required double handshakeMs,
    required String negotiatedProtocol,
  }) async {
    final reader = _SocketLineReader(secureSocket);

    // Phase A: GET /cdn-cgi/trace over HTTP/1.1
    bool isCf = false;
    String? colo;
    try {
      final traceReq = 'GET /cdn-cgi/trace HTTP/1.1\r\n'
          'Host: $sni\r\n'
          'User-Agent: MasqueScout\r\n'
          'Connection: keep-alive\r\n\r\n';
      secureSocket.add(ascii.encode(traceReq));
      await secureSocket.flush().timeout(config.timeout);

      final resp = await reader.readHttp1Response(config.timeout);
      final traceText = utf8.decode(resp.body, allowMalformed: true);
      final parsed = _parseCloudflareTrace(traceText);
      isCf = parsed.$1;
      colo = parsed.$2;

      if (resp.connectionClose) {
        // Server asked to close after trace; fail only if trace failed, else open fresh upload conn
        if (config.requireCloudflareTrace && !isCf) {
          return MasqueSniResult(
            sni: sni,
            gateway: gateway,
            success: false,
            connected: true,
            isCloudflare: false,
            negotiatedProtocol: negotiatedProtocol,
            latencyMs: handshakeMs,
            errorMessage: 'Not behind Cloudflare CDN (/cdn-cgi/trace missing)',
          );
        }
      }
    } catch (_) {
      isCf = false;
    }

    if (config.requireCloudflareTrace && !isCf) {
      return MasqueSniResult(
        sni: sni,
        gateway: gateway,
        success: false,
        connected: true,
        isCloudflare: false,
        negotiatedProtocol: negotiatedProtocol,
        latencyMs: handshakeMs,
        errorMessage: 'Not behind Cloudflare CDN (/cdn-cgi/trace missing)',
      );
    }

    // Phase B: Chunked HTTP/1.1 POST upload test
    final targetBytes = max(64 * 1024, config.uploadSizeKb * 1024);
    final chunkSize = _uploadChunk64k.length;
    final totalChunks = (targetBytes / chunkSize).ceil();
    final uploadBudget = Duration(
      seconds: max(config.timeout.inSeconds * 2, 10),
    );

    final uploadSw = Stopwatch()..start();
    var confirmedBytes = 0;
    String? uploadError;

    for (var i = 0; i < totalChunks; i++) {
      final remainingBudget = uploadBudget - uploadSw.elapsed;
      if (remainingBudget <= Duration.zero) break;

      final bytesLeft = targetBytes - confirmedBytes;
      final thisChunkLen = min(chunkSize, bytesLeft);
      final chunk = thisChunkLen == chunkSize
          ? _uploadChunk64k
          : Uint8List.sublistView(_uploadChunk64k, 0, thisChunkLen);

      final stepTimeout = remainingBudget < config.timeout
          ? remainingBudget
          : config.timeout;

      try {
        final reqHeader = 'POST / HTTP/1.1\r\n'
            'Host: $sni\r\n'
            'User-Agent: MasqueScout\r\n'
            'Content-Type: application/octet-stream\r\n'
            'Content-Length: $thisChunkLen\r\n'
            'Connection: keep-alive\r\n\r\n';
        secureSocket.add(ascii.encode(reqHeader));
        secureSocket.add(chunk);
        await secureSocket.flush().timeout(stepTimeout);

        final resp = await reader.readHttp1Response(stepTimeout);
        confirmedBytes += thisChunkLen;
        if (resp.connectionClose) {
          break;
        }
      } catch (e) {
        uploadError = _formatError(e);
        break;
      }
    }

    uploadSw.stop();
    reader.dispose();

    return _buildUploadVerdict(
      sni: sni,
      gateway: gateway,
      isCf: isCf,
      colo: colo,
      negotiatedProtocol: negotiatedProtocol,
      handshakeMs: handshakeMs,
      confirmedBytes: confirmedBytes,
      uploadElapsed: uploadSw.elapsed,
      uploadError: uploadError,
    );
  }

  MasqueSniResult _buildUploadVerdict({
    required String sni,
    required String gateway,
    required bool isCf,
    required String? colo,
    required String negotiatedProtocol,
    required double handshakeMs,
    required int confirmedBytes,
    required Duration uploadElapsed,
    required String? uploadError,
  }) {
    final elapsedSec = uploadElapsed.inMicroseconds / 1000000.0;
    final uploadKbps = (confirmedBytes > 0 && elapsedSec > 0)
        ? (confirmedBytes / 1024.0) / elapsedSec
        : 0.0;

    if (confirmedBytes == 0) {
      return MasqueSniResult(
        sni: sni,
        gateway: gateway,
        success: false,
        connected: true,
        isCloudflare: isCf,
        colo: colo,
        negotiatedProtocol: negotiatedProtocol,
        latencyMs: handshakeMs,
        uploadSpeedKbps: 0,
        uploadedBytes: 0,
        errorMessage: uploadError ?? 'Upload stalled (0 KB confirmed)',
      );
    }

    final passedSpeed = uploadKbps >= config.minUploadKbps;
    final coloPart = colo != null ? ' • CF: $colo' : (isCf ? ' • CF' : '');
    final protoLabel = negotiatedProtocol.toUpperCase();
    final uploadedKb = (confirmedBytes / 1024).round();

    if (!passedSpeed) {
      return MasqueSniResult(
        sni: sni,
        gateway: gateway,
        success: false,
        connected: true,
        isCloudflare: isCf,
        colo: colo,
        negotiatedProtocol: negotiatedProtocol,
        latencyMs: handshakeMs,
        uploadSpeedKbps: uploadKbps,
        uploadedBytes: confirmedBytes,
        details: '$protoLabel$coloPart • Uploaded ${uploadedKb}KB',
        errorMessage:
            'Upload throttled (${uploadKbps.toStringAsFixed(1)} KB/s < ${config.minUploadKbps.toStringAsFixed(0)} KB/s)',
      );
    }

    return MasqueSniResult(
      sni: sni,
      gateway: gateway,
      success: true,
      connected: true,
      isCloudflare: isCf,
      colo: colo,
      negotiatedProtocol: negotiatedProtocol,
      latencyMs: handshakeMs,
      uploadSpeedKbps: uploadKbps,
      uploadedBytes: confirmedBytes,
      details:
          '${handshakeMs.toStringAsFixed(0)}ms • $protoLabel$coloPart • ${uploadedKb}KB up',
    );
  }

  static (bool, String?) _parseCloudflareTrace(String text) {
    if (text.isEmpty) return (false, null);
    bool hasFl = false;
    String? colo;
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.startsWith('fl=')) {
        hasFl = true;
      } else if (trimmed.startsWith('colo=')) {
        final val = trimmed.substring(5).trim();
        if (val.isNotEmpty) colo = val;
      }
    }
    return (hasFl && colo != null, colo);
  }

  /// Scans multiple SNI domains concurrently (with controlled concurrency)
  /// emitting progress updates on a stream.
  Stream<MasqueSniProgress> scanSnis(List<String> snis) {
    late StreamController<MasqueSniProgress> controller;
    var isCancelled = false;
    controller = StreamController<MasqueSniProgress>(
      onCancel: () {
        isCancelled = true;
      },
    );
    _runScan(snis, controller, () => isCancelled);
    return controller.stream;
  }

  Future<void> _runScan(
    List<String> snis,
    StreamController<MasqueSniProgress> controller,
    bool Function() isCancelled,
  ) async {
    if (snis.isEmpty) {
      await controller.close();
      return;
    }

    var completed = 0;
    var successful = 0;
    var throttled = 0;
    final total = snis.length;
    final working = <MasqueSniResult>[];

    final workerCount = min(max(1, config.maxWorkers), snis.length);
    var nextIndex = 0;

    Future<void> worker() async {
      while (nextIndex < snis.length && !isCancelled() && !controller.isClosed) {
        final i = nextIndex++;
        final sni = snis[i];

        MasqueSniResult result;
        try {
          final hardDeadline = Duration(
            seconds: max(config.timeout.inSeconds * 3 + 4, 18),
          );
          result = await testSni(sni).timeout(hardDeadline);
        } on TimeoutException {
          result = MasqueSniResult(
            sni: sni,
            gateway: config.gatewayEndpoint,
            success: false,
            errorMessage: 'SNI scan timed out',
          );
        } catch (e) {
          result = MasqueSniResult(
            sni: sni,
            gateway: config.gatewayEndpoint,
            success: false,
            errorMessage: _formatError(e),
          );
        }

        if (isCancelled() || controller.isClosed) break;

        completed++;
        if (result.success) {
          successful++;
          working.add(result);
        } else if (result.connected && result.isCloudflare) {
          throttled++;
        }

        controller.add(MasqueSniProgress(
          result: result,
          completed: completed,
          total: total,
          successful: successful,
          throttled: throttled,
          workingSnis: List.unmodifiable(working),
        ));
      }
    }

    try {
      final workers = List.generate(workerCount, (_) => worker());
      await Future.wait(workers);
    } catch (e) {
      if (!controller.isClosed && !isCancelled()) {
        controller.addError(e);
      }
    } finally {
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  static String _formatError(dynamic e) {
    if (e is TimeoutException) {
      return 'Connection timed out';
    } else if (e is SocketException) {
      return e.osError?.message ?? e.message;
    } else if (e is HandshakeException) {
      return 'TLS handshake failed: ${e.message}';
    }
    return e.toString();
  }
}

class _Http1Response {
  final int statusCode;
  final Uint8List body;
  final bool connectionClose;

  _Http1Response({
    required this.statusCode,
    required this.body,
    required this.connectionClose,
  });
}

/// Minimal buffered reader for sequential HTTP/1.1 requests over a single TLS socket.
class _SocketLineReader {
  final List<int> _buffer = [];
  StreamSubscription<Uint8List>? _sub;
  Completer<void>? _dataAvailable;
  bool _done = false;
  Object? _error;

  _SocketLineReader(Stream<Uint8List> stream) {
    _sub = stream.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _wake();
      },
      onError: (Object err) {
        _error = err;
        _done = true;
        _wake();
      },
      onDone: () {
        _done = true;
        _wake();
      },
      cancelOnError: true,
    );
  }

  void _wake() {
    final c = _dataAvailable;
    if (c != null && !c.isCompleted) {
      _dataAvailable = null;
      c.complete();
    }
  }

  Future<void> _waitForMore(DateTime deadline) async {
    if (_error != null) throw _error!;
    if (_done) {
      throw const SocketException('Socket closed unexpectedly');
    }
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw TimeoutException('HTTP/1.1 read timed out');
    }
    _dataAvailable ??= Completer<void>();
    await _dataAvailable!.future.timeout(remaining);
  }

  Future<_Http1Response> readHttp1Response(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);

    // 1. Read until \r\n\r\n
    int headerEnd = -1;
    while (headerEnd == -1) {
      headerEnd = _findHeaderEnd();
      if (headerEnd != -1) break;
      await _waitForMore(deadline);
    }

    final headerBytes = _buffer.sublist(0, headerEnd);
    _buffer.removeRange(0, headerEnd + 4);

    final headerText = latin1.decode(headerBytes);
    final lines = headerText.split('\r\n');
    var statusCode = 0;
    if (lines.isNotEmpty) {
      final parts = lines.first.split(' ');
      if (parts.length >= 2) {
        statusCode = int.tryParse(parts[1]) ?? 0;
      }
    }

    int? contentLength;
    bool isChunked = false;
    bool connectionClose = false;

    for (var i = 1; i < lines.length; i++) {
      final colon = lines[i].indexOf(':');
      if (colon == -1) continue;
      final name = lines[i].substring(0, colon).trim().toLowerCase();
      final value = lines[i].substring(colon + 1).trim().toLowerCase();
      if (name == 'content-length') {
        contentLength = int.tryParse(value);
      } else if (name == 'transfer-encoding' && value.contains('chunked')) {
        isChunked = true;
      } else if (name == 'connection' && value.contains('close')) {
        connectionClose = true;
      }
    }

    final bodyBuilder = BytesBuilder(copy: false);
    if (contentLength != null && contentLength > 0) {
      var remaining = contentLength;
      while (remaining > 0) {
        if (_buffer.isEmpty) {
          await _waitForMore(deadline);
        }
        final take = min(remaining, _buffer.length);
        if (bodyBuilder.length < 4096) {
          final keep = min(take, 4096 - bodyBuilder.length);
          bodyBuilder.add(_buffer.sublist(0, keep));
        }
        _buffer.removeRange(0, take);
        remaining -= take;
      }
    } else if (isChunked) {
      while (true) {
        final sizeLine = await _readLine(deadline);
        final semi = sizeLine.indexOf(';');
        final hexStr = (semi == -1 ? sizeLine : sizeLine.substring(0, semi)).trim();
        final chunkLen = int.tryParse(hexStr, radix: 16) ?? 0;
        if (chunkLen == 0) {
          // Consume trailing \r\n
          await _readLine(deadline);
          break;
        }
        var remaining = chunkLen;
        while (remaining > 0) {
          if (_buffer.isEmpty) {
            await _waitForMore(deadline);
          }
          final take = min(remaining, _buffer.length);
          if (bodyBuilder.length < 4096) {
            final keep = min(take, 4096 - bodyBuilder.length);
            bodyBuilder.add(_buffer.sublist(0, keep));
          }
          _buffer.removeRange(0, take);
          remaining -= take;
        }
        // Consume \r\n after chunk
        await _readLine(deadline);
      }
    }

    return _Http1Response(
      statusCode: statusCode,
      body: bodyBuilder.toBytes(),
      connectionClose: connectionClose,
    );
  }

  int _findHeaderEnd() {
    for (var i = 0; i <= _buffer.length - 4; i++) {
      if (_buffer[i] == 13 &&
          _buffer[i + 1] == 10 &&
          _buffer[i + 2] == 13 &&
          _buffer[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  Future<String> _readLine(DateTime deadline) async {
    while (true) {
      for (var i = 0; i <= _buffer.length - 2; i++) {
        if (_buffer[i] == 13 && _buffer[i + 1] == 10) {
          final line = latin1.decode(_buffer.sublist(0, i));
          _buffer.removeRange(0, i + 2);
          return line;
        }
      }
      await _waitForMore(deadline);
    }
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}
