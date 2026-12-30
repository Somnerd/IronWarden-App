import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironwarden_app/data/repositories/shield_repository.dart';
import 'package:ironwarden_app/data/services/desktop_autowire_io.dart';
import 'package:ironwarden_app/data/services/desktop_autowire_service.dart';
import 'package:ironwarden_app/data/services/desktop_tray_service.dart';
import 'package:ironwarden_app/data/services/keystore_secret_service.dart';
import 'package:ironwarden_app/data/services/shield_engine_service.dart';
import 'package:ironwarden_app/domain/models/shield_models.dart';
import 'package:ironwarden_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryVault implements SecretVaultService {
  String? pepper;
  String? token;
  String? managedToken;
  ChatConfig chatConfig = const ChatConfig();

  @override
  Future<String?> readLocalToken() async => token;

  @override
  Future<String?> readPepperHex() async => pepper;

  @override
  Future<void> writeLocalToken(String value) async => token = value;

  @override
  Future<void> writePepperHex(String value) async => pepper = value;

  @override
  Future<String?> readManagedDeviceToken() async => managedToken;

  @override
  Future<void> writeManagedDeviceToken(String value) async =>
      managedToken = value;

  @override
  Future<void> deleteManagedDeviceToken() async => managedToken = null;

  @override
  Future<ChatConfig> readChatConfig() async => chatConfig;

  @override
  Future<void> writeChatConfig(ChatConfig config) async => chatConfig = config;
}

class _FakeAutoWire implements DesktopAutoWireService {
  bool launchAtLogin = false;
  int healCalls = 0;

  @override
  bool get isSupported => false;

  @override
  bool get isWindowsSystemProxySupported => false;

  @override
  String get osDisplayName => 'Linux';

  @override
  Future<List<AutoWireStatus>> applyOnToggle({
    required int port,
    required String localToken,
  }) async =>
      const [];

  @override
  Future<List<AutoWireStatus>> restoreOnToggleOff() async => const [];

  @override
  Future<void> healStaleLoopbackProxyIfStopped() async {
    healCalls++;
  }

  @override
  Future<bool> isLaunchAtLoginEnabled() async => launchAtLogin;

  @override
  Future<bool> setLaunchAtLogin(bool enable) async {
    launchAtLogin = enable;
    return launchAtLogin;
  }

  @override
  Future<WindowsProxyState> inspectWindowsProxy({
    String? pacUrl,
    String? caCertPath,
  }) async =>
      const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );

  @override
  Future<WindowsProxyState> installLocalCaCert(
    String caCertPath, {
    String? pacUrl,
  }) async =>
      const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );

  @override
  Future<WindowsProxyState> setWindowsSystemProxy({
    required bool enable,
    required String pacUrl,
    String? caCertPath,
  }) async =>
      const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );
}

class _FakeEngine implements ShieldEngineService {
  bool running = false;
  String activePreset = 'full_sovereign';
  int scanned = 0;
  int redacted = 0;
  final Map<String, String> tokens = {};
  final List<RedactionSummaryEvent> events = [];

  @override
  Future<ShieldStatusSnapshot> startShield({
    required String dataDir,
    String? pepperHex,
    String? localToken,
    required String preset,
    int bindPort = 8080,
    bool fallbackEphemeralPort = true,
    bool enableMitmProxy = false,
    int mitmPort = 8081,
    List<String> customAiHosts = const [],
  }) async {
    running = true;
    activePreset = preset;
    return ShieldStatusSnapshot(
      running: true,
      version: '1.4.0',
      listenAddr: 'http://127.0.0.1:8080',
      port: 8080,
      activePreset: activePreset,
      promptsScanned: scanned,
      piiRedacted: redacted,
      pepperHex: pepperHex ?? 'aa' * 32,
      localToken: localToken ?? 'iw_local_${'bb' * 32}',
      recentEvents: List.unmodifiable(events),
    );
  }

  @override
  Future<ShieldStatusSnapshot> stopShield() async {
    running = false;
    return ShieldStatusSnapshot(
      running: false,
      version: '1.4.0',
      activePreset: activePreset,
    );
  }

  @override
  Future<ShieldStatusSnapshot> getStatus() async => ShieldStatusSnapshot(
        running: running,
        version: '1.4.0',
        listenAddr: running ? 'http://127.0.0.1:8080' : '',
        port: running ? 8080 : 0,
        activePreset: activePreset,
        promptsScanned: scanned,
        piiRedacted: redacted,
        recentEvents: List.unmodifiable(events),
      );

