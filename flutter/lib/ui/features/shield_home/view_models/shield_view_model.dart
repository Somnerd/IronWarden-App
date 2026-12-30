import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

import '../../../../data/repositories/shield_repository.dart';
import '../../../../domain/models/shield_models.dart';

class ShieldViewModel extends ChangeNotifier {
  ShieldViewModel({required ShieldRepository repository}) : _repo = repository;

  static const selfTestSample =
      'My name is Nikolas, AFM 110380405, email nikos@company.eu';

  final ShieldRepository _repo;

  ShieldStatusSnapshot _status = const ShieldStatusSnapshot(
    running: false,
    version: '1.4.0',
  );
  ShieldStatusSnapshot get status => _status;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _isScrubbing = false;
  bool get isScrubbing => _isScrubbing;

  bool _isVerifyingAudit = false;
  bool get isVerifyingAudit => _isVerifyingAudit;

  bool _isSendingChat = false;
  bool get isSendingChat => _isSendingChat;

  bool _isSyncingManaged = false;
  bool get isSyncingManaged => _isSyncingManaged;

  bool _isRunningSelfTest = false;
  bool get isRunningSelfTest => _isRunningSelfTest;

  String _selectedPreset = 'full_sovereign';
  String get selectedPreset => _selectedPreset;

  bool _liveGuardEnabled = true;
  bool get liveGuardEnabled => _liveGuardEnabled;

  bool _hasLiveGuardService = false;
  bool get hasLiveGuardService => _hasLiveGuardService;

  bool _accessibilityServiceActive = false;
  bool get accessibilityServiceActive => _accessibilityServiceActive;

  bool _shieldKeyboardEnabled = false;
  bool get shieldKeyboardEnabled => _shieldKeyboardEnabled;

  bool _launchAtLoginEnabled = false;
  bool get launchAtLoginEnabled => _launchAtLoginEnabled;

  bool _onboardingDismissed = false;
  bool get onboardingDismissed => _onboardingDismissed;

  bool _windowsVpnProxyPref = false;
  List<String> _customAiHosts = const [];
  List<String> get customAiHosts => List.unmodifiable(_customAiHosts);

  ManagedEnrollment? _managedEnrollment;
  ManagedEnrollment? get managedEnrollment => _managedEnrollment;

  MdmBootstrapConfig? _mdmBootstrap;
  MdmBootstrapConfig? get mdmBootstrap => _mdmBootstrap;

  String? _managedError;
  String? get managedError => _managedError;

  ChatConfig _chatConfig = const ChatConfig();
  ChatConfig get chatConfig => _chatConfig;

  ScrubOutcome? _selfTestOutcome;
  ScrubOutcome? get selfTestOutcome => _selfTestOutcome;

  int? _selfTestElapsedMs;
  int? get selfTestElapsedMs => _selfTestElapsedMs;

  WindowsProxyState _windowsProxy = const WindowsProxyState(
    supported: false,
    caTrusted: false,
    systemProxyEnabled: false,
  );
  WindowsProxyState get windowsProxy => _windowsProxy;

  String? _errorBanner;
  String? get errorBanner => _errorBanner;

  String? _initialScrubInput;
  String? get initialScrubInput => _initialScrubInput;

  ScrubOutcome? _lastScrubOutcome;
  ScrubOutcome? get lastScrubOutcome => _lastScrubOutcome;

  String _lastRestoredText = '';
  String get lastRestoredText => _lastRestoredText;

  AuditVerificationStatus? _auditStatus;
  AuditVerificationStatus? get auditStatus => _auditStatus;

  List<AutoWireStatus> _autoWireStatuses = const [];
  List<AutoWireStatus> get autoWireStatuses => _autoWireStatuses;

  final List<ChatMessageItem> _chatMessages = [];
  List<ChatMessageItem> get chatMessages => List.unmodifiable(_chatMessages);

  Timer? _pollTimer;
  Timer? _managedSyncTimer;

