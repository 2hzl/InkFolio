import 'package:flutter/material.dart';
import '../../domain/dsl/deep_page_models.dart';
import '../dsl/dsl_isolate_executor.dart';
import '../dsl/dsl_role_dispatcher.dart';
import '../kernel/contribution_models.dart';
import '../kernel/contribution_registry.dart';
import '../market/market_service.dart';
import 'dsl_app_capability_binding_store.dart';
import 'dsl_capability_repo_installer.dart';

export 'dsl_capability_repo_installer.dart' show CapabilityInstallResult;

/// 小程序声明所需外部插件 / 能力的依赖规格
class CapabilityRequirement {
  final String appId;
  final String role;
  final String protocol;
  final String title;
  final String description;
  final List<String> aliases;
  final String installUrl;
  final List<String> keywords;
  final bool required;

  const CapabilityRequirement({
    this.appId = '',
    required this.role,
    this.protocol = '',
    required this.title,
    this.description = '',
    this.aliases = const [],
    this.installUrl = '',
    this.keywords = const [],
    this.required = false,
  });
}

/// 第一部分：当前宿主小程序自身向外导出的能力
class ExportedCapabilityItem {
  final String uniqueKey;
  final String role;
  final String pipeline;
  final String description;
  final bool enabled;

  const ExportedCapabilityItem({
    required this.uniqueKey,
    required this.role,
    required this.pipeline,
    required this.description,
    required this.enabled,
  });
}

/// 第二部分：依赖的单个外部 DSL 小程序/插件条目（按插件去重聚合，并携带子角色启停态）
class DependencyPluginItem {
  final CapabilityRequirement requirement;
  final String resolvedAppId;
  final String displayTitle;
  final String packageVersion;
  final List<String> rolesProvided;
  final Set<String> activeRolesForHost;
  final bool installed;
  final bool packageEnabled;
  final bool enabledForHost;
  final List<ContributedProviderDescriptor> providers;

  const DependencyPluginItem({
    required this.requirement,
    required this.resolvedAppId,
    required this.displayTitle,
    required this.packageVersion,
    required this.rolesProvided,
    this.activeRolesForHost = const {},
    required this.installed,
    required this.packageEnabled,
    required this.enabledForHost,
    required this.providers,
  });

  bool get isActiveForHost =>
      installed &&
      packageEnabled &&
      enabledForHost &&
      (rolesProvided.isEmpty || activeRolesForHost.isNotEmpty);

  bool get isPartiallyActiveForHost =>
      isActiveForHost && activeRolesForHost.length < rolesProvided.length;
}

class CapabilitySnapshot {
  final List<ExportedCapabilityItem> exports;
  final List<DependencyPluginItem> dependencies;
  final List<DependencyPluginItem> otherPlugins;

  const CapabilitySnapshot({
    required this.exports,
    required this.dependencies,
    required this.otherPlugins,
  });

  int get readyDependencyCount => dependencies.where((d) => d.isActiveForHost).length;
}

/// 按小程序隔离的依赖剖析、子角色解耦启停与纯白盒就地直装门面
class DslCapabilityInstallHelper {
  DslCapabilityInstallHelper._();

  static List<CapabilityRequirement> parseRequirements(Map<String, dynamic> props, dynamic bound) {
    final map = <String, CapabilityRequirement>{};
    void addItem(dynamic raw) {
      if (raw is String) {
        final role = raw.trim();
        if (role.isEmpty) return;
        map.putIfAbsent(
          'role:$role',
          () => CapabilityRequirement(role: role, title: DslRoleDispatcher.roleDisplayName(role)),
        );
        return;
      }
      if (raw is! Map) return;
      final role = '${raw['role'] ?? ''}'.trim();
      final appId = '${raw['appId'] ?? raw['suggestedAppId'] ?? ''}'.trim();
      if (role.isEmpty && appId.isEmpty) return;
      final key = appId.isNotEmpty ? 'app:$appId' : 'role:$role';
      final kws = raw['keywords'] is List
          ? (raw['keywords'] as List).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList()
          : const <String>[];
      final aliases = raw['aliases'] is List
          ? (raw['aliases'] as List).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList()
          : const <String>[];
      final title = '${raw['title'] ?? raw['label'] ?? ''}'.trim();
      map[key] = CapabilityRequirement(
        appId: appId,
        role: role,
        title: title.isNotEmpty ? title : (role.isNotEmpty ? DslRoleDispatcher.roleDisplayName(role) : appId),
        description: '${raw['description'] ?? ''}'.trim(),
        aliases: aliases,
        installUrl: '${raw['installUrl'] ?? ''}'.trim(),
        keywords: kws,
        required: raw['required'] == true,
      );
    }

    for (final src in [
      props['roles'],
      props['dependencies'],
      props['registry'],
      props['requirements'],
      props['capabilities'],
      bound,
    ]) {
      if (src is List) {
        for (final item in src) {
          addItem(item);
        }
      }
    }
    return map.values.toList();
  }

