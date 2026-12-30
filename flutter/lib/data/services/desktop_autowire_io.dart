import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../domain/models/shield_models.dart';
import 'desktop_autowire_service.dart';

class IoDesktopAutoWireService implements DesktopAutoWireService {
  static const _localCaCn = 'IronWarden Local Privacy Shield CA';
  static const _inetSettingsKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const _ffEnterpriseRootsPolicyKey =
      r'HKCU\Software\Policies\Mozilla\Firefox\Certificates';
  static const _runKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _runValueName = 'IronWarden';
  static const _macLaunchAgentLabel = 'dev.ironwarden.app';
  static const _ffMarkerStart = '// IRONWARDEN_MANAGED_START';
  static const _ffMarkerEnd = '// IRONWARDEN_MANAGED_END';
  static const _winProxyChannel = MethodChannel('dev.ironwarden.app/win_proxy');
  static const _defaultWinProxyDirectFlag = 1; // PROXY_TYPE_DIRECT
  static const _coreAiDomains = <String>[
    'chatgpt.com',
    'api.openai.com',
    'claude.ai',
    'api.anthropic.com',
    'gemini.google.com',
    'geminiweb-pa.clients6.google.com',
    'alkalimakersuite-pa.clients6.google.com',
    'aistudio.google.com',
    'notebooklm.google.com',
    'generativelanguage.googleapis.com',
    'openrouter.ai',
    'copilot.microsoft.com',
    'perplexity.ai',
    'api.mistral.ai',
    'chat.deepseek.com',
    'api.deepseek.com',
    'grok.com',
    'api.x.ai',
  ];

  static final RegExp _loopbackPacRegex = RegExp(
    r'^http://127\.0\.0\.1:\d+/proxy\.pac(\?.*)?$',
    caseSensitive: false,
  );
  static final RegExp _ffEnterpriseRootsFalseRegex = RegExp(
    r'user_pref\(\s*"security\.enterprise_roots\.enabled"\s*,\s*false\s*\)\s*;',
  );
  static final RegExp _ffProxyTypeOverrideRegex = RegExp(
    r'user_pref\(\s*"network\.proxy\.type"\s*,\s*([0-4])\s*\)\s*;',
  );

  /// Matches `http://127.0.0.1:<port>/proxy.pac` with or without `?v=...` query params.
  static bool isIronWardenLoopbackPacUrl(String? raw) {
    if (raw == null || raw.isEmpty) return false;
    return _loopbackPacRegex.hasMatch(raw.trim());
  }

  /// Strips any existing query string from [pacUrl] and appends `?v=<versionToken>`.
  static String buildCacheBustedPacUrl(String pacUrl, {int? versionToken}) {
    final qIdx = pacUrl.indexOf('?');
    final base = qIdx == -1 ? pacUrl : pacUrl.substring(0, qIdx);
    final token = versionToken ?? DateTime.now().millisecondsSinceEpoch;
    return '$base?v=$token';
  }

  @override
  bool get isSupported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  bool get isWindowsSystemProxySupported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  String get osDisplayName {
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Desktop';
  }

  String _homeDir() {
    if (Platform.isWindows) {
      return Platform.environment['USERPROFILE'] ?? '';
    }
    return Platform.environment['HOME'] ?? '';
  }

  File _activeEnvFile(String home) =>
      File('$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}active_env.json');

  File _activeEnvShFile(String home) =>
      File('$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}active_env.sh');

  File _activeEnvPs1File(String home) =>
      File('$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}active_env.ps1');

  File _winProxyBackupFile(String home) => File(
      '$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}win_proxy_backup.json');

  File _macProxyBackupFile(String home) => File(
      '$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}macos_proxy_backup.json');

  File _linuxProxyBackupFile(String home) => File(
      '$home${Platform.pathSeparator}.ironwarden${Platform.pathSeparator}linux_proxy_backup.json');

  File _continueConfigFile(String home) =>
      File('$home${Platform.pathSeparator}.continue${Platform.pathSeparator}config.json');