  bool get isAndroidPlatform => _repo.isAndroidPlatform;
  bool get isDesktopAutoWireSupported => _repo.isDesktopAutoWireSupported;
  bool get isWindowsSystemProxySupported =>
      _repo.isWindowsSystemProxySupported;
  String get osDisplayName => _repo.osDisplayName;
  String? get activeLocalToken => _repo.activeLocalToken;
  int get activePort => _repo.activePort;

  bool get isManaged => _managedEnrollment != null || _status.managed;

  String? get lockedPreset =>
      _managedEnrollment?.policy.lockedPreset ?? _status.lockedPreset;

  List<String> get effectiveBlockedAiHosts =>
      _managedEnrollment?.policy.blockedAiHosts ?? _status.blockedAiHosts;

  Future<void> initialize() async {
    final prefs = await _repo.loadPrefs();
    _selectedPreset = prefs.preset;
    _liveGuardEnabled = prefs.liveGuard;
    _windowsVpnProxyPref = prefs.windowsVpnProxy;
    _customAiHosts = List<String>.from(prefs.customAiHosts);
    _onboardingDismissed = prefs.onboardingDismissed;
    _managedEnrollment = prefs.managedEnrollment;
    if (_managedEnrollment?.policy.lockedPreset != null) {
      _selectedPreset = _managedEnrollment!.policy.lockedPreset!;
    }
    _chatConfig = await _repo.loadChatConfig();
    _hasLiveGuardService = await _repo.hasLiveGuardService();
    _accessibilityServiceActive = _hasLiveGuardService
        ? await _repo.isAccessibilityEnabled()
        : false;
    _shieldKeyboardEnabled = await _repo.isShieldKeyboardEnabled();
    _launchAtLoginEnabled = await _repo.isLaunchAtLoginEnabled();
    _mdmBootstrap =
        _managedEnrollment == null ? await _repo.discoverMdmBootstrap() : null;

    // Self-heal any stale loopback proxy left from an unclean shutdown.
    if (!prefs.enabled) {
      await _repo.healStaleLoopbackProxyIfStopped();
    }

    _windowsProxy = await _repo.inspectWindowsProxy();
    _initialScrubInput = await _repo.consumeInitialScrubText();
    notifyListeners();

    if (_managedEnrollment != null) {
      _startManagedTimer();
    }

    if (prefs.enabled) {
      await toggleShield(true);
    }
  }

  Future<void> dismissOnboarding() async {
    _onboardingDismissed = true;
    await _repo.dismissOnboarding();
    notifyListeners();
  }

  Future<void> toggleLaunchAtLogin(bool enable) async {
    _launchAtLoginEnabled = await _repo.setLaunchAtLogin(enable);
    notifyListeners();
  }

  Future<void> saveChatConfig(ChatConfig config) async {
    _chatConfig = config;
    await _repo.saveChatConfig(config);
    notifyListeners();
  }

  void clearChatMessages() {
    _chatMessages.clear();
    notifyListeners();
  }

  void clearQuickScrub() {
    _lastScrubOutcome = null;
    _lastRestoredText = '';
    notifyListeners();
  }

  Future<void> runInstantSelfTest() async {
    if (_isRunningSelfTest) return;
    _isRunningSelfTest = true;
    _errorBanner = null;
    notifyListeners();

    try {
      if (!_status.running) {
        await toggleShield(true);
        if (!_status.running) return;
      }
      final sw = Stopwatch()..start();
      final outcome = await _repo.scrubText(selfTestSample);
      sw.stop();
      _selfTestOutcome = outcome;
      _selfTestElapsedMs = sw.elapsedMilliseconds;
      await _refreshStatusQuietly();
    } catch (e) {
      _errorBanner = e.toString();
    } finally {
      _isRunningSelfTest = false;
      notifyListeners();
    }
  }