  static CapabilitySnapshot buildSnapshot({
    DeepAppPackage? hostPkg,
    required String hostAppId,
    required List<CapabilityRequirement> requirements,
    bool showOtherPlugins = false,
  }) {
    final reg = ContributionRegistry.instance;
    final cleanHostId = hostAppId.trim();

    final exports = <ExportedCapabilityItem>[];
    final hostBundle = reg.bundleFor(cleanHostId) ?? (hostPkg != null ? ContributionBundle.fromDeepApp(hostPkg) : null);
    if (hostBundle != null) {
      for (final p in hostBundle.providers) {
        exports.add(
          ExportedCapabilityItem(
            uniqueKey: p.uniqueKey,
            role: p.role,
            pipeline: p.pipeline,
            description: p.description.isNotEmpty
                ? p.description
                : '${DslRoleDispatcher.roleDisplayName(p.role)} (${p.pipeline})',
            enabled: reg.isPackageEnabled(cleanHostId) && reg.providers.isEnabled(p.uniqueKey),
          ),
        );
      }
    }

    final bundles = reg.registeredBundles
        .where((b) => b.providerId != 'builtin' && !b.providerId.startsWith('hiker:') && b.providerId != cleanHostId)
        .toList();
    final matchedBundleIds = <String>{};

    Set<String> computeActiveRoles(ContributionBundle bundle, List<String> roles) {
      if (!reg.isPackageEnabled(bundle.providerId)) return const <String>{};
      return {
        for (final r in roles)
          if (!DslAppCapabilityBindingStore.isRoleDisabledSync(cleanHostId, bundle.providerId, r)) r,
      };
    }

    DependencyPluginItem buildFromBundle(CapabilityRequirement req, ContributionBundle bundle) {
      matchedBundleIds.add(bundle.providerId);
      final roles = bundle.providers.map((p) => p.role).where((r) => r.isNotEmpty).toSet().toList()..sort();
      return DependencyPluginItem(
        requirement: req,
        resolvedAppId: bundle.providerId,
        displayTitle: req.title.isNotEmpty ? req.title : bundle.providerId,
        packageVersion: bundle.packageVersion,
        rolesProvided: roles,
        activeRolesForHost: computeActiveRoles(bundle, roles),
        installed: true,
        packageEnabled: reg.isPackageEnabled(bundle.providerId),
        enabledForHost: !DslAppCapabilityBindingStore.isDisabledSync(cleanHostId, bundle.providerId),
        providers: bundle.providers,
      );
    }

    final dependencies = <DependencyPluginItem>[];
    final depIdxByAppId = <String, int>{};
    for (final req in requirements) {
      ContributionBundle? found;
      final candidates = <String>[req.appId, ...req.aliases].where((s) => s.isNotEmpty);
      for (final id in candidates) {
        final direct = reg.bundleFor(id);
        final repId = direct == null ? reg.findActiveReplacementId(id) : null;
        found = direct ?? (repId != null ? reg.bundleFor(repId) : null);
        if (found != null) break;
      }
      if (found == null && req.appId.isEmpty && req.role.isNotEmpty) {
        found = reg.registeredBundles
            .where((b) => b.providerId != 'builtin' && b.providerId != cleanHostId && b.providers.any((p) => p.role == req.role))
            .firstOrNull;
      }
      if (found == null) {
        dependencies.add(DependencyPluginItem(
          requirement: req,
          resolvedAppId: req.appId,
          displayTitle: req.title,
          packageVersion: '',
          rolesProvided: req.role.isNotEmpty ? [req.role] : const [],
          installed: false,
          packageEnabled: false,
          enabledForHost: false,
          providers: const [],
        ));
        continue;
      }
      final prevIdx = depIdxByAppId[found.providerId];
      if (prevIdx == null) {
        depIdxByAppId[found.providerId] = dependencies.length;
        dependencies.add(buildFromBundle(req, found));
      } else {
        final prev = dependencies[prevIdx];
        final mergedRoles = {
          ...prev.rolesProvided,
          if (req.role.isNotEmpty) req.role,
          ...found.providers.map((p) => p.role),
        }.where((r) => r.isNotEmpty).toList()
          ..sort();
        dependencies[prevIdx] = DependencyPluginItem(
          requirement: CapabilityRequirement(
            appId: found.providerId,
            role: mergedRoles.firstOrNull ?? prev.requirement.role,
            title: found.providerId,
          ),
          resolvedAppId: found.providerId,
          displayTitle: prev.displayTitle == req.title ? prev.displayTitle : found.providerId,
          packageVersion: prev.packageVersion,
          rolesProvided: mergedRoles,
          activeRolesForHost: computeActiveRoles(found, mergedRoles),
          installed: prev.installed,
          packageEnabled: prev.packageEnabled,
          enabledForHost: prev.enabledForHost,
          providers: prev.providers,
        );
      }
    }

    final others = <DependencyPluginItem>[];
    if (showOtherPlugins || requirements.isEmpty) {
      for (final b in bundles) {
        if (matchedBundleIds.contains(b.providerId)) continue;
        final role = b.providers.isNotEmpty ? b.providers.first.role : '';
        others.add(buildFromBundle(CapabilityRequirement(appId: b.providerId, role: role, title: b.providerId), b));
      }
    }

    return CapabilitySnapshot(exports: exports, dependencies: dependencies, otherPlugins: others);
  }