  @override
  Future<ScrubOutcome> scrubText(
    String text, {
    String sessionId = 'local_device',
  }) async {
    var out = text;
    var count = 0;
    final cats = <String>[];
    if (out.contains('123-45-6789')) {
      out = out.replaceAll('123-45-6789', '[SSN_1]');
      tokens['[SSN_1]'] = '123-45-6789';
      cats.add('IdentificationNumber');
      count++;
    }
    if (out.contains('alice@example.com')) {
      out = out.replaceAll('alice@example.com', '[EMAIL_1]');
      tokens['[EMAIL_1]'] = 'alice@example.com';
      cats.add('ContactInfo');
      count++;
    }
    if (out.contains('110380405')) {
      out = out.replaceAll('110380405', '[AFM_1]');
      tokens['[AFM_1]'] = '110380405';
      cats.add('IdentificationNumber');
      count++;
    }
    if (out.contains('nikos@company.eu')) {
      out = out.replaceAll('nikos@company.eu', '[EMAIL_2]');
      tokens['[EMAIL_2]'] = 'nikos@company.eu';
      cats.add('ContactInfo');
      count++;
    }
    scanned++;
    redacted += count;
    events.insert(
      0,
      RedactionSummaryEvent(
        id: scanned,
        timestamp: '2026-12-29T00:00:00Z',
        source: 'on_device_ffi',
        isBlocked: false,
        redactionCount: count,
        categories: cats,
        ruleIds: const ['rule'],
      ),
    );
    return ScrubOutcome(
      ok: true,
      sanitizedText: out,
      isBlocked: false,
      redactionCount: count,
      tokenMap: Map.of(tokens),
      categories: cats,
    );
  }

  @override
  Future<String> restoreText(
    String text, {
    String sessionId = 'local_device',
  }) async {
    var out = text;
    tokens.forEach((k, v) => out = out.replaceAll(k, v));
    return out;
  }

  @override
  Future<String> setPreset(String presetId) async {
    activePreset = presetId;
    return activePreset;
  }

  @override
  Future<AuditVerificationStatus> verifyAudit() async =>
      AuditVerificationStatus(
        configured: true,
        chainIntact: true,
        verifiedCount: scanned,
        archivedCount: 0,
        gdprRedactedCount: 0,
        failures: const [],
      );

  @override
  Future<Map<String, dynamic>> applyManagedPolicy(
    Map<String, dynamic> policy,
  ) async =>
      {'ok': true};

  @override
  Future<Map<String, dynamic>> clearManagedPolicy() async => {'ok': true};
}

class _FakeTrayService implements DesktopTrayService {
  DesktopTrayActions? actions;
  TrayStateSnapshot? lastState;
  int hideCount = 0;

  @override
  bool get isSupported => true;

  @override
  Future<void> initialize(DesktopTrayActions actions) async {
    this.actions = actions;
  }

  @override
  Future<void> syncState(TrayStateSnapshot state) async {
    lastState = state;
  }

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> hideToTray() async {
    hideCount++;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets(
    '1-Toggle lifecycle, Onboarding, Self-Test, Quick Scrub/Restore/Clear, Preset switch, Audit Verify & JSON report, and System Tray',
    (WidgetTester tester) async {
      String? lastClipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.ironwarden.app/hooks'),
        (call) async {
          if (call.method == 'isAccessibilityEnabled' ||
              call.method == 'hasLiveGuardService' ||
              call.method == 'isShieldKeyboardEnabled') {
            return false;
          }
          return null;
        },
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final map = call.arguments as Map<dynamic, dynamic>;
            lastClipboard = map['text']?.toString();
          } else if (call.method == 'Clipboard.getData') {
            return {'text': lastClipboard ?? ''};
          }
          return null;
        },
      );

      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1280, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final vault = _InMemoryVault();
      final engine = _FakeEngine();
      final tray = _FakeTrayService();
      final autoWire = _FakeAutoWire();
      final repo = ShieldRepository(
        engine: engine,
        vault: vault,
        desktopAutoWire: autoWire,
        dataDirResolver: () async => 'test_dir',
      );

      await tester.pumpWidget(
        IronWardenApp(repository: repo, trayService: tray),
      );
      await tester.pumpAndSettle();

      // Startup self-heal ran while shield was stopped.
      expect(autoWire.healCalls, 1);

      // Onboarding card visible and dismissible.
      expect(find.byKey(const Key('onboarding_card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dismiss_onboarding_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding_card')), findsNothing);

      // Initially paused and tray initialized.
      expect(find.text('SHIELD PAUSED'), findsOneWidget);
      expect(tray.actions, isNotNull);
      expect(tray.lastState?.shieldRunning, isFalse);

      // Hide-to-tray button in desktop AppBar works.
      await tester.tap(find.byKey(const Key('hide_to_tray_btn')));
      await tester.pump();
      expect(tray.hideCount, 1);