  String buildComplianceReportJson() {
    final audit = _auditStatus;
    return const JsonEncoder.withIndent('  ').convert({
      'report_type': 'ironwarden_compliance_verification',
      'generated_at': DateTime.now().toUtc().toIso8601String(),
      'engine_version': _status.version,
      'shield_running': _status.running,
      'active_preset': _status.activePreset,
      'managed': isManaged,
      'managed_org_name': _managedEnrollment?.orgName ?? _status.managedOrgName,
      'managed_policy_version': _managedEnrollment?.policy.policyVersion ??
          _status.managedPolicyVersion,
      'managed_mode': _managedEnrollment?.policy.mode ?? _status.managedMode,
      'remote_audit_active': _status.remoteAuditActive,
      'metrics': {
        'prompts_scanned': _status.promptsScanned,
        'pii_redacted': _status.piiRedacted,
        'injections_blocked': _status.injectionsBlocked,
      },
      'audit_chain': audit == null
          ? {'verified': false, 'status': 'not_run_yet'}
          : {
              'verified': true,
              'configured': audit.configured,
              'chain_intact': audit.chainIntact,
              'verified_count': audit.verifiedCount,
              'archived_count': audit.archivedCount,
              'gdpr_redacted_count': audit.gdprRedactedCount,
              'failure_count': audit.failures.length,
            },
      'contains_raw_pii': false,
    });
  }

  Future<void> refreshPlatformHookState() async {
    _hasLiveGuardService = await _repo.hasLiveGuardService();
    _accessibilityServiceActive = _hasLiveGuardService
        ? await _repo.isAccessibilityEnabled()
        : false;
    _shieldKeyboardEnabled = await _repo.isShieldKeyboardEnabled();
    _launchAtLoginEnabled = await _repo.isLaunchAtLoginEnabled();
    if (_repo.isWindowsSystemProxySupported) {
      _windowsProxy = await _repo.inspectWindowsProxy(
        pacUrl: _status.pacUrl,
        caCertPath: _status.caCertPath,
      );
    }
    notifyListeners();
  }