  static Future<void> toggleExportProvider(String uniqueKey, bool enabled) =>
      ContributionRegistry.instance.setProviderEnabled(uniqueKey, enabled);

  static Future<void> toggleDependencyForHost(String hostAppId, String depAppId, bool enabled) async {
    if (enabled && !ContributionRegistry.instance.isPackageEnabled(depAppId)) {
      await ContributionRegistry.instance.setPackageEnabled(depAppId, true);
    }
    await DslAppCapabilityBindingStore.setDependencyEnabled(hostAppId, depAppId, enabled);
  }

  static Future<void> toggleDependencyRoleForHost(
    String hostAppId,
    String depAppId,
    String role,
    bool enabled, {
    List<String> allRoles = const [],
  }) async {
    if (enabled && !ContributionRegistry.instance.isPackageEnabled(depAppId)) {
      await ContributionRegistry.instance.setPackageEnabled(depAppId, true);
    }
    await DslAppCapabilityBindingStore.setRoleEnabled(
      hostAppId,
      depAppId,
      role,
      enabled,
      allRoles: allRoles,
    );
  }

  static Future<void> refreshContributions() => DslAppRepository.syncContributions();

  static Future<CapabilityInstallResult> installDependencyInPlace(
    CapabilityRequirement req, {
    String hostAppId = '',
    Future<Set<String>> Function()? repoUrlsLoader,
    bool skipContributionSync = false,
  }) =>
      DslCapabilityRepoInstaller.installDependencyInPlace(
        req,
        hostAppId: hostAppId,
        repoUrlsLoader: repoUrlsLoader,
        skipContributionSync: skipContributionSync,
      );

  static MarketRuleItem? findMatchingMarketItem(List<MarketRuleItem> items, CapabilityRequirement req) =>
      DslCapabilityRepoInstaller.findMatchingMarketItem(items, req);

  static Future<CapabilityInstallResult> importFromText(String rawText, {String hostAppId = ''}) =>
      DslCapabilityRepoInstaller.importFromText(rawText, hostAppId: hostAppId);

  static Future<CapabilityInstallResult?> importFromLocalFiles() =>
      DslCapabilityRepoInstaller.importFromLocalFiles();

  static Future<void> openMarket(BuildContext context, {String? category}) =>
      DslCapabilityRepoInstaller.openMarket(context, category: category);

  static Future<CapabilityInstallResult?> showQuickImportDialog(
    BuildContext context, {
    CapabilityRequirement? targetRequirement,
    String hostAppId = '',
  }) =>
      DslCapabilityRepoInstaller.showQuickImportDialog(
        context,
        targetRequirement: targetRequirement,
        hostAppId: hostAppId,
      );
}
