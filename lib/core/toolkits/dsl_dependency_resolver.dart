import 'dart:convert';
import '../../domain/models/rule.dart';
import '../database/app_database.dart';
import '../kernel/contribution_registry.dart';
import 'dsl_capability_install_helper.dart';
import 'dsl_capability_repo_installer.dart';

/// 静默依赖拉齐进度事件
class DependencyResolveProgress {
  final int completed;
  final int total;
  final String currentTitle;

  const DependencyResolveProgress({
    required this.completed,
    required this.total,
    required this.currentTitle,
  });
}

/// 静默依赖闭环汇总结果
class DependencyResolveSummary {
  final List<String> installedTitles;
  final List<String> skippedAlreadyReady;
  final List<String> missingWarnings;
  final bool needsBindRepo;

  const DependencyResolveSummary({
    this.installedTitles = const [],
    this.skippedAlreadyReady = const [],
    this.missingWarnings = const [],
    this.needsBindRepo = false,
  });

  bool get allSatisfied => missingWarnings.isEmpty;
}

/// DeepApp 依赖图拓扑解析与静默自动拉齐引擎：
/// - 递归遍历 DeepApp 声明的 `dependencies` / `view_capabilities`（最大深度 3 防环）；
/// - 经由 `ContributionRegistry.findActiveReplacementId` 自动识别并去重已被合并底座替代的旧依赖；
/// - 复用 `DslCapabilityRepoInstaller` 从用户已绑外部仓库或规则自带 `installUrl` 自动静默补齐。
class DslDependencyResolver {
  DslDependencyResolver._();

  static const int maxDepth = 3;

  /// 从任意 DeepApp 规则 JSON 中静态提取所有声明的依赖要求（去重聚合）
  static List<CapabilityRequirement> extractDeclaredRequirements(HikerRule rule) {
    if (!rule.isDeepApp || (rule.sourceJson?.trim().isEmpty ?? true)) {
      return const [];
    }
    try {
      final decoded = jsonDecode(rule.sourceJson!);
      if (decoded is! Map) return const [];
      final root = Map<String, dynamic>.from(decoded);
      final out = <String, CapabilityRequirement>{};

      void collectList(dynamic rawList) {
        if (rawList is! List) return;
        for (final req in DslCapabilityInstallHelper.parseRequirements(
          {'dependencies': rawList},
          null,
        )) {
          final key = req.appId.isNotEmpty
              ? 'app:${req.appId.toLowerCase()}'
              : 'role:${req.role.toLowerCase()}';
          out.putIfAbsent(key, () => req);
        }
      }

      collectList(root['dependencies']);
      if (root['app'] is Map) {
        final appMap = root['app'] as Map;
        collectList(appMap['dependencies']);
      }
      if (root['pages'] is Map) {
        (root['pages'] as Map).forEach((_, pageVal) {
          if (pageVal is Map) {
            _walkNodeForDependencies(pageVal, collectList);
          }
        });
      }
      if (root['components'] is Map) {
        (root['components'] as Map).forEach((_, compVal) {
          if (compVal is Map) {
            _walkNodeForDependencies(compVal, collectList);
          }
        });
      }
      return out.values.toList();
    } catch (_) {
      return const [];
    }
  }

  static void _walkNodeForDependencies(
    Map<dynamic, dynamic> node,
    void Function(dynamic rawList) collectList,
  ) {
    final props = node['props'];
    if (props is Map) {
      collectList(props['dependencies']);
      collectList(props['requirements']);
      collectList(props['capabilities']);
    }
    collectList(node['dependencies']);
    for (final k in const ['root', 'thenChild', 'elseChild', 'defaultCase', 'itemTemplate']) {
      if (node[k] is Map) {
        _walkNodeForDependencies(node[k] as Map, collectList);
      }
    }
    if (node['children'] is List) {
      for (final child in node['children'] as List) {
        if (child is Map) _walkNodeForDependencies(child, collectList);
      }
    }
    if (node['cases'] is Map) {
      (node['cases'] as Map).forEach((_, v) {
        if (v is Map) _walkNodeForDependencies(v, collectList);
      });
    }
  }