  Future<void> toggleShield(bool enable) async {
    if (_isBusy) return;
    _isBusy = true;
    _errorBanner = null;
    notifyListeners();

    try {
      if (enable) {
        final result = await _repo.enableShield(
          preset: _selectedPreset,
          liveGuardEnabled: _liveGuardEnabled,
          autoEnableWindowsProxy: _windowsVpnProxyPref,
          customAiHosts: _customAiHosts,
          blockedAiHosts: effectiveBlockedAiHosts,
          managedEnrollment: _managedEnrollment,
        );
        _status = result.status;
        _autoWireStatuses = result.autoWire;
        _windowsProxy = result.windowsProxy;
        if (_status.running) {
          _selectedPreset = _status.activePreset;
          _startPolling();
        } else {
          _errorBanner =
              _status.errorMessage ?? 'Failed to start on-device shield.';
        }
      } else {
        _stopPolling();
        final result = await _repo.disableShield();
        _status = result.status;
        _autoWireStatuses = result.autoWire;
        _windowsProxy = result.windowsProxy;
      }
    } catch (e) {
      _errorBanner = e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> selectPreset(String presetId) async {
    final locked = lockedPreset;
    if (locked != null && presetId != locked) {
      _errorBanner = 'Locked by Organization Policy ($locked)';
      notifyListeners();
      return;
    }
    _selectedPreset = presetId;
    _errorBanner = null;
    notifyListeners();

    if (!_status.running) return;
    try {
      final active = await _repo.selectPreset(presetId);
      _selectedPreset = active;
      await _refreshStatusQuietly();
    } catch (e) {
      _errorBanner = e.toString();
      notifyListeners();
    }
  }

  Future<void> scrubNow(String text) async {
    if (text.trim().isEmpty) return;
    _isScrubbing = true;
    _errorBanner = null;
    _lastRestoredText = '';
    notifyListeners();

    try {
      if (!_status.running) {
        await toggleShield(true);
        if (!_status.running) return;
      }
      _lastScrubOutcome = await _repo.scrubText(text);
      await _refreshStatusQuietly();
    } catch (e) {
      _errorBanner = e.toString();
    } finally {
      _isScrubbing = false;
      notifyListeners();
    }
  }

  Future<void> restoreNow(String sanitizedText) async {
    if (sanitizedText.trim().isEmpty || !_status.running) return;
    _isScrubbing = true;
    _errorBanner = null;
    notifyListeners();

    try {
      _lastRestoredText = await _repo.restoreText(sanitizedText);
    } catch (e) {
      _errorBanner = e.toString();
    } finally {
      _isScrubbing = false;
      notifyListeners();
    }
  }

  Future<void> runAuditVerify() async {
    if (!_status.running) {
      _errorBanner =
          'Enable the shield first to verify the on-device audit chain.';
      notifyListeners();
      return;
    }
    _isVerifyingAudit = true;
    _errorBanner = null;
    notifyListeners();

    try {
      _auditStatus = await _repo.verifyAudit();
    } catch (e) {
      _errorBanner = e.toString();
    } finally {
      _isVerifyingAudit = false;
      notifyListeners();
    }
  }

  // --- Managed Enterprise Actions ---

  Future<bool> enrollEnterprise({
    required String serverUrl,
    required String enrollmentToken,
    required String deviceAlias,
    required String userEmail,
  }) async {
    if (_isSyncingManaged) return false;
    _isSyncingManaged = true;
    _managedError = null;
    _errorBanner = null;
    notifyListeners();

    try {
      final enrollment = await _repo.enrollManagedDevice(
        serverUrl: serverUrl,
        enrollmentToken: enrollmentToken,
        deviceAlias: deviceAlias,
        userEmail: userEmail,
        shieldRunning: _status.running,
        liveGuardEnabled: _liveGuardEnabled,
        customAiHosts: _customAiHosts,
      );
      _managedEnrollment = enrollment;
      _mdmBootstrap = null;
      if (enrollment.policy.lockedPreset != null) {
        _selectedPreset = enrollment.policy.lockedPreset!;
      }
      _startManagedTimer();
      await _refreshStatusQuietly();
      await _refreshActiveSystemProxyPac();
      return true;
    } catch (e) {
      _managedError = e.toString();
      return false;
    } finally {
      _isSyncingManaged = false;
      notifyListeners();
    }
  }

  Future<bool> syncManagedPolicyNow() async {
    final current = _managedEnrollment;
    if (current == null || _isSyncingManaged) return false;
    _isSyncingManaged = true;
    _managedError = null;
    notifyListeners();

    try {
      final updated = await _repo.syncManagedPolicy(
        current: current,
        shieldRunning: _status.running,
        liveGuardEnabled: _liveGuardEnabled,
        customAiHosts: _customAiHosts,
      );
      _managedEnrollment = updated;
      if (updated.policy.lockedPreset != null) {
        _selectedPreset = updated.policy.lockedPreset!;
      }
      await _refreshStatusQuietly();
      await _refreshActiveSystemProxyPac();
      return true;
    } catch (e) {
      _managedError = e.toString();
      return false;
    } finally {
      _isSyncingManaged = false;
      notifyListeners();
    }
  }

  Future<void> unenrollEnterprise() async {
    _stopManagedTimer();
    _isSyncingManaged = true;
    _managedError = null;
    notifyListeners();

    try {
      await _repo.unenrollManagedDevice(
        shieldRunning: _status.running,
        liveGuardEnabled: _liveGuardEnabled,
        customAiHosts: _customAiHosts,
      );
      _managedEnrollment = null;
      await _refreshStatusQuietly();
    } catch (e) {
      _managedError = e.toString();
    } finally {
      _isSyncingManaged = false;
      notifyListeners();
    }
  }

  void _startManagedTimer() {
    _managedSyncTimer?.cancel();
    _managedSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(_runBackgroundHeartbeat());
    });
  }

  void _stopManagedTimer() {
    _managedSyncTimer?.cancel();
    _managedSyncTimer = null;
  }

