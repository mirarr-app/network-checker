import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/services/masque_scout_scanner.dart';
import '../../core/services/masque_sni_scanner.dart';
import '../../core/widgets/responsive_widgets.dart';
import 'data/masque_ip_ranges.dart';
import 'data/masque_sni_presets.dart';
import 'masque_scout_controller.dart';

class MasqueScoutScreen extends StatefulWidget {
  const MasqueScoutScreen({super.key});

  @override
  State<MasqueScoutScreen> createState() => _MasqueScoutScreenState();
}

enum _LatencyFilter { all, excellent, good, fair }

enum _SpeedFilter { all, fast, good, slow }

class _MasqueScoutScreenState extends State<MasqueScoutScreen> {
  late TextEditingController _inputController;
  late TextEditingController _sniInputController;
  _LatencyFilter _currentFilter = _LatencyFilter.all;
  _SpeedFilter _currentSpeedFilter = _SpeedFilter.all;
  Timer? _debounceTimer;
  Timer? _sniDebounceTimer;

  @override
  void initState() {
    super.initState();
    final controller =
        Provider.of<MasqueScoutController>(context, listen: false);
    _inputController = TextEditingController(text: controller.inputText);
    _sniInputController = TextEditingController(text: controller.sniInputText);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _sniDebounceTimer?.cancel();
    _inputController.dispose();
    _sniInputController.dispose();
    super.dispose();
  }

