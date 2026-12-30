import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/shield_models.dart';

class ManagedSyncException implements Exception {
  ManagedSyncException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ManagedEnrollResponse {
  const ManagedEnrollResponse({
    required this.enrollment,
    required this.deviceToken,
  });

  final ManagedEnrollment enrollment;
  final String deviceToken;
}

/// Communicates with the paid `Somnerd/IronWarden-Enterprise` fleet control plane.
/// Zero calls are ever made unless the user or MDM explicitly enrolls the device.
class ManagedSyncService {
  ManagedSyncService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static String normalizeServerUrl(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    return s;
  }

  Future<ManagedEnrollResponse> enroll({
    required String serverUrl,
    required String enrollmentToken,
    required String deviceAlias,
    required String userEmail,
    required String platform,
    required String osVersion,
    required String appVersion,
  }) async {
    final base = normalizeServerUrl(serverUrl);
    if (base.isEmpty) {
      throw ManagedSyncException('Enter a valid Enterprise Server URL.');
    }
    final uri = Uri.parse('$base/api/v1/managed/enroll');
    final resp = await _client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'enrollment_token': enrollmentToken.trim(),
            'device_alias': deviceAlias.trim(),
            'user_email': userEmail.trim(),
            'platform': platform,
            'os_version': osVersion,
            'app_version': appVersion,
          }),
        )
        .timeout(const Duration(seconds: 15));

    final decoded = _tryDecodeMap(resp.body);
    if (resp.statusCode != 200 || decoded['ok'] != true) {
      final err = decoded['error']?.toString() ??
          decoded['detail']?.toString() ??
          'Enrollment failed (HTTP ${resp.statusCode})';
      throw ManagedSyncException(err, statusCode: resp.statusCode);
    }

    final deviceToken = decoded['device_token']?.toString() ?? '';
    final policyJson =
        (decoded['policy'] as Map<String, dynamic>?) ?? const {};
    final enrollment = ManagedEnrollment(
      serverUrl: base,
      deviceId: decoded['device_id']?.toString() ?? '',
      orgId: decoded['org_id']?.toString() ?? '',
      orgName: decoded['org_name']?.toString() ?? '',
      licenseTier: decoded['license_tier']?.toString() ?? 'enterprise',
      policy: ManagedPolicy.fromJson(policyJson),
      deviceAlias: deviceAlias.trim(),
      userEmail: userEmail.trim(),
      lastSyncedAt: DateTime.now().toUtc().toIso8601String(),
    );

    return ManagedEnrollResponse(
      enrollment: enrollment,
      deviceToken: deviceToken,
    );
  }

  Future<ManagedPolicy> fetchPolicy({
    required String serverUrl,
    required String deviceToken,
  }) async {
    final base = normalizeServerUrl(serverUrl);
    final uri = Uri.parse('$base/api/v1/managed/policy');
    final resp = await _client.get(
      uri,
      headers: {
        'Authorization': 'Bearer $deviceToken',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 15));

    final decoded = _tryDecodeMap(resp.body);
    if (resp.statusCode != 200 || decoded['ok'] != true) {
      final err = decoded['error']?.toString() ??
          decoded['detail']?.toString() ??
          'Policy sync failed (HTTP ${resp.statusCode})';
      throw ManagedSyncException(err, statusCode: resp.statusCode);
    }

    final policyJson =
        (decoded['policy'] as Map<String, dynamic>?) ?? const {};
    return ManagedPolicy.fromJson(policyJson);
  }

  Future<ManagedHeartbeatResult> heartbeat({
    required String serverUrl,
    required String deviceToken,
    required String appVersion,
    required String platform,
    required bool shieldRunning,
    required String activePreset,
    required int policyVersion,
    required int promptsScanned,
    required int piiRedacted,
    required int injectionsBlocked,
    required bool auditChainIntact,
  }) async {
    final base = normalizeServerUrl(serverUrl);
    final uri = Uri.parse('$base/api/v1/managed/heartbeat');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $deviceToken',
          },
          body: jsonEncode({
            'app_version': appVersion,
            'platform': platform,
            'shield_running': shieldRunning,
            'active_preset': activePreset,
            'policy_version': policyVersion,
            'prompts_scanned': promptsScanned,
            'pii_redacted': piiRedacted,
            'injections_blocked': injectionsBlocked,
            'audit_chain_intact': auditChainIntact,
          }),
        )
        .timeout(const Duration(seconds: 10));

    final decoded = _tryDecodeMap(resp.body);
    if (resp.statusCode != 200) {
      final err = decoded['error']?.toString() ??
          'Heartbeat failed (HTTP ${resp.statusCode})';
      throw ManagedSyncException(err, statusCode: resp.statusCode);
    }

    return ManagedHeartbeatResult.fromJson(decoded);
  }

  /// Checks optional MDM bootstrap configuration at `~/.ironwarden/managed_bootstrap.json`.
  Future<MdmBootstrapConfig?> discoverMdmBootstrap() async {
    if (kIsWeb) return null;
    try {
      final home = Platform.isWindows
          ? (Platform.environment['USERPROFILE'] ?? '')
          : (Platform.environment['HOME'] ?? '');
      if (home.isEmpty) return null;
      final file = File(
        '$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}managed_bootstrap.json',
      );
      if (!file.existsSync()) return null;
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final cfg = MdmBootstrapConfig.fromJson(decoded);
      if (cfg.serverUrl.isEmpty || cfg.enrollmentToken.isEmpty) return null;
      return cfg;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _tryDecodeMap(String body) {
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) return parsed;
    } catch (_) {}
    return const {};
  }
}