  Future<void> _runBackgroundHeartbeat() async {
    final current = _managedEnrollment;
    if (current == null || _isSyncingManaged) return;
    try {
      final hb = await _repo.sendManagedHeartbeat(
        current: current,
        status: _status,
        auditChainIntact: _auditStatus?.chainIntact ?? true,
      );
      if (hb.revoked) {
        await unenrollEnterprise();
        _managedError = 'Device was revoked by your organization administrator.';
        notifyListeners();
        return;
      }
      if (hb.syncRequired) {
        await syncManagedPolicyNow();
      }
    } catch (_) {
      // Offline / transient network failure: fail closed locally with last signed policy.
    }
  }

  Future<void> toggleAndroidLiveGuard(bool enabled) async {
    _liveGuardEnabled = enabled;
    await _repo.setLiveGuardEnabled(
      enabled: enabled,
      shieldRunning: _status.running,
      customAiHosts: {
        ..._customAiHosts,
        if (_managedEnrollment != null) ..._managedEnrollment!.policy.customAiHosts,
      }.toList(growable: false),
      blockedAiHosts: effectiveBlockedAiHosts,
    );
    _accessibilityServiceActive = await _repo.isAccessibilityEnabled();
    notifyListeners();
  }

  Future<void> openAndroidAccessibility() async {
    await _repo.openAccessibilitySettings();
  }

  Future<void> openAndroidKeyboardSettings() async {
    await _repo.openInputMethodSettings();
  }

  Future<void> showAndroidKeyboardPicker() async {
    await _repo.showInputMethodPicker();
  }

  Future<void> installWindowsLocalCa() async {
    if (!_status.running) {
      await toggleShield(true);
      if (!_status.running) return;
    }
    final certPath = _status.caCertPath ?? _windowsProxy.caCertPath;
    if (certPath == null || certPath.isEmpty) {
      _errorBanner = 'Local CA certificate path unavailable. Restart Shield.';
      notifyListeners();
      return;
    }
    _errorBanner = null;
    notifyListeners();
    _windowsProxy = await _repo.installLocalCaCert(
      certPath,
      pacUrl: _status.pacUrl,
    );
    notifyListeners();
  }

  Future<void> toggleWindowsVpnProxy(bool enable) async {
    if (!_status.running && enable) {
      await toggleShield(true);
      if (!_status.running) return;
    }
    final pacUrl = _status.pacUrl ?? _windowsProxy.pacUrl;
    if (pacUrl == null || pacUrl.isEmpty) {
      _errorBanner = 'Local PAC proxy is not running. Turn Shield ON first.';
      notifyListeners();
      return;
    }
    _errorBanner = null;
    _windowsProxy = await _repo.setWindowsSystemProxy(
      enable: enable,
      pacUrl: pacUrl,
      caCertPath: _status.caCertPath,
    );
    _windowsVpnProxyPref = _windowsProxy.systemProxyEnabled;
    notifyListeners();
  }

  Future<ScrubOutcome> scrubForWebAi(String text) async {
    if (!_status.running) {
      await toggleShield(true);
      if (!_status.running) {
        return ScrubOutcome(
          ok: false,
          sanitizedText: text,
          isBlocked: false,
          redactionCount: 0,
          tokenMap: const {},
          errorMessage: 'Shield paused',
        );
      }
    }
    final outcome = await _repo.scrubText(text);
    await _refreshStatusQuietly();
    return outcome;
  }

