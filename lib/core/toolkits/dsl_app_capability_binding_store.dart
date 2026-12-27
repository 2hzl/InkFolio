import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../database/app_database.dart';
import '../dsl/dsl_isolate_executor.dart';
import '../kernel/contribution_registry.dart';
import '../player/magnet/magnet_local_daemon_launcher.dart';
import '../player/magnet/magnet_manager.dart';
import '../workbench/code_environment_config.dart';

/// 按宿主小程序隔离的依赖启停绑定持久化与状态快照计算器
class DslAppCapabilityBindingStore {
  DslAppCapabilityBindingStore._();

  static const String _keyPrefix = 'dsl_app_disabled_deps:';
  static const String _roleSeparator = '::role:';
  static final Map<String, Set<String>> _cache = {};

  static String roleKey(String depAppId, String role) =>
      '${depAppId.trim()}$_roleSeparator${role.trim()}';

  static Set<String> disabledDepsSync(String hostAppId) =>
      Set.unmodifiable(_cache[hostAppId.trim()] ?? const <String>{});

  static bool isDisabledSync(String hostAppId, String depAppId) {
    final host = hostAppId.trim();
    final dep = depAppId.trim();
    if (host.isEmpty || dep.isEmpty) return false;
    return _cache[host]?.contains(dep) ?? false;
  }

  static bool isRoleSpecificallyDisabledSync(String hostAppId, String depAppId, String role) {
    final host = hostAppId.trim();
    final dep = depAppId.trim();
    final cleanRole = role.trim();
    if (host.isEmpty || dep.isEmpty || cleanRole.isEmpty) return false;
    return _cache[host]?.contains(roleKey(dep, cleanRole)) ?? false;
  }

  static bool isRoleDisabledSync(String hostAppId, String depAppId, String role) {
    final host = hostAppId.trim();
    final dep = depAppId.trim();
    final cleanRole = role.trim();
    if (host.isEmpty || dep.isEmpty) return false;
    final set = _cache[host];
    if (set == null || set.isEmpty) return false;
    if (set.contains(dep)) return true;
    if (cleanRole.isEmpty) return false;
    return set.contains(roleKey(dep, cleanRole));
  }

  static Future<void> _persist(String host, Set<String> current) async {
    _cache[host] = current;
    DslIsolateExecutor().evictPipelineCache(host);
    ContributionRegistry.instance.notifyContributionChanged();
    try {
      await AppDatabase.instance.putVar('$_keyPrefix$host', jsonEncode(current.toList()..sort()));
    } catch (_) {}
  }