  Directory _claudeDesktopDir(String home) {
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '';
      return Directory('$appData${sep}Claude');
    }
    if (Platform.isMacOS) {
      return Directory('$home${sep}Library${sep}Application Support${sep}Claude');
    }
    return Directory('$home$sep.config${sep}Claude');
  }

  @override
  Future<List<AutoWireStatus>> applyOnToggle({
    required int port,
    required String localToken,
  }) async {
    if (!isSupported) return const [];
    final home = _homeDir();
    if (home.isEmpty) return const [];

    final statuses = <AutoWireStatus>[];
    final envFile = _activeEnvFile(home);
    await envFile.parent.create(recursive: true);
    await envFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'openai_base_url': 'http://127.0.0.1:$port/v1',
        'anthropic_base_url': 'http://127.0.0.1:$port',
        'bearer_token': localToken,
        'port': port,
      }),
    );
    final shToken = localToken.replaceAll("'", r"'\''");
    await _activeEnvShFile(home).writeAsString(
      [
        "export OPENAI_BASE_URL='http://127.0.0.1:$port/v1'",
        "export OPENAI_API_KEY='$shToken'",
        "export ANTHROPIC_BASE_URL='http://127.0.0.1:$port'",
        "export ANTHROPIC_API_KEY='$shToken'",
        '',
      ].join('\n'),
    );
    final psToken = localToken.replaceAll("'", "''");
    await _activeEnvPs1File(home).writeAsString(
      [
        "\$env:OPENAI_BASE_URL = 'http://127.0.0.1:$port/v1'",
        "\$env:OPENAI_API_KEY = '$psToken'",
        "\$env:ANTHROPIC_BASE_URL = 'http://127.0.0.1:$port'",
        "\$env:ANTHROPIC_API_KEY = '$psToken'",
        '',
      ].join('\n'),
    );
    statuses.add(
      AutoWireStatus(
        targetName: 'IronWarden Local Endpoint',
        detected: true,
        wired: true,
        detail:
            'http://127.0.0.1:$port/v1 saved to ~/.ironwarden/active_env.{json,sh,ps1}',
      ),
    );

    final continueFile = _continueConfigFile(home);
    if (continueFile.existsSync()) {
      final backupFile = File('${continueFile.path}.ironwarden.bak');
      try {
        final raw = await continueFile.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        if (!backupFile.existsSync()) {
          await backupFile.writeAsString(raw);
        }
        final models = decoded['models'];
        var updated = false;
        if (models is List) {
          for (final entry in models) {
            if (entry is Map<String, dynamic>) {
              entry['apiBase'] = 'http://127.0.0.1:$port/v1';
              updated = true;
            }
          }
        }
        if (updated) {
          await continueFile.writeAsString(
            const JsonEncoder.withIndent('  ').convert(decoded),
          );
        }
        statuses.add(
          AutoWireStatus(
            targetName: 'Continue.dev',
            detected: true,
            wired: updated,
            detail: updated
                ? 'Wired to 127.0.0.1:$port (backup saved)'
                : 'Detected config.json (no model entries updated)',
          ),
        );
      } catch (e) {
        statuses.add(
          AutoWireStatus(
            targetName: 'Continue.dev',
            detected: true,
            wired: false,
            detail: 'Skipped auto-wire: $e',
          ),
        );
      }
    } else {
      statuses.add(
        const AutoWireStatus(
          targetName: 'Continue.dev',
          detected: false,
          wired: false,
          detail: 'Not detected on this device',
        ),
      );
    }

    final claudeDir = _claudeDesktopDir(home);
    final claudeDetected = claudeDir.existsSync();
    statuses.add(
      AutoWireStatus(
        targetName: 'Claude Desktop',
        detected: claudeDetected,
        wired: false,
        detail: claudeDetected
            ? 'Detected — point MCP/base URL to 127.0.0.1:$port'
            : 'Not detected on this device',
      ),
    );

    return statuses;
  }

  @override
  Future<List<AutoWireStatus>> restoreOnToggleOff() async {
    if (!isSupported) return const [];
    final home = _homeDir();
    if (home.isEmpty) return const [];

    final statuses = <AutoWireStatus>[];
    final envFile = _activeEnvFile(home);
    if (envFile.existsSync()) {
      await envFile.delete();
    }
    final envShFile = _activeEnvShFile(home);
    if (envShFile.existsSync()) {
      await envShFile.delete();
    }
    final envPs1File = _activeEnvPs1File(home);
    if (envPs1File.existsSync()) {
      await envPs1File.delete();
    }

    final continueFile = _continueConfigFile(home);
    final backupFile = File('${continueFile.path}.ironwarden.bak');
    if (backupFile.existsSync()) {
      await backupFile.copy(continueFile.path);
      await backupFile.delete();
      statuses.add(
        const AutoWireStatus(
          targetName: 'Continue.dev',
          detected: true,
          wired: false,
          detail: 'Restored original config from backup',
        ),
      );
    }

    if (Platform.isWindows) {
      await _restoreWindowsPacProxy(home);
    } else if (Platform.isMacOS) {
      await _restoreMacOsPacProxy(home);
    } else if (Platform.isLinux) {
      await _restoreLinuxPacProxy(home);
    }

    return statuses;
  }

  File _macLaunchAgentFile(String home) =>
      File('$home/Library/LaunchAgents/$_macLaunchAgentLabel.plist');

  File _linuxAutostartFile(String home) =>
      File('$home/.config/autostart/ironwarden.desktop');

  @override
  Future<void> healStaleLoopbackProxyIfStopped() async {
    if (!isSupported) return;
    final home = _homeDir();
    if (home.isEmpty) return;
    try {
      if (Platform.isWindows) {
        final current = await _readCurrentAutoConfigUrl();
        if (isIronWardenLoopbackPacUrl(current)) {
          await _restoreWindowsPacProxy(home);
        }
      } else if (Platform.isMacOS) {
        var stale = false;
        final services = await _listMacNetworkServices();
        for (final svc in services) {
          final cur = await _readMacServiceAutoProxy(svc);
          if (cur.enabled && isIronWardenLoopbackPacUrl(cur.url)) {
            stale = true;
            break;
          }
        }
        if (stale) {
          await _restoreMacOsPacProxy(home);
        }
      } else if (Platform.isLinux) {
        final cur = await _readLinuxGsettingsProxy();
        if (cur.mode == 'auto' && isIronWardenLoopbackPacUrl(cur.url)) {
          await _restoreLinuxPacProxy(home);
        }
      }
    } catch (_) {
      // Best-effort self-heal on startup.
    }
  }

  @override
  Future<bool> isLaunchAtLoginEnabled() async {
    if (!isSupported) return false;
    final home = _homeDir();
    try {
      if (Platform.isWindows) {
        final res = await Process.run(
          'reg',
          ['query', _runKey, '/v', _runValueName],
          runInShell: false,
        );
        return res.exitCode == 0;
      }
      if (Platform.isMacOS && home.isNotEmpty) {
        return _macLaunchAgentFile(home).existsSync();
      }
      if (Platform.isLinux && home.isNotEmpty) {
        return _linuxAutostartFile(home).existsSync();
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<bool> setLaunchAtLogin(bool enable) async {
    if (!isSupported) return false;
    final home = _homeDir();
    final exe = Platform.resolvedExecutable;
    try {
      if (Platform.isWindows) {
        if (enable) {
          final res = await Process.run(
            'reg',
            [
              'add',
              _runKey,
              '/v',
              _runValueName,
              '/t',
              'REG_SZ',
              '/d',
              '"$exe" --minimized',
              '/f',
            ],
            runInShell: false,
          );
          return res.exitCode == 0;
        } else {
          await Process.run(
            'reg',
            ['delete', _runKey, '/v', _runValueName, '/f'],
            runInShell: false,
          );
          return false;
        }
      }
      if (Platform.isMacOS && home.isNotEmpty) {
        final plist = _macLaunchAgentFile(home);
        if (enable) {
          await plist.parent.create(recursive: true);
          await plist.writeAsString('''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$_macLaunchAgentLabel</string>
  <key>ProgramArguments</key>
  <array>
    <string>$exe</string>
    <string>--minimized</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
''');
          return true;
        } else {
          if (plist.existsSync()) await plist.delete();
          return false;
        }
      }
      if (Platform.isLinux && home.isNotEmpty) {
        final desktop = _linuxAutostartFile(home);
        if (enable) {
          await desktop.parent.create(recursive: true);
          await desktop.writeAsString('''[Desktop Entry]
Type=Application
Name=IronWarden
Comment=On-Device AI Privacy Shield
Exec="$exe" --minimized
Terminal=false
Hidden=false
X-GNOME-Autostart-enabled=true
''');
          return true;
        } else {
          if (desktop.existsSync()) await desktop.delete();
          return false;
        }
      }
    } catch (_) {}
    return isLaunchAtLoginEnabled();
  }

  List<Directory> _firefoxProfilesRoots() {
    final sep = Platform.pathSeparator;
    final roots = <Directory>[];
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '';
      if (appData.isNotEmpty) {
        roots.add(Directory('$appData${sep}Mozilla${sep}Firefox${sep}Profiles'));
      }
      // Microsoft Store (MSIX) Firefox stores its virtualized profile under LocalCache.
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
      if (localAppData.isNotEmpty) {
        final pkgsDir = Directory('$localAppData${sep}Packages');
        if (pkgsDir.existsSync()) {
          try {
            for (final entity in pkgsDir.listSync()) {
              if (entity is! Directory) continue;
              final name = entity.path
                  .split(sep)
                  .where((segment) => segment.isNotEmpty)
                  .lastOrNull;
              if (name != null &&
                  name.toLowerCase().startsWith('mozilla.firefox')) {
                roots.add(
                  Directory(
                    '${entity.path}${sep}LocalCache${sep}Roaming${sep}Mozilla${sep}Firefox${sep}Profiles',
                  ),
                );
              }
            }
          } catch (_) {}
        }
      }
      return roots;
    }
    final home = _homeDir();
    if (home.isEmpty) return roots;
    if (Platform.isMacOS) {
      roots.add(Directory('$home/Library/Application Support/Firefox/Profiles'));
    } else if (Platform.isLinux) {
      roots.add(Directory('$home/.mozilla/firefox'));
      roots.add(Directory('$home/snap/firefox/common/.mozilla/firefox'));
      roots.add(
        Directory('$home/.var/app/org.mozilla.firefox/.mozilla/firefox'),
      );
    }
    return roots;
  }

  /// Discovers real Firefox profile directories across classic, MSIX, Snap, and Flatpak roots,
  /// skipping sibling metadata folders such as `Crash Reports` or `Pending Pings`.
  static List<Directory> discoverFirefoxProfileDirsFromRoots(
    Iterable<Directory> roots, {
    bool requireProfileMarker = true,
  }) {
    final sep = Platform.pathSeparator;
    final seen = <String>{};
    final dirs = <Directory>[];
    for (final root in roots) {
      if (!root.existsSync()) continue;
      List<FileSystemEntity> entries;
      try {
        entries = root.listSync();
      } catch (_) {
        continue;
      }
      for (final entity in entries) {
        if (entity is! Directory) continue;
        final normalizedPath = entity.path.toLowerCase();
        if (!seen.add(normalizedPath)) continue;
        final name = entity.path
            .split(sep)
            .where((segment) => segment.isNotEmpty)
            .lastOrNull
            ?.toLowerCase();
        final hasMarker = File('${entity.path}${sep}prefs.js').existsSync() ||
            File('${entity.path}${sep}times.json').existsSync() ||
            File('${entity.path}${sep}cert9.db').existsSync() ||
            (name != null &&
                (name.endsWith('.default') ||
                    name.endsWith('.default-release')));
        if (requireProfileMarker && !hasMarker) continue;
        dirs.add(entity);
      }
    }
    return dirs;
  }

  List<Directory> _listFirefoxProfileDirs() =>
      discoverFirefoxProfileDirsFromRoots(_firefoxProfilesRoots());

  /// Idempotently writes persistent Firefox Root CA trust and zero-delay PAC
  /// reload preferences into `user.js` for each profile, skipping rewrites when
  /// the file contents are already identical.
  static Future<int> writePersistentFirefoxUserJs(
    Iterable<Directory> profileDirs,
  ) async {
    var updatedCount = 0;
    final block = [
      _ffMarkerStart,
      'user_pref("security.enterprise_roots.enabled", true);',
      'user_pref("network.proxy.type", 5);',
      'user_pref("network.proxy.reload_pac_delay", 0);',
      _ffMarkerEnd,
    ].join('\n');

    final markerRegex = RegExp(
      '$_ffMarkerStart[\\s\\S]*?$_ffMarkerEnd\\r?\\n?',
      multiLine: true,
    );

    for (final entity in profileDirs) {
      final userJs = File('${entity.path}${Platform.pathSeparator}user.js');
      try {
        final currentRaw =
            userJs.existsSync() ? await userJs.readAsString() : '';
        final stripped = currentRaw.replaceAll(markerRegex, '').trimRight();
        final desired = stripped.isEmpty ? '$block\n' : '$stripped\n\n$block\n';
        if (userJs.existsSync() && currentRaw == desired) {
          continue;
        }
        await userJs.writeAsString(desired);
        updatedCount++;
      } catch (_) {}
    }
    return updatedCount;
  }

  /// Returns `true` only when a running Firefox profile needs a one-time
  /// restart to pick up OS root trust or system PAC routing.
  static bool firefoxNeedsOneTimeRestart(
    Iterable<Directory> profileDirs, {
    required bool isLinux,
  }) {
    if (profileDirs.isEmpty) return false;
    final sep = Platform.pathSeparator;
    for (final profile in profileDirs) {
      if (isLinux && !File('${profile.path}${sep}cert9.db').existsSync()) {
        return true;
      }
      final prefsFile = File('${profile.path}${sep}prefs.js');
      if (!prefsFile.existsSync()) continue;
      try {
        final content = prefsFile.readAsStringSync();
        if (_ffEnterpriseRootsFalseRegex.hasMatch(content) ||
            _ffProxyTypeOverrideRegex.hasMatch(content)) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Persists Mozilla Firefox trust (`security.enterprise_roots.enabled = true`),
  /// system proxy mode (`network.proxy.type = 5`), and instant PAC reloads
  /// (`network.proxy.reload_pac_delay = 0`) so Firefox never needs to be
  /// restarted on subsequent shield toggles.
  Future<int> _ensureFirefoxEnterpriseRootsPersisted() async {
    final profileDirs = _listFirefoxProfileDirs();
    final updated = await writePersistentFirefoxUserJs(profileDirs);
    if (Platform.isWindows) {
      try {
        await Process.run(
          'reg',
          [
            'add',
            _ffEnterpriseRootsPolicyKey,
            '/v',
            'ImportEnterpriseRoots',
            '/t',
            'REG_DWORD',
            '/d',
            '1',
            '/f',
          ],
          runInShell: false,
        );
      } catch (_) {}
    }
    return updated;
  }

  String _linuxNssDbDir() => '${_homeDir()}/.pki/nssdb';

  Future<({String mode, String url})> _readLinuxGsettingsProxy() async {
    try {
      final modeRes = await Process.run(
        'gsettings',
        ['get', 'org.gnome.system.proxy', 'mode'],
        runInShell: false,
      );
      final urlRes = await Process.run(
        'gsettings',
        ['get', 'org.gnome.system.proxy', 'autoconfig-url'],
        runInShell: false,
      );
      if (modeRes.exitCode != 0) return (mode: 'none', url: '');
      final mode = modeRes.stdout.toString().trim().replaceAll("'", '');
      final url = urlRes.stdout.toString().trim().replaceAll("'", '');
      return (mode: mode, url: url);
    } catch (_) {
      return (mode: 'none', url: '');
    }
  }

  Future<void> _restoreLinuxPacProxy(String home) async {
    final backupFile = _linuxProxyBackupFile(home);
    if (backupFile.existsSync()) {
      try {
        final decoded =
            jsonDecode(await backupFile.readAsString()) as Map<String, dynamic>;
        final prevMode = decoded['mode']?.toString() ?? 'none';
        final prevUrl = decoded['url']?.toString() ?? '';
        await Process.run(
          'gsettings',
          ['set', 'org.gnome.system.proxy', 'autoconfig-url', prevUrl],
          runInShell: false,
        );
        await Process.run(
          'gsettings',
          ['set', 'org.gnome.system.proxy', 'mode', prevMode],
          runInShell: false,
        );
        await backupFile.delete();
        return;
      } catch (_) {}
    }
    final cur = await _readLinuxGsettingsProxy();
    if (cur.mode == 'auto' && isIronWardenLoopbackPacUrl(cur.url)) {
      try {
        await Process.run(
          'gsettings',
          ['set', 'org.gnome.system.proxy', 'mode', 'none'],
          runInShell: false,
        );
      } catch (_) {}
    }
  }

  String _macLoginKeychainPath() =>
      '${_homeDir()}/Library/Keychains/login.keychain-db';

  Future<List<String>> _listMacNetworkServices() async {
    if (!Platform.isMacOS) return const [];
    try {
      final res = await Process.run(
        'networksetup',
        ['-listallnetworkservices'],
        runInShell: false,
      );
      if (res.exitCode != 0) return const [];
      return res.stdout
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) =>
              l.isNotEmpty &&
              !l.startsWith('An asterisk') &&
              !l.startsWith('*'))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<({String url, bool enabled})> _readMacServiceAutoProxy(
    String service,
  ) async {
    try {
      final res = await Process.run(
        'networksetup',
        ['-getautoproxyurl', service],
        runInShell: false,
      );
      if (res.exitCode != 0) return (url: '', enabled: false);
      final out = res.stdout.toString();
      final urlMatch = RegExp(r'^URL:\s*(.*)$', multiLine: true).firstMatch(out);
      final enMatch =
          RegExp(r'^Enabled:\s*(Yes|No)$', multiLine: true).firstMatch(out);
      final rawUrl = (urlMatch?.group(1) ?? '').trim();
      return (
        url: rawUrl == '(null)' ? '' : rawUrl,
        enabled: enMatch?.group(1)?.toLowerCase() == 'yes',
      );
    } catch (_) {
      return (url: '', enabled: false);
    }
  }

  Future<void> _restoreMacOsPacProxy(String home) async {
    final backupFile = _macProxyBackupFile(home);
    if (backupFile.existsSync()) {
      try {
        final decoded =
            jsonDecode(await backupFile.readAsString()) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final service = entry.key;
          final state = entry.value as Map<String, dynamic>;
          final prevUrl = state['url']?.toString() ?? '';
          final prevEnabled = state['enabled'] == true;
          if (prevEnabled && prevUrl.isNotEmpty) {
            await Process.run(
              'networksetup',
              ['-setautoproxyurl', service, prevUrl],
              runInShell: false,
            );
            await Process.run(
              'networksetup',
              ['-setautoproxystate', service, 'on'],
              runInShell: false,
            );
          } else {
            await Process.run(
              'networksetup',
              ['-setautoproxystate', service, 'off'],
              runInShell: false,
            );
          }
        }
        await backupFile.delete();
        return;
      } catch (_) {}
    }

    // Fallback: disable any active IronWarden loopback PAC on macOS services.
    final services = await _listMacNetworkServices();
    for (final svc in services) {
      final cur = await _readMacServiceAutoProxy(svc);
      if (cur.enabled && isIronWardenLoopbackPacUrl(cur.url)) {
        await Process.run(
          'networksetup',
          ['-setautoproxystate', svc, 'off'],
          runInShell: false,
        );
      }
    }
  }

  Future<bool> _checkCaTrusted() async {
    if (Platform.isWindows) {
      try {
        final res = await Process.run(
          'certutil',
          ['-user', '-verifystore', 'Root', _localCaCn],
          runInShell: false,
        );
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isMacOS) {
      try {
        final userRes = await Process.run(
          'security',
          ['find-certificate', '-c', _localCaCn, _macLoginKeychainPath()],
          runInShell: false,
        );
        if (userRes.exitCode == 0) return true;
        final sysRes = await Process.run(
          'security',
          ['find-certificate', '-c', _localCaCn, '/Library/Keychains/System.keychain'],
          runInShell: false,
        );
        return sysRes.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isLinux) {
      try {
        final nssDir = _linuxNssDbDir();
        if (Directory(nssDir).existsSync()) {
          final res = await Process.run(
            'certutil',
            ['-d', 'sql:$nssDir', '-L', '-n', _localCaCn],
            runInShell: false,
          );
          if (res.exitCode == 0) return true;
        }
        for (final prof in _listFirefoxProfileDirs()) {
          if (File('${prof.path}/cert9.db').existsSync()) {
            final res = await Process.run(
              'certutil',
              ['-d', 'sql:${prof.path}', '-L', '-n', _localCaCn],
              runInShell: false,
            );
            if (res.exitCode == 0) return true;
          }
        }
        return false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  Future<({int? flags, String? autoConfigUrl})> _queryWindowsPacState() async {
    if (!Platform.isWindows) return (flags: null, autoConfigUrl: null);
    try {
      final res =
          await _winProxyChannel.invokeMapMethod<dynamic, dynamic>('queryPacState');
      if (res != null) {
        final flags = (res['flags'] as num?)?.toInt();
        final rawUrl = res['auto_config_url']?.toString().trim();
        return (
          flags: flags,
          autoConfigUrl: (rawUrl == null || rawUrl.isEmpty) ? null : rawUrl,
        );
      }
    } on MissingPluginException {
      // Fall through to reg CLI fallback (e.g. headless unit tests).
    } on PlatformException {
      // Fall through to reg CLI fallback.
    } catch (_) {}
    final regUrl = await _readCurrentAutoConfigUrlViaReg();
    return (flags: null, autoConfigUrl: regUrl);
  }

  Future<String?> _readCurrentAutoConfigUrlViaReg() async {
    if (!Platform.isWindows) return null;
    try {
      final res = await Process.run(
        'reg',
        ['query', _inetSettingsKey, '/v', 'AutoConfigURL'],
        runInShell: false,
      );
      if (res.exitCode != 0) return null;
      final out = res.stdout.toString();
      final match =
          RegExp(r'AutoConfigURL\s+REG_SZ\s+(.+)').firstMatch(out);
      return match?.group(1)?.trim();
    } catch (_) {
      return null;
    }
  }

  Future<String?> _readCurrentAutoConfigUrl() async {
    final state = await _queryWindowsPacState();
    return state.autoConfigUrl;
  }

  Future<void> _evictStaleAiSockets() async {
    if (!Platform.isWindows) return;
    try {
      final ipv4s = <String>{};
      await Future.wait(
        _coreAiDomains.map((domain) async {
          try {
            final addrs = await InternetAddress.lookup(domain)
                .timeout(const Duration(milliseconds: 1200));
            for (final addr in addrs) {
              if (addr.type == InternetAddressType.IPv4) {
                ipv4s.add(addr.address);
              }
            }
          } catch (_) {}
        }),
      );
      if (ipv4s.isEmpty) return;
      await _winProxyChannel.invokeMapMethod<dynamic, dynamic>(
        'evictDirectAiSockets',
        {'ipv4_list': ipv4s.toList(growable: false)},
      );
    } on MissingPluginException {
      // Native channel unavailable.
    } catch (_) {
      // Best-effort stale socket eviction.
    }
  }

  Future<void> _notifyWinInetProxyChange() async {
    if (!Platform.isWindows) return;
    try {
      await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'Add-Type -TypeDefinition "using System; using System.Runtime.InteropServices; public class WinInet { [DllImport(\"wininet.dll\", SetLastError=true)] public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength); }"; [WinInet]::InternetSetOption([IntPtr]::Zero, 95, [IntPtr]::Zero, 0) | Out-Null; [WinInet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0) | Out-Null; [WinInet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0) | Out-Null',
        ],
        runInShell: false,
      );
    } catch (_) {
      // Best-effort instant refresh for Chrome/Edge.
    }
  }

  Future<void> _enableWindowsPacProxy(String home, String pacUrl) async {
    final currentState = await _queryWindowsPacState();
    final backupFile = _winProxyBackupFile(home);
    final isOurs = isIronWardenLoopbackPacUrl(currentState.autoConfigUrl);
    if (!backupFile.existsSync()) {
      await backupFile.parent.create(recursive: true);
      await backupFile.writeAsString(
        jsonEncode({
          'previous_auto_config_url':
              isOurs ? '' : (currentState.autoConfigUrl ?? ''),
          'previous_flags':
              currentState.flags ?? _defaultWinProxyDirectFlag,
        }),
      );
    }

    var appliedViaChannel = false;
    try {
      final res = await _winProxyChannel.invokeMapMethod<dynamic, dynamic>(
        'enablePacProxy',
        {'pac_url': pacUrl},
      );
      appliedViaChannel = res != null && res['ok'] == true;
    } on MissingPluginException {
      appliedViaChannel = false;
    } on PlatformException {
      appliedViaChannel = false;
    } catch (_) {
      appliedViaChannel = false;
    }

    if (!appliedViaChannel) {
      await Process.run(
        'reg',
        [
          'add',
          _inetSettingsKey,
          '/v',
          'AutoConfigURL',
          '/t',
          'REG_SZ',
          '/d',
          pacUrl,
          '/f',
        ],
        runInShell: false,
      );
      await _notifyWinInetProxyChange();
    }

    unawaited(_evictStaleAiSockets());
  }

  Future<void> _restoreWindowsPacProxy(String home) async {
    final backupFile = _winProxyBackupFile(home);
    final currentState = await _queryWindowsPacState();
    final isOurs = isIronWardenLoopbackPacUrl(currentState.autoConfigUrl);

    var hasBackup = false;
    var priorUrl = '';
    var priorFlags = currentState.flags ?? _defaultWinProxyDirectFlag;

    if (backupFile.existsSync()) {
      hasBackup = true;
      try {
        final decoded =
            jsonDecode(await backupFile.readAsString()) as Map<String, dynamic>;
        final rawPrior = decoded['previous_auto_config_url']?.toString() ?? '';
        priorUrl = isIronWardenLoopbackPacUrl(rawPrior) ? '' : rawPrior;
        final rawFlags = decoded['previous_flags'];
        if (rawFlags is num) {
          priorFlags = rawFlags.toInt();
        }
      } catch (_) {}
    }

    if (!hasBackup && !isOurs) {
      return;
    }

    var restoredViaChannel = false;
    try {
      final res = await _winProxyChannel.invokeMapMethod<dynamic, dynamic>(
        'disablePacProxy',
        {
          'previous_flags': priorFlags,
          'previous_pac_url': priorUrl,
        },
      );
      restoredViaChannel = res != null && res['ok'] == true;
    } on MissingPluginException {
      restoredViaChannel = false;
    } on PlatformException {
      restoredViaChannel = false;
    } catch (_) {
      restoredViaChannel = false;
    }

    if (!restoredViaChannel) {
      if (priorUrl.isNotEmpty) {
        await Process.run(
          'reg',
          [
            'add',
            _inetSettingsKey,
            '/v',
            'AutoConfigURL',
            '/t',
            'REG_SZ',
            '/d',
            priorUrl,
            '/f',
          ],
          runInShell: false,
        );
      } else {
        await Process.run(
          'reg',
          ['delete', _inetSettingsKey, '/v', 'AutoConfigURL', '/f'],
          runInShell: false,
        );
      }
      await _notifyWinInetProxyChange();
    }

    if (hasBackup && backupFile.existsSync()) {
      try {
        await backupFile.delete();
      } catch (_) {}
    }
  }

  @override
  Future<WindowsProxyState> inspectWindowsProxy({
    String? pacUrl,
    String? caCertPath,
  }) async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      return const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );
    }
    final caTrusted = await _checkCaTrusted();
    String? currentPac;
    var enabled = false;

    if (Platform.isWindows) {
      currentPac = await _readCurrentAutoConfigUrl();
      enabled = isIronWardenLoopbackPacUrl(currentPac);
    } else if (Platform.isMacOS) {
      final services = await _listMacNetworkServices();
      for (final svc in services) {
        final cur = await _readMacServiceAutoProxy(svc);
        if (cur.enabled && isIronWardenLoopbackPacUrl(cur.url)) {
          enabled = true;
          currentPac = cur.url;
          break;
        }
      }
    } else if (Platform.isLinux) {
      final cur = await _readLinuxGsettingsProxy();
      if (cur.mode == 'auto' && isIronWardenLoopbackPacUrl(cur.url)) {
        enabled = true;
        currentPac = cur.url;
      }
    }

    final osLabel = Platform.isMacOS
        ? 'macOS'
        : (Platform.isLinux ? 'Linux' : 'Windows');
    final ffNeedsRestart = firefoxNeedsOneTimeRestart(
      _listFirefoxProfileDirs(),
      isLinux: Platform.isLinux,
    );
    return WindowsProxyState(
      supported: true,
      caTrusted: caTrusted,
      systemProxyEnabled: enabled,
      pacUrl: pacUrl ?? currentPac,
      caCertPath: caCertPath,
      detail: enabled
          ? (ffNeedsRestart
              ? 'Selective AI proxy active ($currentPac) — non-AI sites bypass directly. Firefox configured — restart Firefox once to apply Root CA & PAC.'
              : 'Selective AI proxy active ($currentPac) — zero-restart protection live; non-AI sites bypass directly.')
          : (caTrusted
              ? 'Local Root CA trusted. Flip $osLabel AI Proxy ON to route browser AI sites.'
              : 'Install the per-device Local Root CA once to enable transparent $osLabel AI proxy.'),
    );
  }

  @override
  Future<WindowsProxyState> installLocalCaCert(
    String caCertPath, {
    String? pacUrl,
  }) async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      return const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );
    }
    try {
      if (Platform.isLinux) {
        final nssDir = Directory(_linuxNssDbDir());
        if (!nssDir.existsSync()) {
          await nssDir.create(recursive: true);
        }
        var installedAny = false;
        String lastErr = '';
        final chromeRes = await Process.run(
          'certutil',
          [
            '-d',
            'sql:${nssDir.path}',
            '-A',
            '-t',
            'C,,',
            '-n',
            _localCaCn,
            '-i',
            caCertPath,
          ],
          runInShell: false,
        );
        if (chromeRes.exitCode == 0) {
          installedAny = true;
        } else {
          lastErr = chromeRes.stderr.toString().trim();
        }
        for (final prof in _listFirefoxProfileDirs()) {
          if (!File('${prof.path}/cert9.db').existsSync()) continue;
          final ffRes = await Process.run(
            'certutil',
            [
              '-d',
              'sql:${prof.path}',
              '-A',
              '-t',
              'C,,',
              '-n',
              _localCaCn,
              '-i',
              caCertPath,
            ],
            runInShell: false,
          );
          if (ffRes.exitCode == 0) installedAny = true;
        }
        await _ensureFirefoxEnterpriseRootsPersisted();
        final state = await inspectWindowsProxy(
          pacUrl: pacUrl,
          caCertPath: caCertPath,
        );
        if (!installedAny && !state.caTrusted) {
          return WindowsProxyState(
            supported: true,
            caTrusted: false,
            systemProxyEnabled: state.systemProxyEnabled,
            pacUrl: state.pacUrl,
            caCertPath: caCertPath,
            detail:
                'Install libnss3-tools (certutil) or import $caCertPath in browser Certificates ($lastErr).',
          );
        }
        return state;
      }

      final res = Platform.isMacOS
          ? await Process.run(
              'security',
              [
                'add-trusted-cert',
                '-r',
                'trustRoot',
                '-k',
                _macLoginKeychainPath(),
                caCertPath,
              ],
              runInShell: false,
            )
          : await Process.run(
              'certutil',
              ['-user', '-addstore', 'Root', caCertPath],
              runInShell: false,
            );
      await _ensureFirefoxEnterpriseRootsPersisted();
      final state = await inspectWindowsProxy(
        pacUrl: pacUrl,
        caCertPath: caCertPath,
      );
      if (res.exitCode != 0 && !state.caTrusted) {
        return WindowsProxyState(
          supported: true,
          caTrusted: false,
          systemProxyEnabled: state.systemProxyEnabled,
          pacUrl: state.pacUrl,
          caCertPath: caCertPath,
          detail: 'Certificate install cancelled or failed (${res.stderr}).',
        );
      }
      return state;
    } catch (e) {
      return WindowsProxyState(
        supported: true,
        caTrusted: false,
        systemProxyEnabled: false,
        pacUrl: pacUrl,
        caCertPath: caCertPath,
        detail: 'Failed to install Local Root CA: $e',
      );
    }
  }

  @override
  Future<WindowsProxyState> setWindowsSystemProxy({
    required bool enable,
    required String pacUrl,
    String? caCertPath,
  }) async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      return const WindowsProxyState(
        supported: false,
        caTrusted: false,
        systemProxyEnabled: false,
      );
    }
    final home = _homeDir();
    if (!enable) {
      if (Platform.isWindows) {
        await _restoreWindowsPacProxy(home);
      } else if (Platform.isMacOS) {
        await _restoreMacOsPacProxy(home);
      } else if (Platform.isLinux) {
        await _restoreLinuxPacProxy(home);
      }
      return inspectWindowsProxy(pacUrl: pacUrl, caCertPath: caCertPath);
    }

    final caTrusted = await _checkCaTrusted();
    if (!caTrusted) {
      return WindowsProxyState(
        supported: true,
        caTrusted: false,
        systemProxyEnabled: false,
        pacUrl: pacUrl,
        caCertPath: caCertPath,
        detail:
            'Install the per-device Local Root CA first so browsers trust the local proxy.',
      );
    }

    final effectivePacUrl = buildCacheBustedPacUrl(pacUrl);

    if (Platform.isLinux) {
      final cur = await _readLinuxGsettingsProxy();
      final backupFile = _linuxProxyBackupFile(home);
      if (!backupFile.existsSync()) {
        await backupFile.parent.create(recursive: true);
        final isOurs = isIronWardenLoopbackPacUrl(cur.url);
        await backupFile.writeAsString(
          jsonEncode({
            'mode': isOurs ? 'none' : cur.mode,
            'url': isOurs ? '' : cur.url,
          }),
        );
      }
      await Process.run(
        'gsettings',
        ['set', 'org.gnome.system.proxy', 'autoconfig-url', effectivePacUrl],
        runInShell: false,
      );
      await Process.run(
        'gsettings',
        ['set', 'org.gnome.system.proxy', 'mode', 'auto'],
        runInShell: false,
      );
      await _ensureFirefoxEnterpriseRootsPersisted();
      return inspectWindowsProxy(
        pacUrl: effectivePacUrl,
        caCertPath: caCertPath,
      );
    }

    if (Platform.isMacOS) {
      final services = await _listMacNetworkServices();
      final backupFile = _macProxyBackupFile(home);
      if (!backupFile.existsSync()) {
        await backupFile.parent.create(recursive: true);
        final backupMap = <String, dynamic>{};
        for (final svc in services) {
          final cur = await _readMacServiceAutoProxy(svc);
          final isOurs = isIronWardenLoopbackPacUrl(cur.url);
          backupMap[svc] = {
            'url': isOurs ? '' : cur.url,
            'enabled': isOurs ? false : cur.enabled,
          };
        }
        await backupFile.writeAsString(jsonEncode(backupMap));
      }
      for (final svc in services) {
        await Process.run(
          'networksetup',
          ['-setautoproxyurl', svc, effectivePacUrl],
          runInShell: false,
        );
        await Process.run(
          'networksetup',
          ['-setautoproxystate', svc, 'on'],
          runInShell: false,
        );
      }
      await _ensureFirefoxEnterpriseRootsPersisted();
      return inspectWindowsProxy(
        pacUrl: effectivePacUrl,
        caCertPath: caCertPath,
      );
    }

    await _enableWindowsPacProxy(home, effectivePacUrl);
    await _ensureFirefoxEnterpriseRootsPersisted();
    return inspectWindowsProxy(
      pacUrl: effectivePacUrl,
      caCertPath: caCertPath,
    );
  }
}

DesktopAutoWireService createPlatformDesktopAutoWireService() =>
    IoDesktopAutoWireService();