  Future<void> sendChatMessage({
    required String prompt,
    required String targetUrl,
    required String model,
    String upstreamApiKey = '',
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || _isSendingChat) return;

    if (!_status.running) {
      await toggleShield(true);
      if (!_status.running) return;
    }

    final history = _chatMessages
        .where((m) => !m.isError)
        .map((m) => {'role': m.role, 'content': m.text})
        .toList(growable: false);

    _chatMessages.add(
      ChatMessageItem(role: 'user', text: trimmed, timestamp: DateTime.now()),
    );
    _isSendingChat = true;
    _errorBanner = null;
    notifyListeners();

    try {
      final reply = await _repo.sendShieldedChat(
        targetUrl: targetUrl,
        model: model,
        userMessage: trimmed,
        upstreamApiKey: upstreamApiKey,
        history: history,
      );
      _chatMessages.add(
        ChatMessageItem(
          role: 'assistant',
          text: reply,
          timestamp: DateTime.now(),
        ),
      );
      await _refreshStatusQuietly();
    } catch (e) {
      _chatMessages.add(
        ChatMessageItem(
          role: 'assistant',
          text: e.toString(),
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } finally {
      _isSendingChat = false;
      notifyListeners();
    }
  }

  void clearInitialScrubInput() {
    _initialScrubInput = null;
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_refreshStatusQuietly());
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _refreshActiveSystemProxyPac() async {
    if (!_status.running ||
        !_windowsProxy.systemProxyEnabled ||
        _status.pacUrl == null ||
        _status.pacUrl!.isEmpty) {
      return;
    }
    try {
      _windowsProxy = await _repo.setWindowsSystemProxy(
        enable: true,
        pacUrl: _status.pacUrl!,
        caCertPath: _status.caCertPath,
      );
    } catch (_) {
      // Non-fatal: keep existing proxy state until next toggle/refresh.
    }
  }

  Future<void> _refreshStatusQuietly() async {
    if (!_status.running) return;
    try {
      final snap = await _repo.refreshStatus();
      _status = snap;
      notifyListeners();
    } catch (_) {
      // Non-fatal background refresh error.
    }
  }

  static String? normalizeCustomAiHost(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.startsWith('https://')) s = s.substring(8);
    if (s.startsWith('http://')) s = s.substring(7);
    final slashIdx = s.indexOf('/');
    if (slashIdx != -1) s = s.substring(0, slashIdx);
    final portIdx = s.indexOf(':');
    if (portIdx != -1) s = s.substring(0, portIdx);
    s = s.replaceAll(RegExp(r'\.+$'), '').trim();
    if (s.isEmpty || s.length > 253) return null;
    final wildcard = s.startsWith('*.');
    final domain = wildcard ? s.substring(2) : s;
    if (!domain.contains('.') ||
        !RegExp(
          r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
        ).hasMatch(domain)) {
      return null;
    }
    return wildcard ? '*.$domain' : domain;
  }

  Future<bool> addCustomAiHost(String raw) async {
    final normalized = normalizeCustomAiHost(raw);
    if (normalized == null) {
      _errorBanner =
          'Enter a valid domain such as ai.company.com or *.llm.internal';
      notifyListeners();
      return false;
    }
    if (_customAiHosts.contains(normalized)) return true;
    _errorBanner = null;
    _customAiHosts = [..._customAiHosts, normalized];
    await _repo.saveCustomAiHosts(_customAiHosts);
    notifyListeners();
    await _reloadMitmIfRunning();
    return true;
  }

  Future<void> removeCustomAiHost(String host) async {
    if (!_customAiHosts.contains(host)) return;
    _customAiHosts = _customAiHosts.where((h) => h != host).toList();
    await _repo.saveCustomAiHosts(_customAiHosts);
    notifyListeners();
    await _reloadMitmIfRunning();
  }

  Future<void> _reloadMitmIfRunning() async {
    if (!_status.running || _isBusy) return;
    final keepProxy = _windowsProxy.systemProxyEnabled || _windowsVpnProxyPref;
    await toggleShield(false);
    _windowsVpnProxyPref = keepProxy;
    await toggleShield(true);
  }

  Future<void> shutdownForQuit() async {
    _stopPolling();
    _stopManagedTimer();
    if (_status.running || _windowsProxy.systemProxyEnabled) {
      try {
        final result = await _repo.disableShield(preserveAutoStartPref: true);
        _status = result.status;
        _autoWireStatuses = result.autoWire;
        _windowsProxy = result.windowsProxy;
      } catch (_) {
        // Best-effort clean shutdown so OS proxy settings are always restored.
      }
    }
  }

  @override
  void dispose() {
    _stopPolling();
    _stopManagedTimer();
    super.dispose();
  }
}