  static Future<Set<String>> ensureLoaded(String hostAppId) async {
    final clean = hostAppId.trim();
    if (clean.isEmpty) return const <String>{};
    if (_cache.containsKey(clean)) return _cache[clean]!;
    final set = <String>{};
    try {
      final raw = await AppDatabase.instance.getVar('$_keyPrefix$clean');
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final s = '$item'.trim();
            if (s.isNotEmpty) set.add(s);
          }
        }
      }
    } catch (_) {}
    _cache[clean] = set;
    return set;
  }

  static Future<void> setDependencyEnabled(
    String hostAppId,
    String depAppId,
    bool enabled,
  ) async {
    final host = hostAppId.trim();
    final dep = depAppId.trim();
    if (host.isEmpty || dep.isEmpty) return;
    final current = Set<String>.from(_cache[host] ?? await ensureLoaded(host));
    if (enabled) {
      current.remove(dep);
      current.removeWhere((k) => k.startsWith('$dep$_roleSeparator'));
    } else {
      current.add(dep);
    }
    await _persist(host, current);
  }

  static Future<void> setRoleEnabled(
    String hostAppId,
    String depAppId,
    String role,
    bool enabled, {
    List<String> allRoles = const [],
  }) async {
    final host = hostAppId.trim();
    final dep = depAppId.trim();
    final cleanRole = role.trim();
    if (host.isEmpty || dep.isEmpty || cleanRole.isEmpty) return;
    final current = Set<String>.from(_cache[host] ?? await ensureLoaded(host));
    final key = roleKey(dep, cleanRole);
    if (enabled) {
      if (current.remove(dep) && allRoles.isNotEmpty) {
        for (final other in allRoles) {
          final cleanOther = other.trim();
          if (cleanOther.isNotEmpty && cleanOther != cleanRole) {
            current.add(roleKey(dep, cleanOther));
          }
        }
      }
      current.remove(key);
    } else {
      current.add(key);
    }
    await _persist(host, current);
  }

  static void resetForTest() => _cache.clear();

  /// 计算当前宿主小程序的依赖就绪态（用于 Settings 等页面的 visibleWhen 动态显隐）
  static Future<Map<String, dynamic>> computeCapabilityStatus(String hostAppId) async {
    await ensureLoaded(hostAppId);
    final reg = ContributionRegistry.instance;
    final appsMap = <String, bool>{};
    final rolesMap = <String, bool>{};

    bool isBundleRoleActive(String bundleId, String? role) {
      final bundle = reg.bundleFor(bundleId);
      if (bundle == null || !reg.isPackageEnabled(bundleId)) return false;
      if (role == null || role.isEmpty) return !isDisabledSync(hostAppId, bundleId);
      if (isRoleDisabledSync(hostAppId, bundleId, role)) return false;
      final roleProviders = bundle.providers.where((p) => p.role == role);
      if (roleProviders.isEmpty) return !isDisabledSync(hostAppId, bundleId);
      return roleProviders.any((p) => reg.providers.isEnabled(p.uniqueKey));
    }

    bool isTargetActive(String targetAppId, {String? role}) {
      if (targetAppId.trim().isEmpty) return false;
      if (reg.bundleFor(targetAppId) != null) {
        return isBundleRoleActive(targetAppId, role);
      }
      final replacementId = reg.findActiveReplacementId(targetAppId);
      if (replacementId != null) {
        return isBundleRoleActive(replacementId, role);
      }
      return false;
    }

    for (final bundle in reg.registeredBundles) {
      if (bundle.providerId == 'builtin' || bundle.providerId.startsWith('hiker:')) continue;
      final active = isBundleRoleActive(bundle.providerId, null);
      appsMap[bundle.providerId] = active;
      if (active) {
        for (final p in bundle.providers) {
          if (reg.providers.isEnabled(p.uniqueKey) &&
              !isRoleDisabledSync(hostAppId, bundle.providerId, p.role)) {
            rolesMap[p.role] = true;
          }
        }
      }
    }

    bool hasNetdisk = isTargetActive('toolkit-netdisk-accounts', role: 'stream-resolver');
    if (!hasNetdisk) {
      for (final p in reg.providers.listByRole('stream-resolver', onlyEnabled: true)) {
        if (!isRoleDisabledSync(hostAppId, p.providerId, p.role) &&
            (p.providerId.contains('netdisk') || p.pipeline == 'listAccounts')) {
          hasNetdisk = true;
          break;
        }
      }
    }

    final hasMagnet = await _probeMagnetReady();

    return {
      'apps': appsMap,
      'roles': rolesMap,
      'hasNetdisk': hasNetdisk,
      'hasNetdiskResolver': isTargetActive('toolkit-netdisk-resolver', role: 'stream-resolver'),
      'hasCatvod': isTargetActive('toolkit-catvod-host', role: 'searchable-source'),
      'hasTracker': isTargetActive('toolkit-series-tracker', role: 'tracker-provider') ||
          (rolesMap['tracker-provider'] == true),
      'hasTmdb': isTargetActive('toolkit-tmdb-scraper', role: 'metadata-provider') ||
          (rolesMap['metadata-provider'] == true),
      'hasTvbox': isTargetActive('toolkit-tvbox-live-hub', role: 'catalog-provider'),
      'hasEnvDetector': isTargetActive('toolkit-env-detector', role: 'system-utility'),
      'hasMagnet': hasMagnet,
    };
  }

  static Future<bool> _probeMagnetReady() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final thunderDriver = MagnetStreamingManager.instance.registeredDrivers.where((d) => d.id == 'thunder').firstOrNull;
        if (thunderDriver != null && thunderDriver.isSupported) return true;
      }
      final cfg = await CodeEnvironmentConfig.load();
      final localBin = await MagnetLocalDaemonLauncher.resolveLocalBinary(config: cfg);
      if (localBin != null && localBin.isNotEmpty) return true;
      final hp = MagnetLocalDaemonLauncher.parseHostPort(cfg.effectiveMagnetEndpoint);
      final sock = await Socket.connect(hp.host, hp.port, timeout: const Duration(milliseconds: 250));
      sock.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}