  void _onInputChanged(String text, MasqueScoutController controller) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      controller.updateInput(text);
    });
  }

  void _onSniInputChanged(String text, MasqueScoutController controller) {
    _sniDebounceTimer?.cancel();
    _sniDebounceTimer = Timer(const Duration(milliseconds: 500), () {
      controller.updateSniInput(text);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AdaptiveAppBar(
        title: 'Masque Scout',
        actions: [
          Consumer<MasqueScoutController>(
            builder: (context, controller, _) {
              final isSniMode = controller.mode == MasqueScoutMode.sni;
              final canCopyEndpoints = !isSniMode &&
                  controller.workingEndpoints.isNotEmpty &&
                  !controller.isScanning;
              final canCopySnis = isSniMode &&
                  controller.workingSnis.isNotEmpty &&
                  !controller.isSniScanning;

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canCopyEndpoints)
                    IconButton(
                      icon: const Icon(Icons.copy_all),
                      tooltip: 'Copy accessible endpoints',
                      onPressed: () =>
                          _copyWorkingEndpoints(context, controller),
                    ),
                  if (canCopySnis)
                    IconButton(
                      icon: const Icon(Icons.copy_all),
                      tooltip: 'Copy working SNIs',
                      onPressed: () => _copyWorkingSnis(context, controller),
                    ),
                  IconButton(
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: 'Settings',
                    onPressed: () => isSniMode
                        ? _showSniSettingsDialog(context, controller)
                        : _showSettingsDialog(context, controller),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: Consumer<MasqueScoutController>(
        builder: (context, controller, _) {
          final isSniMode = controller.mode == MasqueScoutMode.sni;

          return Column(
            children: [
              // Mode Segment Selector (H3 / H2 / SNI Scan)
              _buildModeSelector(context, controller),

              // Secondary Bar: Multi-port for H3/H2, Gateway selector for SNI Scan
              if (isSniMode)
                _buildSniGatewayBar(context, controller)
              else
                _buildMultiPortBar(context, controller),

              // Progress bar
              if (!isSniMode &&
                  (controller.isScanning || controller.scannedCount > 0))
                _buildProgressBar(context, controller),
              if (isSniMode &&
                  (controller.isSniScanning || controller.sniScannedCount > 0))
                _buildSniProgressBar(context, controller),

              // Gateway pre-check warning banner (when no H2 gateway could be reached)
              if (isSniMode &&
                  !controller.isSniScanning &&
                  controller.sniStatusMessage != null)
                _buildSniErrorBanner(context, controller.sniStatusMessage!),

              // Main content
              Expanded(
                child: isSniMode
                    ? (controller.isPreparingSniScan
                        ? _buildPreparingState(
                            context,
                            controller.sniStatusMessage ??
                                'Testing MASQUE H2 gateways...')
                        : controller.workingSnis.isNotEmpty
                            ? _buildSniResultsList(context, controller)
                            : _buildSniInputSection(context, controller))
                    : (controller.isPreparingScan
                        ? _buildPreparingState(
                            context, 'Preparing endpoints...')
                        : controller.workingEndpoints.isNotEmpty
                            ? _buildResultsList(context, controller)
                            : _buildInputSection(context, controller)),
              ),
            ],
          );
        },
      ),
      floatingActionButton: Consumer<MasqueScoutController>(
        builder: (context, controller, _) {
          if (controller.mode == MasqueScoutMode.sni) {
            return _buildSniFab(context, controller);
          }
          return _buildEndpointFab(context, controller);
        },
      ),
    );
  }

  Widget _buildEndpointFab(
      BuildContext context, MasqueScoutController controller) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (controller.workingEndpoints.isNotEmpty && !controller.isScanning)
          FloatingActionButton.small(
            heroTag: 'masque_toggle_view',
            onPressed: () => _showInputDialog(context, controller),
            child: const Icon(Icons.edit),
          ).animate().fadeIn(delay: 200.ms).scale(delay: 200.ms),
        if (controller.workingEndpoints.isNotEmpty) const SizedBox(height: 12),
        FloatingActionButton.extended(
          heroTag: 'masque_scan_action',
          onPressed: controller.isScanning
              ? controller.stopScan
              : controller.parsedCount > 0
                  ? controller.startScan
                  : () => _showInputDialog(context, controller),
          icon: Icon(
            controller.isScanning
                ? Icons.stop
                : controller.parsedCount > 0
                    ? Icons.play_arrow
                    : Icons.add,
          ),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              controller.isScanning
                  ? 'Stop Scan'
                  : controller.parsedCount > 0
                      ? 'Scan ${controller.parsedCount} Endpoints'
                      : 'Add Endpoints',
              maxLines: 1,
            ),
          ),
        ).animate().fadeIn(delay: 100.ms).scale(delay: 100.ms),
      ],
    );
  }

  Widget _buildSniFab(BuildContext context, MasqueScoutController controller) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (controller.workingSnis.isNotEmpty && !controller.isSniScanning)
          FloatingActionButton.small(
            heroTag: 'masque_sni_toggle_view',
            onPressed: () => _showSniInputDialog(context, controller),
            child: const Icon(Icons.edit),
          ).animate().fadeIn(delay: 200.ms).scale(delay: 200.ms),
        if (controller.workingSnis.isNotEmpty) const SizedBox(height: 12),
        FloatingActionButton.extended(
          heroTag: 'masque_sni_scan_action',
          onPressed: controller.isSniScanning
              ? controller.stopSniScan
              : controller.parsedSniCount > 0
                  ? controller.startSniScan
                  : () => _showSniInputDialog(context, controller),
          icon: Icon(
            controller.isSniScanning
                ? Icons.stop
                : controller.parsedSniCount > 0
                    ? Icons.play_arrow
                    : Icons.add,
          ),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              controller.isSniScanning
                  ? 'Stop Scan'
                  : controller.parsedSniCount > 0
                      ? 'Scan ${controller.parsedSniCount} SNIs'
                      : 'Add SNIs',
              maxLines: 1,
            ),
          ),
        ).animate().fadeIn(delay: 100.ms).scale(delay: 100.ms),
      ],
    );
  }

  // ── Mode Selector ──────────────────────────────────────────────────────────

  Widget _buildModeSelector(
      BuildContext context, MasqueScoutController controller) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      child: Row(
        children: [
          Expanded(
            child: SegmentedButton<MasqueScoutMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<MasqueScoutMode>(
                  value: MasqueScoutMode.h3,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('H3 (QUIC)', maxLines: 1),
                  ),
                  icon: Icon(Icons.flash_on, size: 16),
                ),
                ButtonSegment<MasqueScoutMode>(
                  value: MasqueScoutMode.h2,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('H2 (TCP)', maxLines: 1),
                  ),
                  icon: Icon(Icons.security, size: 16),
                ),
                ButtonSegment<MasqueScoutMode>(
                  value: MasqueScoutMode.sni,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('SNI Scan', maxLines: 1),
                  ),
                  icon: Icon(Icons.public, size: 16),
                ),
              ],
              selected: {controller.mode},
              onSelectionChanged: controller.isAnyScanning
                  ? null
                  : (newSelection) {
                      if (newSelection.isNotEmpty) {
                        controller.setMode(newSelection.first);
                      }
                    },
            ),
          ),
        ],
      ),
    );
  }

  // ── Multi-Port Toggle Bar (H3 / H2) ────────────────────────────────────────

  Widget _buildMultiPortBar(
      BuildContext context, MasqueScoutController controller) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(
            bottom: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          Icon(
            Icons.device_hub,
            size: 18,
            color: controller.config.multiPort
                ? colorScheme.primary
                : colorScheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Multi-Port Scan',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  controller.config.multiPort
                      ? 'Ports: ${MasqueIpRanges.masquePorts.join(", ")}'
                      : 'Single Port: ${controller.config.defaultPort}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: controller.config.multiPort,
            onChanged: controller.isScanning
                ? null
                : (value) => controller.setMultiPort(value),
          ),
        ],
      ),
    );
  }

  // ── Gateway Bar (SNI Scan) ─────────────────────────────────────────────────

  Widget _buildSniGatewayBar(
      BuildContext context, MasqueScoutController controller) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sniCfg = controller.sniConfig;
    final resolved = controller.resolvedGateway;

    final String gatewayTitle;
    if (sniCfg.autoSelectGateway) {
      if (resolved != null) {
        gatewayTitle =
            'Gateway: Auto → ${resolved.endpoint} (${resolved.latencyMs.toStringAsFixed(0)}ms)';
      } else {
        gatewayTitle = 'Gateway: Auto (Fast H2 Pre-Check)';
      }
    } else {
      gatewayTitle = 'Gateway: ${sniCfg.gatewayEndpoint}';
    }

    return InkWell(
      onTap: controller.isSniScanning
          ? null
          : () => _showGatewayPickerDialog(context, controller),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          border: Border(
              bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            Icon(
              sniCfg.autoSelectGateway
                  ? Icons.auto_fix_high
                  : Icons.router_outlined,
              size: 18,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    gatewayTitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFamily: 'monospace',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Upload ${sniCfg.formattedUploadSize} • Min ${sniCfg.minUploadKbps.toStringAsFixed(0)} KB/s • ${sniCfg.maxWorkers} workers',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: controller.isSniScanning
                  ? null
                  : () => _showGatewayPickerDialog(context, controller),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Change', maxLines: 1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSniErrorBanner(BuildContext context, String message) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: colorScheme.errorContainer,
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded,
              color: colorScheme.onErrorContainer, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: colorScheme.onErrorContainer,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Progress Bars ──────────────────────────────────────────────────────────

  Widget _buildProgressBar(
      BuildContext context, MasqueScoutController controller) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: controller.isPreparingScan
                  ? null
                  : controller.isScanning
                      ? controller.progress
                      : 1.0,
              minHeight: 8,
              backgroundColor: colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 12),
          if (controller.isPreparingScan)
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Preparing endpoints...'),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatItem(
                  context,
                  'Scanned',
                  '${controller.scannedCount}/${controller.parsedCount}',
                  Icons.radar,
                ),
                _buildStatItem(
                  context,
                  'Accessible',
                  '${controller.successCount}',
                  Icons.check_circle,
                  color: Colors.green,
                ),
                _buildStatItem(
                  context,
                  'Failed',
                  '${controller.failureCount}',
                  Icons.cancel,
                  color: Colors.red,
                ),
                _buildStatItem(
                  context,
                  'Progress',
                  '${(controller.progress * 100).toStringAsFixed(0)}%',
                  Icons.timelapse,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSniProgressBar(
      BuildContext context, MasqueScoutController controller) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: controller.isPreparingSniScan
                  ? null
                  : controller.isSniScanning
                      ? controller.sniProgress
                      : 1.0,
              minHeight: 8,
              backgroundColor: colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 12),
          if (controller.isPreparingSniScan)
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Starting SNI upload tests...'),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatItem(
                  context,
                  'Scanned',
                  '${controller.sniScannedCount}/${controller.parsedSniCount}',
                  Icons.radar,
                ),
                _buildStatItem(
                  context,
                  'Working',
                  '${controller.sniSuccessCount}',
                  Icons.check_circle,
                  color: Colors.green,
                ),
                _buildStatItem(
                  context,
                  'Slow',
                  '${controller.sniThrottledCount}',
                  Icons.speed,
                  color: Colors.orange,
                ),
                _buildStatItem(
                  context,
                  'Failed',
                  '${controller.sniFailureCount}',
                  Icons.cancel,
                  color: Colors.red,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    BuildContext context,
    String label,
    String value,
    IconData icon, {
    Color? color,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color ?? theme.colorScheme.primary),
        const SizedBox(width: 4),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Preparing State ────────────────────────────────────────────────────────

  Widget _buildPreparingState(BuildContext context, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(message),
        ],
      ),
    );
  }

  // ── Input Section (Endpoints H3/H2) ────────────────────────────────────────

  Widget _buildInputSection(
      BuildContext context, MasqueScoutController controller) {
    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Protocol description banner
          Card(
            elevation: 0,
            color: colorScheme.secondaryContainer.withValues(alpha: 0.4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: colorScheme.secondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          controller.config.protocol.displayName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          controller.config.protocol.description,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Preset Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.flash_on, size: 16),
                label: const Text('Seeds (Fast)'),
                onPressed: () {
                  _inputController.text = MasqueIpRanges.seedsPresetText;
                  controller.loadPreset(MasqueIpRanges.seedsPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.tune, size: 16),
                label: const Text('Balanced (Samples)'),
                onPressed: () {
                  _inputController.text = MasqueIpRanges.balancedPresetText;
                  controller.loadPreset(MasqueIpRanges.balancedPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.device_hub, size: 16),
                label: const Text('Multi-Port Seeds'),
                onPressed: () {
                  _inputController.text =
                      MasqueIpRanges.multiPortSeedsPresetText;
                  controller
                      .loadPreset(MasqueIpRanges.multiPortSeedsPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.list, size: 16),
                label: const Text('All Subnets'),
                onPressed: () {
                  _inputController.text = MasqueIpRanges.defaultPresetText;
                  controller.loadPreset(MasqueIpRanges.defaultPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.shuffle, size: 16),
                label: const Text('Shuffle'),
                onPressed: () {
                  controller.shuffleInput();
                  _inputController.text = controller.inputText;
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Input text field
          TextField(
            controller: _inputController,
            onChanged: (text) => _onInputChanged(text, controller),
            maxLines: 15,
            decoration: InputDecoration(
              labelText: 'Endpoints or Subnets (one per line)',
              hintText: '162.159.196.1\n162.159.197.0/24\n162.159.198.1:443',
              border: const OutlineInputBorder(),
              alignLabelWithHint: true,
              helperText: '${controller.parsedCount} endpoints parsed',
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear',
                onPressed: () {
                  _inputController.clear();
                  controller.clearAll();
                },
              ),
            ),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        ],
      ),
    );
  }

  // ── Input Section (SNI Scan) ───────────────────────────────────────────────

  Widget _buildSniInputSection(
      BuildContext context, MasqueScoutController controller) {
    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Info banner
          Card(
            elevation: 0,
            color: colorScheme.secondaryContainer.withValues(alpha: 0.4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.upload_rounded, color: colorScheme.secondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Aether MASQUE SNI Scanner (--masque-sni)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Tests Cloudflare CDN domains via TLS + HTTP/2 and measures real upload throughput to filter out throttled SNIs.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Preset Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.flash_on, size: 16),
                label: const Text('Aether Pool'),
                onPressed: () {
                  _sniInputController.text =
                      MasqueSniPresets.aetherPoolPresetText;
                  controller
                      .loadSniPreset(MasqueSniPresets.aetherPoolPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.cloud_outlined, size: 16),
                label: const Text('CF Popular'),
                onPressed: () {
                  _sniInputController.text = MasqueSniPresets.popularPresetText;
                  controller.loadSniPreset(MasqueSniPresets.popularPresetText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.list, size: 16),
                label: const Text('All Presets'),
                onPressed: () {
                  _sniInputController.text = MasqueSniPresets.allPresetsText;
                  controller.loadSniPreset(MasqueSniPresets.allPresetsText);
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.shuffle, size: 16),
                label: const Text('Shuffle'),
                onPressed: () {
                  controller.shuffleSniInput();
                  _sniInputController.text = controller.sniInputText;
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Domain input text field
          TextField(
            controller: _sniInputController,
            onChanged: (text) => _onSniInputChanged(text, controller),
            maxLines: 15,
            decoration: InputDecoration(
              labelText: 'Cloudflare Domains (one per line or comma-separated)',
              hintText:
                  'www.cloudflare.com\ncdnjs.cloudflare.com\nchatgpt.com',
              border: const OutlineInputBorder(),
              alignLabelWithHint: true,
              helperText: '${controller.parsedSniCount} domains parsed',
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear',
                onPressed: () {
                  _sniInputController.clear();
                  controller.clearSniAll();
                },
              ),
            ),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        ],
      ),
    );
  }

  // ── Results List (Endpoints H3/H2) ─────────────────────────────────────────

  Widget _buildResultsList(
      BuildContext context, MasqueScoutController controller) {
    final results = _filterResults(controller.workingEndpoints);

    return Column(
      children: [
        _buildFilterBar(context, controller),
        Expanded(
          child: results.isEmpty
              ? Center(
                  child: Text(
                    'No endpoints match current filter',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.outline),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    final result = results[index];
                    return _buildResultCard(context, result);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(
      BuildContext context, MasqueScoutController controller) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          FilterChip(
            label: Text('All (${controller.workingEndpoints.length})'),
            selected: _currentFilter == _LatencyFilter.all,
            onSelected: (_) =>
                setState(() => _currentFilter = _LatencyFilter.all),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('< 150ms'),
            selected: _currentFilter == _LatencyFilter.excellent,
            onSelected: (_) =>
                setState(() => _currentFilter = _LatencyFilter.excellent),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('< 300ms'),
            selected: _currentFilter == _LatencyFilter.good,
            onSelected: (_) =>
                setState(() => _currentFilter = _LatencyFilter.good),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('>= 300ms'),
            selected: _currentFilter == _LatencyFilter.fair,
            onSelected: (_) =>
                setState(() => _currentFilter = _LatencyFilter.fair),
          ),
        ],
      ),
    );
  }

  List<MasqueScoutResult> _filterResults(List<MasqueScoutResult> results) {
    return switch (_currentFilter) {
      _LatencyFilter.all => results,
      _LatencyFilter.excellent =>
        results.where((r) => (r.latencyMs ?? 999) < 150).toList(),
      _LatencyFilter.good => results
          .where((r) => (r.latencyMs ?? 999) >= 150 && (r.latencyMs ?? 999) < 300)
          .toList(),
      _LatencyFilter.fair =>
        results.where((r) => (r.latencyMs ?? 999) >= 300).toList(),
    };
  }

  Widget _buildResultCard(BuildContext context, MasqueScoutResult result) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final latency = result.latencyMs;

    Color latencyColor = Colors.green;
    if (latency == null || latency >= 300) {
      latencyColor = Colors.orange;
    } else if (latency >= 150) {
      latencyColor = Colors.amber.shade700;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: latencyColor.withValues(alpha: 0.15),
          child: Icon(
            result.protocol == MasqueProtocol.h3
                ? Icons.flash_on
                : Icons.security,
            color: latencyColor,
            size: 20,
          ),
        ),
        title: Text(
          result.endpoint,
          style: const TextStyle(
              fontWeight: FontWeight.bold, fontFamily: 'monospace'),
        ),
        subtitle: result.details != null
            ? Text(
                result.details!,
                style: TextStyle(
                    fontSize: 11, color: colorScheme.onSurfaceVariant),
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: latencyColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: latencyColor.withValues(alpha: 0.4)),
              ),
              child: Text(
                latency != null ? '${latency.toStringAsFixed(0)} ms' : 'N/A',
                style: TextStyle(
                  color: latencyColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy, size: 18),
              tooltip: 'Copy endpoint',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: result.endpoint));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Copied: ${result.endpoint}'),
                    duration: const Duration(seconds: 1),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ── Results List (SNI Scan) ────────────────────────────────────────────────

  Widget _buildSniResultsList(
      BuildContext context, MasqueScoutController controller) {
    final results = _filterSniResults(controller.workingSnis);

    return Column(
      children: [
        _buildSniFilterBar(context, controller),
        Expanded(
          child: results.isEmpty
              ? Center(
                  child: Text(
                    'No SNIs match current upload speed filter',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.outline),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    return _buildSniResultCard(context, results[index]);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSniFilterBar(
      BuildContext context, MasqueScoutController controller) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          FilterChip(
            label: Text('All (${controller.workingSnis.length})'),
            selected: _currentSpeedFilter == _SpeedFilter.all,
            onSelected: (_) =>
                setState(() => _currentSpeedFilter = _SpeedFilter.all),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('>= 300 KB/s'),
            selected: _currentSpeedFilter == _SpeedFilter.fast,
            onSelected: (_) =>
                setState(() => _currentSpeedFilter = _SpeedFilter.fast),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('>= 100 KB/s'),
            selected: _currentSpeedFilter == _SpeedFilter.good,
            onSelected: (_) =>
                setState(() => _currentSpeedFilter = _SpeedFilter.good),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('< 100 KB/s'),
            selected: _currentSpeedFilter == _SpeedFilter.slow,
            onSelected: (_) =>
                setState(() => _currentSpeedFilter = _SpeedFilter.slow),
          ),
        ],
      ),
    );
  }

  List<MasqueSniResult> _filterSniResults(List<MasqueSniResult> results) {
    return switch (_currentSpeedFilter) {
      _SpeedFilter.all => results,
      _SpeedFilter.fast =>
        results.where((r) => (r.uploadSpeedKbps ?? 0) >= 300).toList(),
      _SpeedFilter.good => results
          .where((r) =>
              (r.uploadSpeedKbps ?? 0) >= 100 &&
              (r.uploadSpeedKbps ?? 0) < 300)
          .toList(),
      _SpeedFilter.slow =>
        results.where((r) => (r.uploadSpeedKbps ?? 0) < 100).toList(),
    };
  }

  Widget _buildSniResultCard(BuildContext context, MasqueSniResult result) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final kbps = result.uploadSpeedKbps ?? 0;

    Color speedColor = Colors.green;
    if (kbps < 100) {
      speedColor = Colors.orange;
    } else if (kbps < 300) {
      speedColor = Colors.amber.shade700;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        onTap: () {
          final flag = '--masque-sni ${result.sni}';
          Clipboard.setData(ClipboardData(text: flag));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Copied: $flag'),
              duration: const Duration(seconds: 1),
            ),
          );
        },
        leading: CircleAvatar(
          backgroundColor: speedColor.withValues(alpha: 0.15),
          child: Icon(
            Icons.upload_rounded,
            color: speedColor,
            size: 20,
          ),
        ),
        title: Text(
          result.sni,
          style: const TextStyle(
              fontWeight: FontWeight.bold, fontFamily: 'monospace'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: result.details != null
            ? Text(
                result.details!,
                style: TextStyle(
                    fontSize: 11, color: colorScheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: speedColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: speedColor.withValues(alpha: 0.4)),
              ),
              child: Text(
                result.formattedUploadSpeed,
                style: TextStyle(
                  color: speedColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy, size: 18),
              tooltip: 'Copy SNI domain',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: result.sni));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Copied: ${result.sni}'),
                    duration: const Duration(seconds: 1),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ── Input Dialogs ──────────────────────────────────────────────────────────

  void _showInputDialog(
      BuildContext context, MasqueScoutController controller) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Endpoints & Subnets'),
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      controller.updateInput(_inputController.text);
                      Navigator.pop(context);
                    },
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Save', maxLines: 1),
                    ),
                  ),
                ],
              ),
              body: _buildInputSection(context, controller),
            ),
          ),
        );
      },
    );
  }

  void _showSniInputDialog(
      BuildContext context, MasqueScoutController controller) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Cloudflare SNI Domains'),
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      controller.updateSniInput(_sniInputController.text);
                      Navigator.pop(context);
                    },
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Save', maxLines: 1),
                    ),
                  ),
                ],
              ),
              body: _buildSniInputSection(context, controller),
            ),
          ),
        );
      },
    );
  }

  // ── Gateway Picker Dialog (SNI Scan) ───────────────────────────────────────

  void _showGatewayPickerDialog(
      BuildContext context, MasqueScoutController controller) {
    final textController =
        TextEditingController(text: controller.sniConfig.gatewayEndpoint);
    var autoSelect = controller.sniConfig.autoSelectGateway;
    String? errorText;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final workingH2 = controller.workingEndpoints
                .take(6)
                .map((e) => e.endpoint)
                .toList();

            return AlertDialog(
              title: const Text('Target MASQUE Gateway'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-Select Fastest H2'),
                      subtitle: const Text(
                          'Runs a fast H2 pre-check across MASQUE seeds before scanning SNIs'),
                      value: autoSelect,
                      onChanged: (val) =>
                          setDialogState(() => autoSelect = val),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: textController,
                      enabled: !autoSelect,
                      decoration: InputDecoration(
                        labelText: 'Manual Gateway IP:Port',
                        hintText: '162.159.196.1:443',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      style: const TextStyle(fontFamily: 'monospace'),
                      onChanged: (_) {
                        if (errorText != null) {
                          setDialogState(() => errorText = null);
                        }
                      },
                    ),
                    if (!autoSelect && workingH2.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'From Your IP Scan',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: workingH2
                            .map((ep) => ActionChip(
                                  label: Text(ep,
                                      style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12)),
                                  onPressed: () {
                                    textController.text = ep;
                                    setDialogState(() => errorText = null);
                                  },
                                ))
                            .toList(),
                      ),
                    ],
                    if (!autoSelect) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Aether MASQUE Seeds',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: MasqueIpRanges.masqueSeedsV4
                            .take(6)
                            .map((ip) => ActionChip(
                                  label: Text('$ip:443',
                                      style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12)),
                                  onPressed: () {
                                    textController.text = '$ip:443';
                                    setDialogState(() => errorText = null);
                                  },
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancel', maxLines: 1),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    if (autoSelect) {
                      controller.updateSniConfig(autoSelectGateway: true);
                      Navigator.pop(context);
                      return;
                    }
                    final ok = controller.setSniGatewayFromText(
                      textController.text,
                      disableAutoSelect: true,
                    );
                    if (ok) {
                      Navigator.pop(context);
                    } else {
                      setDialogState(
                          () => errorText = 'Enter a valid IP or IP:Port');
                    }
                  },
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Save', maxLines: 1),
                  ),
                ),
              ],
            );
          },
        );
      },
    ).then((_) => textController.dispose());
  }

  // ── Settings Dialogs ───────────────────────────────────────────────────────

  void _showSettingsDialog(
      BuildContext context, MasqueScoutController controller) {
    var workers = controller.config.maxWorkers;
    var timeoutSec = controller.config.timeout.inSeconds;
    var multiPort = controller.config.multiPort;
    var sni = controller.config.sni;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Masque Scout Settings'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Multi-port Switch
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Multi-Port Scanning'),
                      subtitle: const Text(
                          'Scan ports: 443, 500, 1701, 4500, 4443, 8443, 8095'),
                      value: multiPort,
                      onChanged: (val) => setDialogState(() => multiPort = val),
                    ),
                    const Divider(),

                    // Concurrency Slider
                    Text('Max Workers ($workers)'),
                    Slider(
                      value: workers.toDouble(),
                      min: 1,
                      max: 50,
                      divisions: 49,
                      label: '$workers',
                      onChanged: (v) =>
                          setDialogState(() => workers = v.toInt()),
                    ),

                    // Timeout Slider
                    Text('Timeout ($timeoutSec seconds)'),
                    Slider(
                      value: timeoutSec.toDouble(),
                      min: 1,
                      max: 15,
                      divisions: 14,
                      label: '$timeoutSec s',
                      onChanged: (v) =>
                          setDialogState(() => timeoutSec = v.toInt()),
                    ),
                    const Divider(),

                    // SNI
                    TextFormField(
                      initialValue: sni,
                      decoration: const InputDecoration(
                        labelText: 'SNI / Authority',
                        helperText: 'Default: cloudflareaccess.com',
                      ),
                      onChanged: (v) => sni = v.trim(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancel', maxLines: 1),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    controller.updateConfig(
                      maxWorkers: workers,
                      timeout: Duration(seconds: timeoutSec),
                      multiPort: multiPort,
                      sni: sni.isNotEmpty ? sni : 'cloudflareaccess.com',
                    );
                    Navigator.pop(context);
                  },
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Save', maxLines: 1),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSniSettingsDialog(
      BuildContext context, MasqueScoutController controller) {
    final cfg = controller.sniConfig;
    final originalGateway = cfg.gatewayEndpoint;
    var gatewayText = originalGateway;
    var autoSelect = cfg.autoSelectGateway;
    var workers = cfg.maxWorkers;
    var timeoutSec = cfg.timeout.inSeconds;
    var uploadSizeKb = cfg.uploadSizeKb;
    var minUploadKbps = cfg.minUploadKbps;
    var requireCf = cfg.requireCloudflareTrace;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('SNI Scanner Settings'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-Select Fastest H2'),
                      subtitle: const Text(
                          'Pre-check MASQUE H2 seeds automatically'),
                      value: autoSelect,
                      onChanged: (val) =>
                          setDialogState(() => autoSelect = val),
                    ),
                    if (!autoSelect) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        initialValue: gatewayText,
                        decoration: const InputDecoration(
                          labelText: 'Manual Gateway IP:Port',
                          helperText: 'Default: 162.159.196.1:443',
                        ),
                        style: const TextStyle(fontFamily: 'monospace'),
                        onChanged: (v) => gatewayText = v.trim(),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Upload Payload Size
                    const Text('Upload Test Size'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: MasqueSniConfig.uploadSizePresetsKb.map((kb) {
                        final label = MasqueSniConfig.formatSizeKb(kb);
                        return ChoiceChip(
                          label: Text(label),
                          selected: uploadSizeKb == kb,
                          onSelected: (_) =>
                              setDialogState(() => uploadSizeKb = kb),
                        );
                      }).toList(),
                    ),
                    const Divider(),

                    // Min Upload Speed Threshold
                    Text(
                        'Min Upload Speed (${minUploadKbps.toStringAsFixed(0)} KB/s)'),
                    Slider(
                      value: minUploadKbps.clamp(10, 500),
                      min: 10,
                      max: 500,
                      divisions: 49,
                      label: '${minUploadKbps.toStringAsFixed(0)} KB/s',
                      onChanged: (v) => setDialogState(
                          () => minUploadKbps = (v / 10).round() * 10.0),
                    ),

                    // Concurrency Slider (kept low for accurate upload speed)
                    Text('Max Workers ($workers)'),
                    Slider(
                      value: workers.toDouble().clamp(1, 10),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      label: '$workers',
                      onChanged: (v) =>
                          setDialogState(() => workers = v.toInt()),
                    ),
                    Text(
                      'Lower concurrency avoids saturating uplink bandwidth.',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    const SizedBox(height: 8),

                    // Timeout Slider
                    Text('Timeout ($timeoutSec seconds)'),
                    Slider(
                      value: timeoutSec.toDouble().clamp(3, 15),
                      min: 3,
                      max: 15,
                      divisions: 12,
                      label: '$timeoutSec s',
                      onChanged: (v) =>
                          setDialogState(() => timeoutSec = v.toInt()),
                    ),
                    const Divider(),

                    // Require Cloudflare Trace
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Verify Cloudflare CDN'),
                      subtitle: const Text('Require /cdn-cgi/trace edge reply'),
                      value: requireCf,
                      onChanged: (val) => setDialogState(() => requireCf = val),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancel', maxLines: 1),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    if (!autoSelect && gatewayText != originalGateway) {
                      controller.setSniGatewayFromText(
                        gatewayText,
                        disableAutoSelect: true,
                      );
                    }
                    controller.updateSniConfig(
                      autoSelectGateway: autoSelect,
                      maxWorkers: workers,
                      timeout: Duration(seconds: timeoutSec),
                      uploadSizeKb: uploadSizeKb,
                      minUploadKbps: minUploadKbps,
                      requireCloudflareTrace: requireCf,
                    );
                    Navigator.pop(context);
                  },
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Save', maxLines: 1),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ── Copy Helpers ───────────────────────────────────────────────────────────

  void _copyWorkingEndpoints(
      BuildContext context, MasqueScoutController controller) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Copy Clean IP:Port List'),
                subtitle: Text('${controller.workingEndpoints.length} endpoints'),
                onTap: () {
                  Clipboard.setData(
                      ClipboardData(text: controller.getWorkingEndpointsText()));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Copied endpoints to clipboard')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Copy Detailed Results with Latency'),
                subtitle:
                    const Text('Includes protocol, latency, and status details'),
                onTap: () {
                  Clipboard.setData(ClipboardData(
                      text: controller.getWorkingEndpointsDetailedText()));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Copied detailed results to clipboard')),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _copyWorkingSnis(
      BuildContext context, MasqueScoutController controller) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.terminal),
                title: const Text('Copy Aether --masque-sni Flag'),
                subtitle: Text(
                    '--masque-sni with ${controller.workingSnis.length} working SNIs'),
                onTap: () {
                  Clipboard.setData(
                      ClipboardData(text: controller.getAetherMasqueSniFlag()));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Copied --masque-sni flag to clipboard')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Copy Working SNIs (One Per Line)'),
                subtitle: Text('${controller.workingSnis.length} domains'),
                onTap: () {
                  Clipboard.setData(
                      ClipboardData(text: controller.getWorkingSnisText()));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied SNIs to clipboard')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Copy Detailed Results (Upload & Latency)'),
                subtitle: const Text(
                    'Includes upload speed, latency, protocol, and colo'),
                onTap: () {
                  Clipboard.setData(ClipboardData(
                      text: controller.getWorkingSnisDetailedText()));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Copied detailed results to clipboard')),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
