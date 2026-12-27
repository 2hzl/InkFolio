import 'dart:convert';
import '../../domain/models/rule.dart';
import '../database/app_database.dart';
import '../dsl/dsl_isolate_executor.dart';
import '../kernel/contribution_registry.dart';
import '../kernel/custom_slot_models.dart';
import '../kernel/slot_mount_models.dart';
import '../market/market_service.dart';
import '../market/rule_import_service.dart';
import '../toolkits/dsl_dependency_resolver.dart';
import 'slot_auto_mount_helper.dart';
import 'workspace_kit_bundle_installer.dart';
import 'workspace_kit_models.dart';
import 'workspace_kit_security.dart';

/// 方案应用进度快照
class WorkspaceKitApplyProgress {
  final String stageLabel;
  final int step;
  final int totalSteps;

  const WorkspaceKitApplyProgress({
    required this.stageLabel,
    required this.step,
    required this.totalSteps,
  });
}

/// 方案应用执行结果
class WorkspaceKitApplyResult {
  final bool ok;
  final String message;
  final int installedRuleCount;
  final int installedBundleCount;
  final int installedDependencyCount;
  final bool canRollback;
  final List<String> warnings;

  const WorkspaceKitApplyResult({
    required this.ok,
    required this.message,
    this.installedRuleCount = 0,
    this.installedBundleCount = 0,
    this.installedDependencyCount = 0,
    this.canRollback = false,
    this.warnings = const [],
  });
}

/// 历史回滚快照条目
class WorkspaceKitRollbackEntry {
  final String kitId;
  final String kitName;
  final int savedAtMs;
  final Map<String, dynamic> assembly;
  final List<Map<String, dynamic>> mounts;
  final List<String> customSlotNames;
  final String? activeRuleId;

  const WorkspaceKitRollbackEntry({
    required this.kitId,
    required this.kitName,
    required this.savedAtMs,
    required this.assembly,
    required this.mounts,
    this.customSlotNames = const [],
    this.activeRuleId,
  });

  Map<String, dynamic> toJson() => {
        'kitId': kitId,
        'kitName': kitName,
        'savedAtMs': savedAtMs,
        'assembly': assembly,
        'mounts': mounts,
        if (customSlotNames.isNotEmpty) 'customSlotNames': customSlotNames,
        if (activeRuleId != null) 'activeRuleId': activeRuleId,
      };

  factory WorkspaceKitRollbackEntry.fromJson(Map<String, dynamic> json) =>
      WorkspaceKitRollbackEntry(
        kitId: '${json['kitId'] ?? ''}',
        kitName: '${json['kitName'] ?? ''}',
        savedAtMs: int.tryParse('${json['savedAtMs'] ?? 0}') ?? 0,
        assembly: json['assembly'] is Map
            ? Map<String, dynamic>.from(json['assembly'] as Map)
            : const {},
        mounts: json['mounts'] is List
            ? (json['mounts'] as List)
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList()
            : const [],
        customSlotNames: json['customSlotNames'] is List
            ? (json['customSlotNames'] as List).map((e) => '$e').toList()
            : const [],
        activeRuleId: json['activeRuleId']?.toString(),
      );
}

/// 开箱方案包事务应用与一键回滚引擎（最多保留最近 3 份自动快照）
class WorkspaceKitApplier {
  WorkspaceKitApplier._();

  static const String rollbackStorageKey = 'sys_kit_rollback_v1';
  static const int maxRollbackHistory = 3;

  static Future<String?> Function(String key)? debugReadVarOverride;
  static Future<void> Function(String key, String value)? debugWriteVarOverride;

  static Future<String?> _readVar(String key) => debugReadVarOverride != null
      ? debugReadVarOverride!(key)
      : AppDatabase.instance.getVar(key);

  static Future<void> _writeVar(String key, String value) =>
      debugWriteVarOverride != null
          ? debugWriteVarOverride!(key, value)
          : AppDatabase.instance.putVar(key, value);

