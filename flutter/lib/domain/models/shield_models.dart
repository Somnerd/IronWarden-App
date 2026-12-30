import 'package:flutter/foundation.dart';

@immutable
class RedactionSummaryEvent {
  const RedactionSummaryEvent({
    required this.id,
    required this.timestamp,
    required this.source,
    required this.isBlocked,
    required this.redactionCount,
    required this.categories,
    required this.ruleIds,
  });

  factory RedactionSummaryEvent.fromJson(Map<String, dynamic> json) {
    return RedactionSummaryEvent(
      id: (json['id'] as num?)?.toInt() ?? 0,
      timestamp: json['timestamp']?.toString() ?? '',
      source: json['source']?.toString() ?? 'unknown',
      isBlocked: json['is_blocked'] == true,
      redactionCount: (json['redaction_count'] as num?)?.toInt() ?? 0,
      categories: (json['categories'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      ruleIds: (json['rule_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
    );
  }

  final int id;
  final String timestamp;
  final String source;
  final bool isBlocked;
  final int redactionCount;
  final List<String> categories;
  final List<String> ruleIds;
}

@immutable
class PresetInfo {
  const PresetInfo({
    required this.id,
    required this.name,
    required this.description,
  });

  final String id;
  final String name;
  final String description;

  static const List<PresetInfo> builtIn = [
    PresetInfo(
      id: 'full_sovereign',
      name: 'Full Sovereign',
      description: 'Global PII, financial, legal, medical, GR/EU, IN, GCC & Asia.',
    ),
    PresetInfo(
      id: 'greek_eu',
      name: 'Greek & EU',
      description: 'Greek AFM/AMKA/names, EU IDs, IBANs, and core secrets.',
    ),
    PresetInfo(
      id: 'gdpr',
      name: 'GDPR',
      description: 'EU GDPR identifiers plus Greek AFM/AMKA.',
    ),
    PresetInfo(
      id: 'hipaa',
      name: 'HIPAA / Medical',
      description: 'Safe Harbor PHI: MRN, NPI, MBI, SSN, DEA, Rx, ICD, meds.',
    ),
    PresetInfo(
      id: 'pci_dss',
      name: 'PCI-DSS / Payment',
      description: 'Card PANs, CVV, expiry dates, and ABA routing numbers.',
    ),
  ];

  static String displayNameFor(String id) {
    final match = builtIn.where((p) => p.id == id);
    return match.isEmpty ? id : match.first.name;
  }
}

@immutable
class ShieldStatusSnapshot {
  const ShieldStatusSnapshot({
    required this.running,
    required this.version,
    this.listenAddr = '',
    this.port = 0,
    this.mitmRunning = false,
    this.mitmPort,
    this.pacUrl,
    this.caCertPath,
    this.activePreset = 'full_sovereign',
    this.promptsScanned = 0,
    this.piiRedacted = 0,
    this.injectionsBlocked = 0,
    this.localToken,
    this.pepperHex,
    this.recentEvents = const [],
    this.errorMessage,
    this.managed = false,
    this.managedOrgName,
    this.managedPolicyVersion,
    this.managedMode = 'unmanaged',
    this.lockedPreset,
    this.blockedAiHosts = const [],
    this.remoteAuditActive = false,
  });

  factory ShieldStatusSnapshot.fromJson(Map<String, dynamic> json) {
    final eventsRaw = json['recent_events'] as List<dynamic>? ?? const [];
    final blockedRaw = json['blocked_ai_hosts'] as List<dynamic>? ?? const [];
    return ShieldStatusSnapshot(
      running: json['running'] == true,
      version: json['version']?.toString() ?? '1.4.0',
      listenAddr: json['listen_addr']?.toString() ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      mitmRunning: json['mitm_running'] == true,
      mitmPort: (json['mitm_port'] as num?)?.toInt(),
      pacUrl: json['pac_url']?.toString(),
      caCertPath: json['ca_cert_path']?.toString(),
      activePreset:
          json['preset']?.toString() ?? json['active_preset']?.toString() ?? 'full_sovereign',
      promptsScanned: (json['prompts_scanned'] as num?)?.toInt() ?? 0,
      piiRedacted: (json['pii_entities_redacted'] as num?)?.toInt() ?? 0,
      injectionsBlocked: (json['injections_blocked'] as num?)?.toInt() ?? 0,
      localToken: json['local_token']?.toString(),
      pepperHex: json['pepper_hex']?.toString(),
      recentEvents: eventsRaw
          .whereType<Map<String, dynamic>>()
          .map(RedactionSummaryEvent.fromJson)
          .toList(growable: false),
      errorMessage: json['error']?.toString(),
      managed: json['managed'] == true,
      managedOrgName: json['managed_org_name']?.toString(),
      managedPolicyVersion: (json['managed_policy_version'] as num?)?.toInt(),
      managedMode: json['managed_mode']?.toString() ?? 'unmanaged',
      lockedPreset: _nullableNonEmpty(json['locked_preset']),
      blockedAiHosts:
          blockedRaw.map((e) => e.toString()).toList(growable: false),
      remoteAuditActive: json['remote_audit_active'] == true,
    );
  }

  final bool running;
  final String version;
  final String listenAddr;
  final int port;
  final bool mitmRunning;
  final int? mitmPort;
  final String? pacUrl;
  final String? caCertPath;
  final String activePreset;
  final int promptsScanned;
  final int piiRedacted;
  final int injectionsBlocked;
  final String? localToken;
  final String? pepperHex;
  final List<RedactionSummaryEvent> recentEvents;
  final String? errorMessage;
  final bool managed;
  final String? managedOrgName;
  final int? managedPolicyVersion;
  final String managedMode;
  final String? lockedPreset;
  final List<String> blockedAiHosts;
  final bool remoteAuditActive;
}

@immutable
class WindowsProxyState {
  const WindowsProxyState({
    required this.supported,
    required this.caTrusted,
    required this.systemProxyEnabled,
    this.pacUrl,
    this.caCertPath,
    this.detail = '',
  });

  final bool supported;
  final bool caTrusted;
  final bool systemProxyEnabled;
  final String? pacUrl;
  final String? caCertPath;
  final String detail;
}

@immutable
class ScrubOutcome {
  const ScrubOutcome({
    required this.ok,
    required this.sanitizedText,
    required this.isBlocked,
    required this.redactionCount,
    required this.tokenMap,
    this.categories = const [],
    this.errorMessage,
  });

  factory ScrubOutcome.fromJson(Map<String, dynamic> json) {
    final tokenMapRaw = json['token_map'] as Map<String, dynamic>? ?? const {};
    final redactionsRaw = json['redactions'] as List<dynamic>? ?? const [];
    final categoriesSet = <String>{};
    final explicitCats = json['categories'] as List<dynamic>?;
    if (explicitCats != null) {
      for (final c in explicitCats) {
        final s = c.toString().trim();
        if (s.isNotEmpty) categoriesSet.add(s);
      }
    }
    for (final r in redactionsRaw) {
      if (r is Map<String, dynamic>) {
        final cat = r['category']?.toString().trim() ??
            r['rule_id']?.toString().trim() ??
            '';
        if (cat.isNotEmpty) categoriesSet.add(cat);
      }
    }
    return ScrubOutcome(
      ok: json['ok'] != false,
      sanitizedText: json['sanitized_text']?.toString() ?? '',
      isBlocked: json['is_blocked'] == true,
      redactionCount:
          (json['redaction_count'] as num?)?.toInt() ?? redactionsRaw.length,
      tokenMap: tokenMapRaw.map((k, v) => MapEntry(k, v.toString())),
      categories: categoriesSet.toList(growable: false),
      errorMessage: json['error']?.toString(),
    );
  }

  final bool ok;
  final String sanitizedText;
  final bool isBlocked;
  final int redactionCount;
  final Map<String, String> tokenMap;
  final List<String> categories;
  final String? errorMessage;
}

@immutable
class AuditVerificationStatus {
  const AuditVerificationStatus({
    required this.configured,
    required this.chainIntact,
    required this.verifiedCount,
    required this.archivedCount,
    required this.gdprRedactedCount,
    required this.failures,
  });

  factory AuditVerificationStatus.fromJson(Map<String, dynamic> json) {
    return AuditVerificationStatus(
      configured: json['configured'] == true,
      chainIntact: json['chain_intact'] == true,
      verifiedCount: (json['verified_count'] as num?)?.toInt() ?? 0,
      archivedCount: (json['archived_count'] as num?)?.toInt() ?? 0,
      gdprRedactedCount: (json['gdpr_redacted_count'] as num?)?.toInt() ?? 0,
      failures: (json['failures'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
    );
  }

  final bool configured;
  final bool chainIntact;
  final int verifiedCount;
  final int archivedCount;
  final int gdprRedactedCount;
  final List<String> failures;
}

@immutable
class AutoWireStatus {
  const AutoWireStatus({
    required this.targetName,
    required this.detected,
    required this.wired,
    required this.detail,
  });

  final String targetName;
  final bool detected;
  final bool wired;
  final String detail;
}

@immutable
class ChatMessageItem {
  const ChatMessageItem({
    required this.role,
    required this.text,
    required this.timestamp,
    this.isError = false,
  });

  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime timestamp;
  final bool isError;
}

@immutable
class ChatConfig {
  const ChatConfig({
    this.targetUrl = 'https://api.openai.com/v1/chat/completions',
    this.model = 'gpt-4o-mini',
    this.upstreamApiKey = '',
  });

  final String targetUrl;
  final String model;
  final String upstreamApiKey;
}

@immutable
class ManagedPolicy {
  const ManagedPolicy({
    required this.enabled,
    this.orgId,
    this.orgName,
    this.policyVersion = 1,
    this.mode = 'hybrid_enforced',
    this.lockedPreset,
    this.extraRulesYaml,
    this.customAiHosts = const [],
    this.blockedAiHosts = const [],
    this.gatewayUrl,
    this.remoteAuditEndpoint,
    this.signatureHmacSha256,
  });

  factory ManagedPolicy.fromJson(Map<String, dynamic> json) {
    return ManagedPolicy(
      enabled: json['enabled'] != false,
      orgId: _nullableNonEmpty(json['org_id']),
      orgName: _nullableNonEmpty(json['org_name']),
      policyVersion: (json['policy_version'] as num?)?.toInt() ?? 1,
      mode: json['mode']?.toString() ?? 'hybrid_enforced',
      lockedPreset: _nullableNonEmpty(json['locked_preset']),
      extraRulesYaml: _nullableNonEmpty(json['extra_rules_yaml']),
      customAiHosts: (json['custom_ai_hosts'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      blockedAiHosts: (json['blocked_ai_hosts'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      gatewayUrl: _nullableNonEmpty(json['gateway_url']),
      remoteAuditEndpoint: _nullableNonEmpty(json['remote_audit_endpoint']),
      signatureHmacSha256: _nullableNonEmpty(json['signature_hmac_sha256']),
    );
  }

  final bool enabled;
  final String? orgId;
  final String? orgName;
  final int policyVersion;
  final String mode; // 'unmanaged' | 'hybrid_enforced' | 'server_gateway'
  final String? lockedPreset;
  final String? extraRulesYaml;
  final List<String> customAiHosts;
  final List<String> blockedAiHosts;
  final String? gatewayUrl;
  final String? remoteAuditEndpoint;
  final String? signatureHmacSha256;

  String get modeDisplayLabel {
    switch (mode) {
      case 'server_gateway':
        return 'Server Gateway';
      case 'hybrid_enforced':
        return 'Hybrid Enforced';
      default:
        return 'Unmanaged';
    }
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        if (orgId != null) 'org_id': orgId,
        if (orgName != null) 'org_name': orgName,
        'policy_version': policyVersion,
        'mode': mode,
        if (lockedPreset != null) 'locked_preset': lockedPreset,
        if (extraRulesYaml != null) 'extra_rules_yaml': extraRulesYaml,
        'custom_ai_hosts': customAiHosts,
        'blocked_ai_hosts': blockedAiHosts,
        if (gatewayUrl != null) 'gateway_url': gatewayUrl,
        if (remoteAuditEndpoint != null)
          'remote_audit_endpoint': remoteAuditEndpoint,
        if (signatureHmacSha256 != null)
          'signature_hmac_sha256': signatureHmacSha256,
      };

  /// Produces the exact JSON payload expected by Core `iw_apply_managed_policy`,
  /// merging `remote_audit_token` from secure storage when remote audit is active.
  Map<String, dynamic> toCorePolicyPayload(String? deviceToken) {
    final hasRemoteAudit =
        remoteAuditEndpoint != null && remoteAuditEndpoint!.trim().isNotEmpty;
    return {
      'enabled': enabled,
      if (orgId != null) 'org_id': orgId,
      if (orgName != null) 'org_name': orgName,
      'policy_version': policyVersion,
      'mode': mode,
      if (lockedPreset != null) 'locked_preset': lockedPreset,
      if (extraRulesYaml != null) 'extra_rules_yaml': extraRulesYaml,
      'custom_ai_hosts': customAiHosts,
      'blocked_ai_hosts': blockedAiHosts,
      if (gatewayUrl != null) 'gateway_url': gatewayUrl,
      if (hasRemoteAudit) 'remote_audit_endpoint': remoteAuditEndpoint,
      if (hasRemoteAudit && deviceToken != null && deviceToken.isNotEmpty)
        'remote_audit_token': deviceToken,
    };
  }
}

@immutable
class ManagedEnrollment {
  const ManagedEnrollment({
    required this.serverUrl,
    required this.deviceId,
    required this.orgId,
    required this.orgName,
    required this.licenseTier,
    required this.policy,
    this.deviceAlias = '',
    this.userEmail = '',
    this.lastSyncedAt,
  });

  factory ManagedEnrollment.fromJson(Map<String, dynamic> json) {
    return ManagedEnrollment(
      serverUrl: json['server_url']?.toString() ?? '',
      deviceId: json['device_id']?.toString() ?? '',
      orgId: json['org_id']?.toString() ?? '',
      orgName: json['org_name']?.toString() ?? '',
      licenseTier: json['license_tier']?.toString() ?? 'enterprise',
      policy: ManagedPolicy.fromJson(
        (json['policy'] as Map<String, dynamic>?) ?? const {},
      ),
      deviceAlias: json['device_alias']?.toString() ?? '',
      userEmail: json['user_email']?.toString() ?? '',
      lastSyncedAt: json['last_synced_at']?.toString(),
    );
  }

  final String serverUrl;
  final String deviceId;
  final String orgId;
  final String orgName;
  final String licenseTier;
  final ManagedPolicy policy;
  final String deviceAlias;
  final String userEmail;
  final String? lastSyncedAt;

  ManagedEnrollment copyWith({
    ManagedPolicy? policy,
    String? lastSyncedAt,
  }) {
    return ManagedEnrollment(
      serverUrl: serverUrl,
      deviceId: deviceId,
      orgId: orgId,
      orgName: orgName,
      licenseTier: licenseTier,
      policy: policy ?? this.policy,
      deviceAlias: deviceAlias,
      userEmail: userEmail,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'server_url': serverUrl,
        'device_id': deviceId,
        'org_id': orgId,
        'org_name': orgName,
        'license_tier': licenseTier,
        'policy': policy.toJson(),
        'device_alias': deviceAlias,
        'user_email': userEmail,
        if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt,
      };
}

@immutable
class ManagedHeartbeatResult {
  const ManagedHeartbeatResult({
    required this.ok,
    required this.latestPolicyVersion,
    required this.syncRequired,
    required this.revoked,
  });

  factory ManagedHeartbeatResult.fromJson(Map<String, dynamic> json) {
    return ManagedHeartbeatResult(
      ok: json['ok'] == true,
      latestPolicyVersion: (json['latest_policy_version'] as num?)?.toInt() ?? 0,
      syncRequired: json['sync_required'] == true,
      revoked: json['revoked'] == true,
    );
  }

  final bool ok;
  final int latestPolicyVersion;
  final bool syncRequired;
  final bool revoked;
}

@immutable
class MdmBootstrapConfig {
  const MdmBootstrapConfig({
    required this.serverUrl,
    required this.enrollmentToken,
    this.deviceAlias = '',
    this.userEmail = '',
  });

  factory MdmBootstrapConfig.fromJson(Map<String, dynamic> json) {
    return MdmBootstrapConfig(
      serverUrl: json['server_url']?.toString() ?? '',
      enrollmentToken: json['enrollment_token']?.toString() ?? '',
      deviceAlias: json['device_alias']?.toString() ?? '',
      userEmail: json['user_email']?.toString() ?? '',
    );
  }

  final String serverUrl;
  final String enrollmentToken;
  final String deviceAlias;
  final String userEmail;
}

String? _nullableNonEmpty(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

String currentOsDisplayName() {
  if (kIsWeb) return 'Web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
      return 'Windows';
    case TargetPlatform.macOS:
      return 'macOS';
    case TargetPlatform.linux:
      return 'Linux';
    case TargetPlatform.android:
      return 'Android';
    case TargetPlatform.iOS:
      return 'iOS';
    case TargetPlatform.fuchsia:
      return 'Desktop';
  }
}
