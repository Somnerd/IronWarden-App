import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ironwarden_app/data/repositories/shield_repository.dart';
import 'package:ironwarden_app/data/services/desktop_autowire_service.dart';
import 'package:ironwarden_app/data/services/keystore_secret_service.dart';
import 'package:ironwarden_app/data/services/managed_sync_service.dart';
import 'package:ironwarden_app/data/services/shield_engine_service.dart';
import 'package:ironwarden_app/domain/models/shield_models.dart';
import 'package:ironwarden_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemVault implements SecretVaultService {
  String? pepper;
  String? token;
  String? managedToken;
  ChatConfig chatConfig = const ChatConfig();

  @override
  Future<String?> readPepperHex() async => pepper;
  @override
  Future<void> writePepperHex(String value) async => pepper = value;
  @override
  Future<String?> readLocalToken() async => token;
  @override
  Future<void> writeLocalToken(String value) async => token = value;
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

class _StubAutoWire implements DesktopAutoWireService {
  @override
  bool get isSupported => false;
  @override
  bool get isWindowsSystemProxySupported => false;
  @override
  String get osDisplayName => 'Windows';
  @override
  Future<List<AutoWireStatus>> applyOnToggle({
    required int port,
    required String localToken,
  }) async =>
      const [];
  @override
  Future<List<AutoWireStatus>> restoreOnToggleOff() async => const [];
  @override
  Future<void> healStaleLoopbackProxyIfStopped() async {}
  @override
  Future<bool> isLaunchAtLoginEnabled() async => false;
  @override
  Future<bool> setLaunchAtLogin(bool enable) async => enable;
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

class _ManagedFakeEngine implements ShieldEngineService {
  bool running = false;
  String preset = 'full_sovereign';
  Map<String, dynamic>? lastAppliedPolicy;
  int clearCalls = 0;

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
    this.preset = preset;
    return getStatus();
  }

  @override
  Future<ShieldStatusSnapshot> stopShield() async {
    running = false;
    return getStatus();
  }

