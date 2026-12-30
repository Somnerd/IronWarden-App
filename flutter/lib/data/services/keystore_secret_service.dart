import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../domain/models/shield_models.dart';

abstract class SecretVaultService {
  Future<String?> readPepperHex();
  Future<void> writePepperHex(String value);
  Future<String?> readLocalToken();
  Future<void> writeLocalToken(String value);
  Future<String?> readManagedDeviceToken();
  Future<void> writeManagedDeviceToken(String value);
  Future<void> deleteManagedDeviceToken();
  Future<ChatConfig> readChatConfig();
  Future<void> writeChatConfig(ChatConfig config);
}

/// Persists device secrets in Android Keystore, Windows Credential Manager/DPAPI,
/// macOS Keychain, or Linux Secret Service.
class KeystoreSecretVaultService implements SecretVaultService {
  KeystoreSecretVaultService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              mOptions: MacOsOptions(useDataProtectionKeyChain: false),
            );

  static const _pepperKey = 'iw_pepper_hex';
  static const _tokenKey = 'iw_local_token';
  static const _managedTokenKey = 'iw_managed_device_token';
  static const _chatConfigKey = 'iw_chat_config_json';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readPepperHex() => _storage.read(key: _pepperKey);

  @override
  Future<void> writePepperHex(String value) =>
      _storage.write(key: _pepperKey, value: value);

  @override
  Future<String?> readLocalToken() => _storage.read(key: _tokenKey);

  @override
  Future<void> writeLocalToken(String value) =>
      _storage.write(key: _tokenKey, value: value);

  @override
  Future<String?> readManagedDeviceToken() =>
      _storage.read(key: _managedTokenKey);

  @override
  Future<void> writeManagedDeviceToken(String value) =>
      _storage.write(key: _managedTokenKey, value: value);

  @override
  Future<void> deleteManagedDeviceToken() =>
      _storage.delete(key: _managedTokenKey);

  @override
  Future<ChatConfig> readChatConfig() async {
    final raw = await _storage.read(key: _chatConfigKey);
    if (raw == null || raw.isEmpty) return const ChatConfig();
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return ChatConfig(
        targetUrl: decoded['target_url']?.toString() ??
            'https://api.openai.com/v1/chat/completions',
        model: decoded['model']?.toString() ?? 'gpt-4o-mini',
        upstreamApiKey: decoded['upstream_api_key']?.toString() ?? '',
      );
    } catch (_) {
      return const ChatConfig();
    }
  }

  @override
  Future<void> writeChatConfig(ChatConfig config) => _storage.write(
        key: _chatConfigKey,
        value: jsonEncode({
          'target_url': config.targetUrl,
          'model': config.model,
          'upstream_api_key': config.upstreamApiKey,
        }),
      );
}
