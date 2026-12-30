import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/shield_models.dart';
import '../services/android_hooks_service.dart';
import '../services/desktop_autowire_service.dart';
import '../services/keystore_secret_service.dart';
import '../services/managed_sync_service.dart';
import '../services/shield_engine_service.dart';
import '../services/shielded_chat_service.dart';

typedef DataDirResolver = Future<String> Function();

class ShieldRepository {
  ShieldRepository({
    ShieldEngineService? engine,
    SecretVaultService? vault,
    DesktopAutoWireService? desktopAutoWire,
    AndroidHooksService? androidHooks,
    ShieldedChatService? chatService,
    ManagedSyncService? managedSync,
    DataDirResolver? dataDirResolver,
  })  : _engine = engine ?? createDefaultShieldEngineService(),
        _vault = vault ?? KeystoreSecretVaultService(),
        _desktopAutoWire = desktopAutoWire ?? createDesktopAutoWireService(),
        _androidHooks = androidHooks ?? AndroidHooksService(),
        _chatService = chatService ?? ShieldedChatService(),
        _managedSync = managedSync ?? ManagedSyncService(),
        _dataDirResolver = dataDirResolver ?? _defaultDataDirResolver;

  static const _prefEnabled = 'iw_enabled';
  static const _prefPreset = 'iw_preset';
  static const _prefLiveGuard = 'iw_android_live_guard';
  static const _prefWindowsVpnProxy = 'iw_windows_vpn_proxy';
  static const _prefCustomAiHosts = 'iw_custom_ai_hosts';
  static const _prefOnboardingDismissed = 'iw_onboarding_dismissed';
  static const _prefManagedEnrollment = 'iw_managed_enrollment_json';

  final ShieldEngineService _engine;
  final SecretVaultService _vault;
  final DesktopAutoWireService _desktopAutoWire;
  final AndroidHooksService _androidHooks;
  final ShieldedChatService _chatService;
  final ManagedSyncService _managedSync;
  final DataDirResolver _dataDirResolver;

  String? _cachedLocalToken;
  int _cachedPort = 8080;

  bool get isAndroidPlatform => _androidHooks.isAndroidPlatform;
  bool get isDesktopAutoWireSupported => _desktopAutoWire.isSupported;
  bool get isWindowsSystemProxySupported =>
      _desktopAutoWire.isWindowsSystemProxySupported;
  String get osDisplayName => _desktopAutoWire.osDisplayName;
  String? get activeLocalToken => _cachedLocalToken;
  int get activePort => _cachedPort;

  static Future<String> _defaultDataDirResolver() async {
    if (kIsWeb) return 'web';
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }

  Future<
      ({
        bool enabled,
        String preset,
        bool liveGuard,
        bool windowsVpnProxy,
        List<String> customAiHosts,
        bool onboardingDismissed,
        ManagedEnrollment? managedEnrollment,
      })> loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    ManagedEnrollment? enrollment;
    final rawEnrollment = prefs.getString(_prefManagedEnrollment);
    if (rawEnrollment != null && rawEnrollment.isNotEmpty) {
      try {
        enrollment = ManagedEnrollment.fromJson(
          jsonDecode(rawEnrollment) as Map<String, dynamic>,
        );
      } catch (_) {
        enrollment = null;
      }
    }
    return (
      enabled: prefs.getBool(_prefEnabled) ?? false,
      preset: prefs.getString(_prefPreset) ?? 'full_sovereign',
      liveGuard: prefs.getBool(_prefLiveGuard) ?? true,
      windowsVpnProxy: prefs.getBool(_prefWindowsVpnProxy) ?? false,
      customAiHosts: prefs.getStringList(_prefCustomAiHosts) ?? const [],
      onboardingDismissed: prefs.getBool(_prefOnboardingDismissed) ?? false,
      managedEnrollment: enrollment,
    );
  }

  Future<void> dismissOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefOnboardingDismissed, true);
  }

  Future<void> saveCustomAiHosts(List<String> hosts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefCustomAiHosts, hosts);
  }

  Future<void> healStaleLoopbackProxyIfStopped() =>
      _desktopAutoWire.healStaleLoopbackProxyIfStopped();

  Future<bool> isLaunchAtLoginEnabled() =>
      _desktopAutoWire.isLaunchAtLoginEnabled();

  Future<bool> setLaunchAtLogin(bool enable) =>
      _desktopAutoWire.setLaunchAtLogin(enable);

  Future<ChatConfig> loadChatConfig() => _vault.readChatConfig();

  Future<void> saveChatConfig(ChatConfig config) =>
      _vault.writeChatConfig(config);

  Future<MdmBootstrapConfig?> discoverMdmBootstrap() =>
      _managedSync.discoverMdmBootstrap();

  Future<
      ({
        ShieldStatusSnapshot status,
        List<AutoWireStatus> autoWire,
        WindowsProxyState windowsProxy,
      })> enableShield({
    required String preset,
    required bool liveGuardEnabled,
    bool autoEnableWindowsProxy = false,
    List<String> customAiHosts = const [],
    List<String> blockedAiHosts = const [],
    ManagedEnrollment? managedEnrollment,
  }) async {
    final dataDir = await _dataDirResolver();
    final storedPepper = await _vault.readPepperHex();
    final storedToken = await _vault.readLocalToken();

    final mergedCustomHosts = <String>{
      ...customAiHosts,
      if (managedEnrollment != null) ...managedEnrollment.policy.customAiHosts,
    }.toList(growable: false);

    final snapshot = await _engine.startShield(
      dataDir: dataDir,
      pepperHex: storedPepper,
      localToken: storedToken,
      preset: managedEnrollment?.policy.lockedPreset ?? preset,
      enableMitmProxy: _desktopAutoWire.isSupported,
      customAiHosts: mergedCustomHosts,
    );

    if (snapshot.running) {
      if (storedPepper == null && snapshot.pepperHex != null) {
        await _vault.writePepperHex(snapshot.pepperHex!);
      }
      if (storedToken == null && snapshot.localToken != null) {
        await _vault.writeLocalToken(snapshot.localToken!);
      }
      _cachedLocalToken = snapshot.localToken ?? storedToken;
      _cachedPort = snapshot.port > 0 ? snapshot.port : 8080;

      // Apply active managed policy immediately after engine starts.
      var effectiveSnapshot = snapshot;
      if (managedEnrollment != null) {
        final devToken = await _vault.readManagedDeviceToken();
        await _engine.applyManagedPolicy(
          managedEnrollment.policy.toCorePolicyPayload(devToken),
        );
        effectiveSnapshot = await _engine.getStatus();
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefEnabled, true);
      await prefs.setString(_prefPreset, effectiveSnapshot.activePreset);

      await _androidHooks.syncRuntimeState(
        running: true,
        port: _cachedPort,
        localToken: _cachedLocalToken ?? '',
        liveGuardEnabled: liveGuardEnabled,
        customAiHosts: mergedCustomHosts,
        blockedAiHosts:
            managedEnrollment?.policy.blockedAiHosts ?? blockedAiHosts,
      );

      final autoWire = await _desktopAutoWire.applyOnToggle(
        port: _cachedPort,
        localToken: _cachedLocalToken ?? '',
      );

      var winProxy = await _desktopAutoWire.inspectWindowsProxy(
        pacUrl: effectiveSnapshot.pacUrl,
        caCertPath: effectiveSnapshot.caCertPath,
      );
      if ((autoEnableWindowsProxy || winProxy.systemProxyEnabled) &&
          winProxy.supported &&
          winProxy.caTrusted &&
          effectiveSnapshot.pacUrl != null) {
        winProxy = await _desktopAutoWire.setWindowsSystemProxy(
          enable: true,
          pacUrl: effectiveSnapshot.pacUrl!,
          caCertPath: effectiveSnapshot.caCertPath,
        );
      }

      return (
        status: effectiveSnapshot,
        autoWire: autoWire,
        windowsProxy: winProxy,
      );
    }

    return (
      status: snapshot,
      autoWire: const <AutoWireStatus>[],
      windowsProxy: const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      ),
    );
  }

  Future<
      ({
        ShieldStatusSnapshot status,
        List<AutoWireStatus> autoWire,
        WindowsProxyState windowsProxy,
      })> disableShield({bool preserveAutoStartPref = false}) async {
    final snapshot = await _engine.stopShield();
    if (!preserveAutoStartPref) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefEnabled, false);
    }

    await _androidHooks.syncRuntimeState(
      running: false,
      port: _cachedPort,
      localToken: '',
      liveGuardEnabled: false,
    );
    final autoWire = await _desktopAutoWire.restoreOnToggleOff();
    final winProxy = await _desktopAutoWire.inspectWindowsProxy();
    return (status: snapshot, autoWire: autoWire, windowsProxy: winProxy);
  }

  Future<ShieldStatusSnapshot> refreshStatus() async {
    final snapshot = await _engine.getStatus();
    if (snapshot.running) {
      if (snapshot.port > 0) _cachedPort = snapshot.port;
      if (snapshot.localToken != null && snapshot.localToken!.isNotEmpty) {
        _cachedLocalToken = snapshot.localToken;
      }
    }
    return snapshot;
  }

  Future<String> selectPreset(String presetId) async {
    final active = await _engine.setPreset(presetId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefPreset, active);
    return active;
  }

  Future<ScrubOutcome> scrubText(String text) => _engine.scrubText(text);

  Future<String> restoreText(String text) => _engine.restoreText(text);

  Future<AuditVerificationStatus> verifyAudit() => _engine.verifyAudit();

  // --- Managed Enterprise Tier ---

  Future<ManagedEnrollment> enrollManagedDevice({
    required String serverUrl,
    required String enrollmentToken,
    required String deviceAlias,
    required String userEmail,
    required bool shieldRunning,
    required bool liveGuardEnabled,
    required List<String> customAiHosts,
  }) async {
    final platformName = currentOsDisplayName().toLowerCase();
    final osVersion = kIsWeb ? 'web' : Platform.operatingSystemVersion;
    final res = await _managedSync.enroll(
      serverUrl: serverUrl,
      enrollmentToken: enrollmentToken,
      deviceAlias: deviceAlias,
      userEmail: userEmail,
      platform: platformName,
      osVersion: osVersion,
      appVersion: '1.4.0',
    );

    await _vault.writeManagedDeviceToken(res.deviceToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefManagedEnrollment,
      jsonEncode(res.enrollment.toJson()),
    );

    if (shieldRunning) {
      await _engine.applyManagedPolicy(
        res.enrollment.policy.toCorePolicyPayload(res.deviceToken),
      );
      await _androidHooks.syncRuntimeState(
        running: true,
        port: _cachedPort,
        localToken: _cachedLocalToken ?? '',
        liveGuardEnabled: liveGuardEnabled,
        customAiHosts: {
          ...customAiHosts,
          ...res.enrollment.policy.customAiHosts,
        }.toList(growable: false),
        blockedAiHosts: res.enrollment.policy.blockedAiHosts,
      );
    }

    return res.enrollment;
  }

  Future<ManagedEnrollment> syncManagedPolicy({
    required ManagedEnrollment current,
    required bool shieldRunning,
    required bool liveGuardEnabled,
    required List<String> customAiHosts,
  }) async {
    final devToken = await _vault.readManagedDeviceToken();
    if (devToken == null || devToken.isEmpty) {
      throw ManagedSyncException('Device token missing — re-enroll device.');
    }
    final policy = await _managedSync.fetchPolicy(
      serverUrl: current.serverUrl,
      deviceToken: devToken,
    );
    final updated = current.copyWith(
      policy: policy,
      lastSyncedAt: DateTime.now().toUtc().toIso8601String(),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefManagedEnrollment, jsonEncode(updated.toJson()));

    if (shieldRunning) {
      await _engine.applyManagedPolicy(
        policy.toCorePolicyPayload(devToken),
      );
      await _androidHooks.syncRuntimeState(
        running: true,
        port: _cachedPort,
        localToken: _cachedLocalToken ?? '',
        liveGuardEnabled: liveGuardEnabled,
        customAiHosts: {
          ...customAiHosts,
          ...policy.customAiHosts,
        }.toList(growable: false),
        blockedAiHosts: policy.blockedAiHosts,
      );
    }
    return updated;
  }

  Future<ManagedHeartbeatResult> sendManagedHeartbeat({
    required ManagedEnrollment current,
    required ShieldStatusSnapshot status,
    required bool auditChainIntact,
  }) async {
    final devToken = await _vault.readManagedDeviceToken();
    if (devToken == null || devToken.isEmpty) {
      throw ManagedSyncException('Device token missing.');
    }
    return _managedSync.heartbeat(
      serverUrl: current.serverUrl,
      deviceToken: devToken,
      appVersion: status.version,
      platform: currentOsDisplayName().toLowerCase(),
      shieldRunning: status.running,
      activePreset: status.activePreset,
      policyVersion: current.policy.policyVersion,
      promptsScanned: status.promptsScanned,
      piiRedacted: status.piiRedacted,
      injectionsBlocked: status.injectionsBlocked,
      auditChainIntact: auditChainIntact,
    );
  }

  Future<void> unenrollManagedDevice({
    required bool shieldRunning,
    required bool liveGuardEnabled,
    required List<String> customAiHosts,
  }) async {
    await _vault.deleteManagedDeviceToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefManagedEnrollment);
    if (shieldRunning) {
      await _engine.clearManagedPolicy();
      await _androidHooks.syncRuntimeState(
        running: true,
        port: _cachedPort,
        localToken: _cachedLocalToken ?? '',
        liveGuardEnabled: liveGuardEnabled,
        customAiHosts: customAiHosts,
        blockedAiHosts: const [],
      );
    }
  }

  // --- Platform Hooks ---

  Future<void> setLiveGuardEnabled({
    required bool enabled,
    required bool shieldRunning,
    List<String> customAiHosts = const [],
    List<String> blockedAiHosts = const [],
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefLiveGuard, enabled);
    await _androidHooks.syncRuntimeState(
      running: shieldRunning,
      port: _cachedPort,
      localToken: _cachedLocalToken ?? '',
      liveGuardEnabled: enabled,
      customAiHosts: customAiHosts,
      blockedAiHosts: blockedAiHosts,
    );
  }

  Future<bool> hasLiveGuardService() => _androidHooks.hasLiveGuardService();

  Future<bool> isAccessibilityEnabled() =>
      _androidHooks.isAccessibilityEnabled();

  Future<void> openAccessibilitySettings() =>
      _androidHooks.openAccessibilitySettings();

  Future<String?> consumeInitialScrubText() =>
      _androidHooks.consumeInitialScrubText();

  Future<bool> isShieldKeyboardEnabled() =>
      _androidHooks.isShieldKeyboardEnabled();

  Future<void> openInputMethodSettings() =>
      _androidHooks.openInputMethodSettings();

  Future<void> showInputMethodPicker() =>
      _androidHooks.showInputMethodPicker();

  Future<WindowsProxyState> inspectWindowsProxy({
    String? pacUrl,
    String? caCertPath,
  }) =>
      _desktopAutoWire.inspectWindowsProxy(
        pacUrl: pacUrl,
        caCertPath: caCertPath,
      );

  Future<WindowsProxyState> installLocalCaCert(
    String caCertPath, {
    String? pacUrl,
  }) =>
      _desktopAutoWire.installLocalCaCert(caCertPath, pacUrl: pacUrl);

  Future<WindowsProxyState> setWindowsSystemProxy({
    required bool enable,
    required String pacUrl,
    String? caCertPath,
  }) async {
    final state = await _desktopAutoWire.setWindowsSystemProxy(
      enable: enable,
      pacUrl: pacUrl,
      caCertPath: caCertPath,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefWindowsVpnProxy, state.systemProxyEnabled);
    return state;
  }

  Future<String> sendShieldedChat({
    required String targetUrl,
    required String model,
    required String userMessage,
    String upstreamApiKey = '',
    List<Map<String, String>> history = const [],
  }) async {
    final token = _cachedLocalToken ?? await _vault.readLocalToken() ?? '';
    return _chatService.sendMessage(
      port: _cachedPort,
      localToken: token,
      targetUrl: targetUrl,
      model: model,
      userMessage: userMessage,
      upstreamApiKey: upstreamApiKey,
      history: history,
    );
  }
}