  /// 1. 预检差分：在不修改任何本地状态的前提下计算差异摘要
  static Future<WorkspaceKitDiff> preflight(
    WorkspaceKitManifest kit, {
    List<HikerRule>? existingRulesOverride,
  }) async {
    final existing =
        existingRulesOverride ?? await AppDatabase.instance.getAllRuleMetadata();
    final existingIds = existing.map((r) => r.id.trim().toLowerCase()).toSet();
    final existingTitles =
        existing.map((r) => r.title.trim().toLowerCase()).toSet();

    final missing = <WorkspaceKitRuleRef>[];
    final reused = <WorkspaceKitRuleRef>[];
    for (final ref in kit.rules) {
      final idKey = ref.id.trim().toLowerCase();
      final shortId = idKey.contains(':') ? idKey.split(':').last : idKey;
      final titleKey = ref.title.trim().toLowerCase();
      final hit = (idKey.isNotEmpty &&
              (existingIds.contains(idKey) || existingIds.contains(shortId))) ||
          (titleKey.isNotEmpty && existingTitles.contains(titleKey));
      if (hit) {
        reused.add(ref);
      } else {
        missing.add(ref);
      }
    }

    final ext = ContributionRegistry.instance.extensions;
    final targetHome = kit.activeHomeSurface;
    final targetAudio = kit.activeAudioBackground;
    return WorkspaceKitDiff(
      kit: kit,
      missingRules: missing,
      reusedRules: reused,
      webBundleCount: kit.webBundles.length,
      mountCount: kit.mounts.length,
      willChangeHomeSurface:
          targetHome != null && targetHome != ext.activeHomeSurfaceKey,
      willChangeAudioBackground:
          targetAudio != null && targetAudio != ext.activeAudioBackgroundKey,
    );
  }