  @override
  Future<ShieldStatusSnapshot> getStatus() async {
    final p = lastAppliedPolicy;
    return ShieldStatusSnapshot(
      running: running,
      version: '1.4.0',
      listenAddr: running ? 'http://127.0.0.1:8080' : '',
      port: running ? 8080 : 0,
      activePreset: p?['locked_preset']?.toString() ?? preset,
      localToken: 'iw_local_test',
      pepperHex: 'aa' * 32,
      managed: p != null,
      managedOrgName: p?['org_name']?.toString(),
      managedPolicyVersion: (p?['policy_version'] as num?)?.toInt(),
      managedMode: p?['mode']?.toString() ?? 'unmanaged',
      lockedPreset: p?['locked_preset']?.toString(),
      blockedAiHosts:
          (p?['blocked_ai_hosts'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      remoteAuditActive: p?['remote_audit_endpoint'] != null &&
          p?['remote_audit_token'] != null,
    );
  }

  @override
  Future<ScrubOutcome> scrubText(
    String text, {
    String sessionId = 'local_device',
  }) async =>
      ScrubOutcome(
        ok: true,
        sanitizedText: text,
        isBlocked: false,
        redactionCount: 0,
        tokenMap: const {},
      );

  @override
  Future<String> restoreText(
    String text, {
    String sessionId = 'local_device',
  }) async =>
      text;

  @override
  Future<String> setPreset(String presetId) async {
    final locked = lastAppliedPolicy?['locked_preset']?.toString();
    if (locked != null && locked != presetId) {
      throw Exception('Preset is locked by organization policy');
    }
    preset = presetId;
    return preset;
  }

  @override
  Future<AuditVerificationStatus> verifyAudit() async =>
      const AuditVerificationStatus(
        configured: true,
        chainIntact: true,
        verifiedCount: 1,
        archivedCount: 0,
        gdprRedactedCount: 0,
        failures: [],
      );

  @override
  Future<Map<String, dynamic>> applyManagedPolicy(
    Map<String, dynamic> policy,
  ) async {
    lastAppliedPolicy = Map<String, dynamic>.from(policy);
    if (policy['locked_preset'] != null) {
      preset = policy['locked_preset'].toString();
    }
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> clearManagedPolicy() async {
    lastAppliedPolicy = null;
    clearCalls++;
    return {'ok': true};
  }
}

void main() {
  testWidgets(
    'Managed Enterprise enrollment, policy sync v2, preset lock, remote audit token merge, and unenroll',
    (WidgetTester tester) async {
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
      SharedPreferences.setMockInitialValues({
        'iw_onboarding_dismissed': true,
      });
      await tester.binding.setSurfaceSize(const Size(1280, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var policyVersion = 1;
      final mockClient = MockClient((req) async {
        if (req.url.path == '/api/v1/managed/enroll' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['enrollment_token'], 'iw_enroll_demo123');
          return http.Response(
            jsonEncode({
              'ok': true,
              'device_id': 'dev-001',
              'device_token': 'iw_dev_secret_token',
              'org_id': 'org-acme',
              'org_name': 'Acme Corp',
              'license_tier': 'enterprise',
              'policy': {
                'enabled': true,
                'org_id': 'org-acme',
                'org_name': 'Acme Corp',
                'policy_version': policyVersion,
                'mode': 'hybrid_enforced',
                'locked_preset': 'hipaa',
                'extra_rules_yaml': 'rules: []',
                'custom_ai_hosts': ['ai.acme.internal'],
                'blocked_ai_hosts': ['deepseek.com'],
                'gateway_url': null,
                'remote_audit_endpoint':
                    'https://warden.acme.com/api/v1/managed/audit/ingest',
                'signature_hmac_sha256': 'deadbeef',
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/managed/policy' && req.method == 'GET') {
          expect(req.headers['authorization'], 'Bearer iw_dev_secret_token');
          return http.Response(
            jsonEncode({
              'ok': true,
              'policy': {
                'enabled': true,
                'org_id': 'org-acme',
                'org_name': 'Acme Corp',
                'policy_version': 2,
                'mode': 'server_gateway',
                'locked_preset': 'pci_dss',
                'extra_rules_yaml': 'rules: []',
                'custom_ai_hosts': ['ai.acme.internal'],
                'blocked_ai_hosts': ['deepseek.com', 'grok.com'],
                'gateway_url': 'https://gw.acme.com/v1/chat/completions',
                'remote_audit_endpoint':
                    'https://warden.acme.com/api/v1/managed/audit/ingest',
                'signature_hmac_sha256': 'cafebabe',
              },
            }),
            200,
          );
        }
        return http.Response('{"error":"not found"}', 404);
      });

      final vault = _MemVault();
      final engine = _ManagedFakeEngine();
      final repo = ShieldRepository(
        engine: engine,
        vault: vault,
        desktopAutoWire: _StubAutoWire(),
        managedSync: ManagedSyncService(client: mockClient),
        dataDirResolver: () async => 'test_dir',
      );

      await tester.pumpWidget(IronWardenApp(repository: repo));
      await tester.pumpAndSettle();

      // Start shield first so hot policy apply runs immediately on enroll.
      await tester.tap(find.byKey(const Key('shield_power_toggle')));
      await tester.pumpAndSettle();
      expect(engine.running, isTrue);

      // Open Enterprise tab (6th tab).
      await tester.tap(find.text('Enterprise'));
      await tester.pumpAndSettle();
      expect(find.text('Community Edition'), findsOneWidget);

      // Expand Paid Tier enrollment form and enroll.
      await tester.tap(find.byKey(const Key('enterprise_connect_expansion')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('enterprise_server_url_input')),
        'https://warden.acme.com',
      );
      await tester.enterText(
        find.byKey(const Key('enterprise_token_input')),
        'iw_enroll_demo123',
      );
      await tester.enterText(
        find.byKey(const Key('enterprise_alias_input')),
        'laptop-nikolas',
      );
      await tester.enterText(
        find.byKey(const Key('enterprise_email_input')),
        'nikolas@acme.com',
      );
      final enrollBtn = find.byKey(const Key('enterprise_enroll_btn'));
      await tester.ensureVisible(enrollBtn);
      await tester.pumpAndSettle();
      await tester.tap(enrollBtn);
      await tester.pumpAndSettle();

      // Verify device token stored in vault AND merged as remote_audit_token.
      expect(vault.managedToken, 'iw_dev_secret_token');
      expect(engine.lastAppliedPolicy, isNotNull);
      expect(
        engine.lastAppliedPolicy!['remote_audit_token'],
        'iw_dev_secret_token',
      );
      expect(engine.lastAppliedPolicy!['locked_preset'], 'hipaa');
      expect(find.byKey(const Key('enterprise_org_name')), findsOneWidget);
      expect(find.text('Acme Corp'), findsOneWidget);
      expect(find.text('deepseek.com'), findsOneWidget);

      // Verify Shield tab displays emerald managed banner & locks preset switching.
      await tester.tap(find.text('Shield'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('managed_banner')), findsOneWidget);
      expect(
        find.text('MANAGED BY ACME CORP • POLICY v1'),
        findsOneWidget,
      );

      final gdprChip = find.byKey(const Key('preset_gdpr'));
      await tester.ensureVisible(gdprChip);
      await tester.pumpAndSettle();
      await tester.tap(gdprChip);
      await tester.pumpAndSettle();
      expect(
        find.text('Locked by Organization Policy (hipaa)'),
        findsWidgets,
      );
      expect(engine.preset, 'hipaa');

      // Sync policy v2 from Enterprise tab.
      await tester.tap(find.text('Enterprise'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('enterprise_sync_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Policy v2'), findsOneWidget);
      expect(find.text('Server Gateway'), findsOneWidget);
      expect(find.text('grok.com'), findsOneWidget);
      expect(engine.lastAppliedPolicy!['locked_preset'], 'pci_dss');
      expect(
        engine.lastAppliedPolicy!['remote_audit_token'],
        'iw_dev_secret_token',
      );

      // Unenroll cleanly clears vault token and calls iw_clear_managed_policy.
      await tester.tap(find.byKey(const Key('enterprise_unenroll_btn')));
      await tester.pumpAndSettle();
      expect(vault.managedToken, isNull);
      expect(engine.clearCalls, 1);
      expect(find.text('Community Edition'), findsOneWidget);
    },
  );
}