  /// 自动检查并静默拉齐一批已装规则所需的全部缺失能力底座（真实 BFS 传递依赖展开，最大深度 3 防环）
  static Future<DependencyResolveSummary> ensureDependenciesForRules(
    List<HikerRule> rules, {
    void Function(DependencyResolveProgress progress)? onProgress,
    Future<CapabilityInstallResult> Function(
      CapabilityRequirement req,
      String hostAppId,
    )? installerOverride,
    Future<HikerRule?> Function(String appId)? ruleLoaderOverride,
    bool Function(CapabilityRequirement req)? isSatisfiedOverride,
  }) async {
    final queue = <(CapabilityRequirement, String, int)>[];
    final visited = <String>{};

    void enqueueFromRule(HikerRule rule, int depth) {
      if (depth >= maxDepth) return;
      for (final req in extractDeclaredRequirements(rule)) {
        final key = _dedupKey(req);
        if (visited.add(key)) {
          queue.add((req, rule.id, depth));
        }
      }
    }

    for (final rule in rules) {
      enqueueFromRule(rule, 0);
    }
    if (queue.isEmpty) return const DependencyResolveSummary();

    final installed = <String>[];
    final skipped = <String>[];
    final warnings = <String>[];
    var needsBindRepo = false;
    var done = 0;

    for (var cursor = 0; cursor < queue.length; cursor++) {
      final (req, hostId, depth) = queue[cursor];
      if (depth >= maxDepth) continue;
      final alreadyOk = isSatisfiedOverride != null
          ? isSatisfiedOverride(req)
          : _isRequirementSatisfiedLocally(req);
      if (alreadyOk) {
        skipped.add(req.title);
        done++;
        onProgress?.call(DependencyResolveProgress(
          completed: done,
          total: queue.length,
          currentTitle: req.title,
        ));
        continue;
      }

      onProgress?.call(DependencyResolveProgress(
        completed: done,
        total: queue.length,
        currentTitle: req.title,
      ));

      final res = installerOverride != null
          ? await installerOverride(req, hostId)
          : await DslCapabilityRepoInstaller.installDependencyInPlace(
              req,
              hostAppId: hostId,
            );
      done++;
      if (res.ok) {
        installed.add(req.title);
        if (depth + 1 < maxDepth && req.appId.trim().isNotEmpty) {
          final childRule = await _loadInstalledRule(
            req.appId.trim(),
            ruleLoaderOverride: ruleLoaderOverride,
          );
          if (childRule != null) {
            enqueueFromRule(childRule, depth + 1);
          }
        }
      } else {
        if (res.needsBindRepo) needsBindRepo = true;
        warnings.add('${req.title}：${res.message}');
      }
      onProgress?.call(DependencyResolveProgress(
        completed: done,
        total: queue.length,
        currentTitle: req.title,
      ));
    }

    return DependencyResolveSummary(
      installedTitles: installed,
      skippedAlreadyReady: skipped,
      missingWarnings: warnings,
      needsBindRepo: needsBindRepo,
    );
  }

  static Future<HikerRule?> _loadInstalledRule(
    String appId, {
    Future<HikerRule?> Function(String appId)? ruleLoaderOverride,
  }) async {
    if (ruleLoaderOverride != null) return ruleLoaderOverride(appId);
    try {
      return await AppDatabase.instance.getRuleById(appId);
    } catch (_) {
      return null;
    }
  }

  static String _dedupKey(CapabilityRequirement req) {
    final appId = req.appId.trim();
    if (appId.isNotEmpty) {
      final rep = ContributionRegistry.instance.findActiveReplacementId(appId);
      return 'app:${(rep ?? appId).toLowerCase()}';
    }
    return 'role:${req.role.trim().toLowerCase()}';
  }

  static bool _isRequirementSatisfiedLocally(CapabilityRequirement req) {
    final reg = ContributionRegistry.instance;
    final ids = [req.appId, ...req.aliases]
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    for (final id in ids) {
      if (reg.bundleFor(id) != null) return true;
      if (reg.findActiveReplacementId(id) != null) return true;
    }
    final role = req.role.trim();
    if (role.isNotEmpty && reg.providers.listByRole(role).isNotEmpty) {
      return true;
    }
    return false;
  }
}