  /// 读取历史回滚快照栈（最新在前）
  static Future<List<WorkspaceKitRollbackEntry>> loadRollbackHistory() async {
    try {
      final raw = await _readVar(rollbackStorageKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) =>
              WorkspaceKitRollbackEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> hasRollbackSnapshot() async =>
      (await loadRollbackHistory()).isNotEmpty;

  static Future<void> _pushRollbackSnapshot(
    WorkspaceKitManifest kit, {
    String? activeRuleId,
  }) async {
    final ext = ContributionRegistry.instance.extensions;
    final entry = WorkspaceKitRollbackEntry(
      kitId: kit.id,
      kitName: kit.name,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
      assembly: ext.exportAssembly(),
      mounts: UserSlotMountStore.instance.mounts.map((m) => m.toJson()).toList(),
      customSlotNames: UserCustomSlotStore.instance.slots.map((s) => s.id).toList(),
      activeRuleId: activeRuleId,
    );
    final history = await loadRollbackHistory();
    final next = [entry, ...history].take(maxRollbackHistory).toList();
    await _writeVar(
      rollbackStorageKey,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  /// 2. 事务化应用方案包：自动快照备份 -> 拉取缺失规则与 WebBundle -> 静默补底座 -> 原子写入装配
  static Future<WorkspaceKitApplyResult> apply(
    WorkspaceKitManifest kit, {
    WorkspaceKitApplyMode mode = WorkspaceKitApplyMode.mergeOverlay,
    void Function(WorkspaceKitApplyProgress progress)? onProgress,
    Future<HikerRule?> Function(WorkspaceKitRuleRef ref)? ruleInstallerOverride,
    Future<int> Function(WorkspaceKitBundleRef ref)? bundleInstallerOverride,
    Future<DependencyResolveSummary> Function(List<HikerRule> rules)?
        dependencyResolverOverride,
    bool persistStores = true,
  }) async {
    final warnings = <String>[];
    final installedRules = <HikerRule>[];
    final installedProviderIds = <String>{};
    var installedBundleCount = 0;
    const totalSteps = 4;

    try {
      onProgress?.call(const WorkspaceKitApplyProgress(
        stageLabel: '正在备份当前布局（支持一键撤销）...',
        step: 1,
        totalSteps: totalSteps,
      ));
      String? prevActiveRuleId;
      if (persistStores) {
        try {
          prevActiveRuleId = await AppDatabase.instance.getActiveRuleId();
        } catch (_) {}
      }
      await _pushRollbackSnapshot(kit, activeRuleId: prevActiveRuleId);

      // Step 2: 拉取缺失规则
      onProgress?.call(const WorkspaceKitApplyProgress(
        stageLabel: '正在准备方案组件...',
        step: 2,
        totalSteps: totalSteps,
      ));
      final diff = await preflight(
        kit,
        existingRulesOverride: persistStores ? null : const [],
      );
      List<MarketRuleItem>? cachedRepoRules;
      for (final ref in diff.missingRules) {
        try {
          HikerRule? installed;
          if (ruleInstallerOverride != null) {
            installed = await ruleInstallerOverride(ref);
          } else {
            cachedRepoRules ??= await _loadActiveRepoRulesSafely();
            installed = await _installRuleRef(ref, cachedRepoRules);
          }
          if (installed != null) {
            installedRules.add(installed);
          } else if (!ref.optional) {
            warnings.add('未找到组件「${ref.title}」（请确认已绑定对应外部仓库）');
          }
        } catch (e) {
          if (!ref.optional) {
            warnings.add('安装「${ref.title}」失败：$e');
          }
        }
      }

      if (installedRules.isNotEmpty && persistStores) {
        await DslAppRepository.syncContributions(
          changedRules: installedRules,
          syncAllRuleSources: false,
        );
      }
      installedProviderIds.addAll(installedRules.map((r) => r.id));

      // Step 2b: 拉取并安全解包声明的 WebBundle（带 SSRF + SHA-256 校验，严禁预授敏感权限）
      for (final bRef in kit.webBundles) {
        try {
          final count = bundleInstallerOverride != null
              ? await bundleInstallerOverride(bRef)
              : await WorkspaceKitBundleInstaller.installBundleRef(bRef);
          if (count > 0) {
            installedBundleCount++;
            if (bRef.id.isNotEmpty) installedProviderIds.add(bRef.id);
          }
        } catch (e) {
          if (!bRef.optional) {
            warnings.add('扩展包「${bRef.title}」安装失败：$e');
          }
        }
      }

      // Step 3: 自动静默拉齐缺失能力底座
      var installedDepCount = 0;
      if (kit.autoResolveDependencies && installedRules.isNotEmpty) {
        onProgress?.call(const WorkspaceKitApplyProgress(
          stageLabel: '正在自动补齐基础运行组件...',
          step: 3,
          totalSteps: totalSteps,
        ));
        final depSummary = dependencyResolverOverride != null
            ? await dependencyResolverOverride(installedRules)
            : await DslDependencyResolver.ensureDependenciesForRules(
                installedRules,
              );
        installedDepCount = depSummary.installedTitles.length;
        warnings.addAll(depSummary.missingWarnings);
      }

      // Step 4: 原子写入自定义槽位、挂载与装配状态
      onProgress?.call(const WorkspaceKitApplyProgress(
        stageLabel: '正在应用界面与扩展布局...',
        step: 4,
        totalSteps: totalSteps,
      ));
      await _applyAssemblyAndMounts(kit, mode: mode, persist: persistStores);

      if (installedProviderIds.isNotEmpty) {
        await SlotAutoMountHelper.applyPostInstallDefaults(
          installedProviderIds: installedProviderIds,
          persist: persistStores,
        );
      }

      final msg = warnings.isEmpty
          ? '已应用方案「${kit.name}」，开箱就绪'
          : '已应用方案「${kit.name}」（另有 ${warnings.length} 项提示）';
      return WorkspaceKitApplyResult(
        ok: true,
        message: msg,
        installedRuleCount: installedRules.length,
        installedBundleCount: installedBundleCount,
        installedDependencyCount: installedDepCount,
        canRollback: true,
        warnings: warnings,
      );
    } catch (e) {
      return WorkspaceKitApplyResult(
        ok: false,
        message: '应用方案失败：$e',
        canRollback: await hasRollbackSnapshot(),
        warnings: warnings,
      );
    }
  }

  /// 3. 一键回滚至最近一次应用前的布局与主页配置
  static Future<bool> rollbackLatest({bool persistStores = true}) async {
    final history = await loadRollbackHistory();
    if (history.isEmpty) return false;
    final latest = history.first;
    final remaining = history.skip(1).toList();

    final ext = ContributionRegistry.instance.extensions;
    if (latest.customSlotNames.isNotEmpty) {
      ext.setCustomSlotNames(latest.customSlotNames);
    }
    ext.importAssembly(latest.assembly);

    final restoredMounts = latest.mounts
        .map(SlotMountDescriptor.fromJson)
        .where((m) => m.id.isNotEmpty && m.slot.isNotEmpty)
        .toList();

    if (persistStores) {
      await UserSlotMountStore.instance.replaceAllMounts(restoredMounts);
      await UserSlotMountStore.instance.saveAssemblyState();
      if (latest.activeRuleId != null && latest.activeRuleId!.isNotEmpty) {
        try {
          await AppDatabase.instance.setActiveRuleId(latest.activeRuleId!);
        } catch (_) {}
      }
    } else {
      await UserSlotMountStore.instance.replaceAllMounts(restoredMounts);
    }

      await _writeVar(rollbackStorageKey, jsonEncode(remaining.map((e) => e.toJson()).toList()));
    return true;
  }

  static Future<void> _applyAssemblyAndMounts(
    WorkspaceKitManifest kit, {
    required WorkspaceKitApplyMode mode,
    required bool persist,
  }) async {
    for (final rawCustom in kit.customSlots) {
      try {
        final def = CustomSlotDefinition.fromJson(rawCustom);
        if (def.id.startsWith('custom.')) {
          if (persist) {
            await UserCustomSlotStore.instance.upsertCustomSlot(def);
          } else {
            ContributionRegistry.instance.extensions.setCustomSlotNames([
              ...UserCustomSlotStore.instance.slots.map((d) => d.id),
              def.id,
            ]);
          }
        }
      } catch (_) {}
    }

    final ext = ContributionRegistry.instance.extensions;
    if (mode == WorkspaceKitApplyMode.fullSwitch) {
      ext.importAssembly(kit.assembly);
    } else {
      // 增量叠加模式：保留现有其余配置，仅应用方案明确指定的主页/音频背景/图标/快捷键/排序
      if (kit.activeHomeSurface != null) {
        ext.setActiveHomeSurface(kit.activeHomeSurface);
      }
      if (kit.activeAudioBackground != null) {
        ext.setActiveAudioBackground(kit.activeAudioBackground);
      }
      if (kit.assembly['slotIcons'] is Map) {
        (kit.assembly['slotIcons'] as Map).forEach((k, v) {
          ext.setSlotIconOverride('$k', '$v');
        });
      }
      if (kit.assembly['slotShortcuts'] is Map) {
        (kit.assembly['slotShortcuts'] as Map).forEach((k, v) {
          ext.setSlotShortcut('$k', '$v');
        });
      }
      if (kit.assembly['slotOrder'] is Map) {
        final entries = (kit.assembly['slotOrder'] as Map)
            .entries
            .map((e) => MapEntry('${e.key}', int.tryParse('${e.value}') ?? 100))
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
        if (entries.isNotEmpty) {
          ext.setSlotOrder(entries.map((e) => e.key).toList());
        }
      }
    }

    for (final rawMount in kit.mounts) {
      try {
        final mount = SlotMountDescriptor.fromJson(rawMount);
        if (mount.carrier == SlotCarrier.webBundle) continue;
        if (mount.id.isEmpty || mount.slot.isEmpty) continue;
        if (persist) {
          await UserSlotMountStore.instance.upsertMount(mount);
        } else {
          final current = ext.allRegisteredSlots
              .where((s) => s.uniqueKey != mount.uniqueKey)
              .toList();
          current.add(mount.toDescriptor());
          ext.setUserMounts(current);
        }
      } catch (_) {}
    }

    if (persist) {
      await UserSlotMountStore.instance.saveAssemblyState();
    } else {
      ContributionRegistry.instance.notifyContributionChanged();
    }
  }

  static Future<List<MarketRuleItem>> _loadActiveRepoRulesSafely() async {
    try {
      return await MarketService.instance.fetchMarketRules();
    } catch (_) {
      return const [];
    }
  }

  static Future<HikerRule?> _installRuleRef(
    WorkspaceKitRuleRef ref,
    List<MarketRuleItem> repoRules,
  ) async {
    if (ref.source == 'inline' && ref.inlineJson != null) {
      final res = await RuleImportService.instance
          .parseAndImport(jsonEncode(ref.inlineJson));
      return res.rules.isNotEmpty ? res.rules.first : null;
    }
    if (ref.source == 'url' &&
        WorkspaceKitSecurity.isSafePublicUrl(ref.url, rejectSensitiveQuery: false)) {
      final item = MarketRuleItem(
        id: ref.id.isNotEmpty ? ref.id : 'kit:${ref.title}', title: ref.title, author: 'WorkspaceKit',
        version: '1.0.0', category: '工具', rawCategory: 'tool', description: '由开箱方案自动拉取', icon: '', ruleUrl: ref.url,
      );
      return MarketService.instance.installOrUpdateRule(item);
    }
    final target = ref.id.trim().toLowerCase();
    for (final item in repoRules) {
      final id = item.id.trim().toLowerCase();
      if (id == target || id.endsWith(':$target')) {
        return MarketService.instance.installOrUpdateRule(item);
      }
    }
    return null;
  }
}
