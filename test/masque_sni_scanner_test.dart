import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rdnbenet/core/services/masque_sni_scanner.dart';
import 'package:rdnbenet/core/theme/app_theme.dart';
import 'package:rdnbenet/features/masque_scout/data/masque_sni_presets.dart';
import 'package:rdnbenet/features/masque_scout/masque_scout_controller.dart';
import 'package:rdnbenet/features/masque_scout/masque_scout_screen.dart';

void main() {
  group('MasqueSniScanner domain parsing', () {
    test('normalizes URLs, trailing dots, ports, uppercase, and deduplicates', () {
      const raw = '''
# Comment line
https://WWW.Cloudflare.com/path?x=1
cdnjs.cloudflare.com., speed.cloudflare.com:443
http://CHATGPT.COM/
www.cloudflare.com
''';
      final parsed = MasqueSniScanner.parseDomainInput(raw);
      expect(parsed, [
        'www.cloudflare.com',
        'cdnjs.cloudflare.com',
        'speed.cloudflare.com',
        'chatgpt.com',
      ]);
    });

    test('rejects IP addresses and invalid hostnames like Aether --masque-sni', () {
      const raw = '''
162.159.196.1
2606:4700::1
localhost
bad_domain.com
-leading.com
valid-domain.co.uk
''';
      final parsed = MasqueSniScanner.parseDomainInput(raw);
      expect(parsed, ['valid-domain.co.uk']);
    });

    test('presets parse cleanly with no empty or invalid entries', () {
      final aether = MasqueSniScanner.parseDomainInput(
          MasqueSniPresets.aetherPoolPresetText);
      final popular = MasqueSniScanner.parseDomainInput(
          MasqueSniPresets.popularPresetText);
      final all =
          MasqueSniScanner.parseDomainInput(MasqueSniPresets.allPresetsText);

      expect(aether.length, MasqueSniPresets.aetherPool.length);
      expect(popular.length, greaterThanOrEqualTo(30));
      expect(all.length, greaterThanOrEqualTo(popular.length));
      expect(all, contains('www.cloudflare.com'));
      expect(all, contains('cdnjs.cloudflare.com'));
    });
  });

  group('MasqueScoutController SNI mode', () {
    test('preserves endpoint and SNI inputs independently when switching modes', () {
      final controller = MasqueScoutController();
      addTearDown(controller.dispose);

      expect(controller.mode, MasqueScoutMode.h3);
      expect(controller.parsedCount, greaterThan(0));
      expect(controller.parsedSniCount, MasqueSniPresets.aetherPool.length);

      controller.setMode(MasqueScoutMode.sni);
      expect(controller.mode, MasqueScoutMode.sni);

      controller.updateSniInput('custom1.example.com\ncustom2.example.com');
      expect(controller.parsedSnis, [
        'custom1.example.com',
        'custom2.example.com',
      ]);

      // Switch back to H2 — endpoint input is untouched
      controller.setMode(MasqueScoutMode.h2);
      expect(controller.parsedCount, greaterThan(0));

      // Switch back to SNI — custom SNI list is preserved
      controller.setMode(MasqueScoutMode.sni);
      expect(controller.parsedSnis, [
        'custom1.example.com',
        'custom2.example.com',
      ]);
    });

    test('parses IPv4, IPv4:port, and [IPv6]:port gateways', () {
      final controller = MasqueScoutController();
      addTearDown(controller.dispose);

      expect(controller.setSniGatewayFromText('162.159.198.1'), isTrue);
      expect(controller.sniConfig.gatewayHost, '162.159.198.1');
      expect(controller.sniConfig.gatewayPort, 443);

      expect(controller.setSniGatewayFromText('162.159.198.2:8443'), isTrue);
      expect(controller.sniConfig.gatewayHost, '162.159.198.2');
      expect(controller.sniConfig.gatewayPort, 8443);

      expect(
          controller.setSniGatewayFromText('[2606:4700:d0::a29f:c602]:443'),
          isTrue);
      expect(controller.sniConfig.gatewayHost, '2606:4700:d0::a29f:c602');
      expect(controller.sniConfig.gatewayPort, 443);

      expect(controller.setSniGatewayFromText('162.159.198.1:99999'), isFalse);
      expect(controller.setSniGatewayFromText(''), isFalse);
    });

    test('upload size presets are 1 MB, 5 MB, and 15 MB with 5 MB default', () {
      const cfg = MasqueSniConfig();
      expect(MasqueSniConfig.uploadSizePresetsKb, [1024, 5120, 15360]);
      expect(cfg.uploadSizeKb, 5120);
      expect(cfg.formattedUploadSize, '5 MB');
      expect(MasqueSniConfig.formatSizeKb(1024), '1 MB');
      expect(MasqueSniConfig.formatSizeKb(5120), '5 MB');
      expect(MasqueSniConfig.formatSizeKb(15360), '15 MB');
      expect(MasqueSniConfig.formatSizeKb(512), '512 KB');
    });

    test('autoSelectGateway defaults to true and can be toggled cleanly', () {
      final controller = MasqueScoutController();
      addTearDown(controller.dispose);

      expect(controller.sniConfig.autoSelectGateway, isTrue);

      controller.setSniGatewayFromText('162.159.198.1:443');
      expect(controller.sniConfig.autoSelectGateway, isFalse);

      controller.updateSniConfig(autoSelectGateway: true);
      expect(controller.sniConfig.autoSelectGateway, isTrue);
    });

    test('findFastestH2Gateway handles empty candidates and cancellation', () async {
      final emptyResult = await MasqueSniScanner.findFastestH2Gateway(
        candidates: const [],
        probeSnis: const ['www.cloudflare.com'],
      );
      expect(emptyResult, isNull);

      final cancelledResult = await MasqueSniScanner.findFastestH2Gateway(
        candidates: const [('162.159.196.1', 443)],
        probeSnis: const ['www.cloudflare.com'],
        isCancelled: () => true,
      );
      expect(cancelledResult, isNull);
    });
  });

  group('MasqueScoutScreen SNI UI', () {
    testWidgets(
        'SNI Scan mode and settings dialog render without overflow on 360x640 at 1.35x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final controller = MasqueScoutController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: ChangeNotifierProvider<MasqueScoutController>.value(
            value: controller,
            child: const MasqueScoutScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      // Switch to SNI Scan mode
      await tester.tap(find.text('SNI Scan'));
      await tester.pumpAndSettle();

      var err = tester.takeException();
      expect(err, isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString());
      expect(find.text('Aether Pool'), findsOneWidget);
      expect(find.text('CF Popular'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);

      // Open SNI Settings dialog
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      err = tester.takeException();
      expect(err, isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString());
      expect(find.text('SNI Scanner Settings'), findsOneWidget);
      expect(find.text('1 MB'), findsOneWidget);
      expect(find.text('5 MB'), findsOneWidget);
      expect(find.text('15 MB'), findsOneWidget);
      final chip5Mb = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('5 MB'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(chip5Mb.selected, isTrue);

      await tester.ensureVisible(find.text('15 MB'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('15 MB'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(controller.sniConfig.uploadSizeKb, 15360);
      expect(find.textContaining('Upload 15 MB'), findsOneWidget);
    });
  });
}