      // Tap giant 1-Toggle power button ON.
      await tester.tap(find.byKey(const Key('shield_power_toggle')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(engine.running, isTrue);
      expect(find.text('PROTECTION ACTIVE'), findsOneWidget);
      expect(tray.lastState?.shieldRunning, isTrue);
      expect(vault.pepper, isNotNull);
      expect(vault.token, startsWith('iw_local_'));

      // Instant PII Self-Test works.
      final selfTestBtn = find.byKey(const Key('instant_self_test_btn'));
      await tester.ensureVisible(selfTestBtn);
      await tester.tap(selfTestBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('self_test_result_box')), findsOneWidget);
      expect(find.textContaining('[AFM_1]'), findsOneWidget);

      // Switch preset to HIPAA / Medical.
      final hipaaChip = find.byKey(const Key('preset_hipaa'));
      await tester.ensureVisible(hipaaChip);
      await tester.pump();
      await tester.tap(hipaaChip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(engine.activePreset, 'hipaa');

      // Navigate to Quick Scrub tab.
      await tester.tap(find.text('Scrub'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(
        find.byKey(const Key('quick_scrub_input')),
        'SSN 123-45-6789 email alice@example.com',
      );
      await tester.tap(find.byKey(const Key('quick_scrub_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('[SSN_1]'), findsOneWidget);
      expect(find.textContaining('[EMAIL_1]'), findsOneWidget);
      expect(find.text('ContactInfo'), findsWidgets);

      // Restore tokens.
      final restoreBtn = find.byKey(const Key('quick_restore_btn'));
      await tester.ensureVisible(restoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.text('SSN 123-45-6789 email alice@example.com'),
        findsWidgets,
      );

      // Clear quick scrub.
      await tester.tap(find.byKey(const Key('quick_clear_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick_scrub_output')), findsNothing);

      // Verify Audit Vault chain integrity & copy JSON compliance report.
      await tester.tap(find.text('Audit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('verify_audit_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('CHAIN INTACT'), findsOneWidget);

      await tester.tap(find.byKey(const Key('copy_compliance_report_btn')));
      await tester.pumpAndSettle();
      expect(lastClipboard, isNotNull);
      final report = jsonDecode(lastClipboard!) as Map<String, dynamic>;
      expect(report['contains_raw_pii'], isFalse);
      expect(report['active_preset'], 'hipaa');
      expect((report['audit_chain'] as Map<String, dynamic>)['chain_intact'],
          isTrue);

      // Tray Quit action cleanly stops shield while preserving auto-start pref.
      await tray.actions!.onQuitRequested();
      await tester.pumpAndSettle();
      expect(engine.running, isFalse);
      final prefsAfterQuit = await repo.loadPrefs();
      expect(prefsAfterQuit.enabled, isTrue);

      // Re-enable from tray menu toggle, then disable via UI toggle.
      await tray.actions!.onToggleShield(true);
      await tester.pumpAndSettle();
      expect(engine.running, isTrue);

      // Return to Shield tab and toggle OFF.
      await tester.tap(find.text('Shield'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final toggleBtn = find.byKey(const Key('shield_power_toggle'));
      await tester.ensureVisible(toggleBtn);
      await tester.pump();
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.text('SHIELD PAUSED'), findsOneWidget);
      expect(tray.lastState?.shieldRunning, isFalse);
    },
  );

  test(
    'discoverFirefoxProfileDirsFromRoots finds classic and MSIX profiles and skips non-profiles',
    () async {
      final tmp = await Directory.systemTemp.createTemp('iw_ff_roots_test_');
      addTearDown(() => tmp.delete(recursive: true));
      final sep = Platform.pathSeparator;

      final classicRoot = Directory('${tmp.path}${sep}classic');
      final classicProfile = Directory('${classicRoot.path}${sep}abc.default-release')
        ..createSync(recursive: true);
      File('${classicProfile.path}${sep}prefs.js').writeAsStringSync('');
      Directory('${classicRoot.path}${sep}Crash Reports')
          .createSync(recursive: true);

      final msixRoot = Directory(
        '${tmp.path}${sep}Packages${sep}Mozilla.Firefox_n80bbvh6b1yt2${sep}LocalCache${sep}Roaming${sep}Mozilla${sep}Firefox${sep}Profiles',
      );
      final msixProfile = Directory('${msixRoot.path}${sep}ojj6k7ip.default-release')
        ..createSync(recursive: true);
      File('${msixProfile.path}${sep}prefs.js').writeAsStringSync('');
      Directory('${msixRoot.path}${sep}Pending Pings')
          .createSync(recursive: true);

      final missingRoot = Directory('${tmp.path}${sep}does_not_exist');

      final found = IoDesktopAutoWireService.discoverFirefoxProfileDirsFromRoots(
        [classicRoot, msixRoot, missingRoot],
      );
      final paths = found.map((d) => d.path).toList();
      expect(paths, contains(classicProfile.path));
      expect(paths, contains(msixProfile.path));
      expect(paths.length, 2);
    },
  );

  test(
    'isIronWardenLoopbackPacUrl matches plain and cache-busted loopback PAC URLs only',
    () {
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://127.0.0.1:8081/proxy.pac',
        ),
        isTrue,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://127.0.0.1:8081/proxy.pac?v=1767090000',
        ),
        isTrue,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'HTTP://127.0.0.1:18080/PROXY.PAC?v=42&foo=bar',
        ),
        isTrue,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://example.com:8081/proxy.pac',
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://127.0.0.1:8081/other.pac',
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://127.0.0.1:8081/proxy.pac/extra',
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'http://127.0.0.1:/proxy.pac',
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(
          'https://127.0.0.1:8081/proxy.pac',
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(null),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(''),
        isFalse,
      );
    },
  );

  test(
    'buildCacheBustedPacUrl appends ?v= or replaces existing query string',
    () {
      expect(
        IoDesktopAutoWireService.buildCacheBustedPacUrl(
          'http://127.0.0.1:8081/proxy.pac',
          versionToken: 1767090000,
        ),
        'http://127.0.0.1:8081/proxy.pac?v=1767090000',
      );
      expect(
        IoDesktopAutoWireService.buildCacheBustedPacUrl(
          'http://127.0.0.1:8081/proxy.pac?v=111&old=1',
          versionToken: 222,
        ),
        'http://127.0.0.1:8081/proxy.pac?v=222',
      );
      final dynamicUrl = IoDesktopAutoWireService.buildCacheBustedPacUrl(
        'http://127.0.0.1:8081/proxy.pac',
      );
      expect(
        IoDesktopAutoWireService.isIronWardenLoopbackPacUrl(dynamicUrl),
        isTrue,
      );
      expect(dynamicUrl, contains('?v='));
    },
  );

  test(
    'firefoxNeedsOneTimeRestart checks explicit prefs.js overrides and Linux cert9.db',
    () async {
      final tmp = await Directory.systemTemp.createTemp('iw_ff_restart_test_');
      addTearDown(() => tmp.delete(recursive: true));
      final sep = Platform.pathSeparator;

      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          const [],
          isLinux: false,
        ),
        isFalse,
      );

      final defaultProf = Directory('${tmp.path}${sep}default')..createSync();
      File('${defaultProf.path}${sep}prefs.js').writeAsStringSync(
        'user_pref("browser.startup.homepage", "about:home");\n'
        'user_pref("network.proxy.type", 5);\n',
      );
      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          [defaultProf],
          isLinux: false,
        ),
        isFalse,
      );
      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          [defaultProf],
          isLinux: true,
        ),
        isTrue,
      );
      File('${defaultProf.path}${sep}cert9.db').writeAsStringSync('');
      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          [defaultProf],
          isLinux: true,
        ),
        isFalse,
      );

      final disabledRootsProf = Directory('${tmp.path}${sep}no_roots')
        ..createSync();
      File('${disabledRootsProf.path}${sep}prefs.js').writeAsStringSync(
        'user_pref("security.enterprise_roots.enabled", false);\n',
      );
      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          [disabledRootsProf],
          isLinux: false,
        ),
        isTrue,
      );

      final directProxyProf = Directory('${tmp.path}${sep}direct_proxy')
        ..createSync();
      File('${directProxyProf.path}${sep}prefs.js').writeAsStringSync(
        'user_pref("network.proxy.type", 0);\n',
      );
      expect(
        IoDesktopAutoWireService.firefoxNeedsOneTimeRestart(
          [directProxyProf],
          isLinux: false,
        ),
        isTrue,
      );
    },
  );

  test(
    'writePersistentFirefoxUserJs writes managed trust & instant PAC prefs idempotently',
    () async {
      final tmp = await Directory.systemTemp.createTemp('iw_ff_userjs_test_');
      addTearDown(() => tmp.delete(recursive: true));
      final sep = Platform.pathSeparator;
      final prof = Directory('${tmp.path}${sep}prof')..createSync();
      final userJs = File('${prof.path}${sep}user.js');
      userJs.writeAsStringSync('user_pref("custom.pref", true);\n');

      final first =
          await IoDesktopAutoWireService.writePersistentFirefoxUserJs([prof]);
      expect(first, 1);
      final content = userJs.readAsStringSync();
      expect(content, contains('user_pref("custom.pref", true);'));
      expect(
        content,
        contains('user_pref("security.enterprise_roots.enabled", true);'),
      );
      expect(content, contains('user_pref("network.proxy.type", 5);'));
      expect(
        content,
        contains('user_pref("network.proxy.reload_pac_delay", 0);'),
      );

      final second =
          await IoDesktopAutoWireService.writePersistentFirefoxUserJs([prof]);
      expect(second, 0);
      expect(userJs.readAsStringSync(), content);
    },
  );
}
