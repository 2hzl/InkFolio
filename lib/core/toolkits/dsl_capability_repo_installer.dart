import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../presentation/pages/market_page.dart';
import '../database/app_database.dart';
import '../dsl/dsl_isolate_executor.dart';
import '../kernel/contribution_registry.dart';
import '../market/market_service.dart';
import '../market/rule_import_service.dart';
import 'dsl_app_capability_binding_store.dart';
import 'dsl_capability_install_helper.dart';
import 'local_resource_import_service.dart';
import 'netdisk_provider_catalog.dart';

class CapabilityInstallResult {
  final bool ok;
  final String message;
  final bool needsManualImport;
  final bool needsBindRepo;

  const CapabilityInstallResult({
    required this.ok,
    required this.message,
    this.needsManualImport = false,
    this.needsBindRepo = false,
  });
}

/// 依赖包仓库匹配、就地直装与导入协调器（从 DslCapabilityInstallHelper 拆离）
class DslCapabilityRepoInstaller {
  DslCapabilityRepoInstaller._();

  static Future<Set<String>> loadConfiguredRepoUrls({
    Future<String?> Function()? activeSubLoader,
    Future<List<String>> Function()? extraSourcesLoader,
  }) async {
    final subUrls = <String>{};
    final activeSub = await (activeSubLoader != null
        ? activeSubLoader()
        : MarketService.instance.getSubscriptionUrl());
    if (activeSub != null && activeSub.trim().isNotEmpty) {
      subUrls.add(activeSub.trim());
    }
    try {
      if (extraSourcesLoader != null) {
        for (final u in await extraSourcesLoader()) {
          if (u.trim().isNotEmpty) subUrls.add(u.trim());
        }
      } else {
        for (final s in await AppDatabase.instance.getRuleSources()) {
          if (s.url.trim().isNotEmpty) subUrls.add(s.url.trim());
        }
      }
    } catch (_) {}
    return subUrls;
  }

  /// 纯白盒就地一键安装：本地已有启用 -> 已配仓库匹配安装 -> 未绑仓库明确失败并引导绑定 -> 外部清单 installUrl 直装
  static Future<CapabilityInstallResult> installDependencyInPlace(
    CapabilityRequirement req, {
    String hostAppId = '',
    Future<Set<String>> Function()? repoUrlsLoader,
    bool skipContributionSync = false,
  }) async {
    if (!skipContributionSync) {
      await DslAppRepository.syncContributions();
    }
    final targetId = req.appId.trim();
    if (targetId.isNotEmpty) {
      final direct = ContributionRegistry.instance.bundleFor(targetId);
      final repId = direct == null
          ? ContributionRegistry.instance.findActiveReplacementId(targetId)
          : null;
      final effectiveId = direct?.providerId ?? repId;
      if (effectiveId != null) {
        await DslCapabilityInstallHelper.toggleDependencyForHost(hostAppId, effectiveId, true);
        return CapabilityInstallResult(ok: true, message: '已启用本地组件「${req.title}」');
      }
    }

    // 1) 从用户已配置/保存的外部规则仓库匹配并直接安装
    final subUrls = await (repoUrlsLoader != null ? repoUrlsLoader() : loadConfiguredRepoUrls());
    if (subUrls.isEmpty && !(req.installUrl.startsWith('http://') || req.installUrl.startsWith('https://'))) {
      return const CapabilityInstallResult(
        ok: false,
        message: '尚未绑定规则仓库，无法一键安装。请先前往「规则仓库」绑定仓库地址后再试',
        needsBindRepo: true,
      );
    }

    for (final repoUrl in subUrls) {
      try {
        var items = await MarketService.instance.fetchMarketRules(subscriptionUrl: repoUrl);
        var matched = findMatchingMarketItem(items, req);
        if (matched == null) {
          items = await MarketService.instance.fetchMarketRules(subscriptionUrl: repoUrl, forceRefresh: true);
          matched = findMatchingMarketItem(items, req);
        }
        if (matched != null) {
          final rule = await MarketService.instance.installOrUpdateRule(matched);
          await DslAppRepository.syncContributions();
          if (hostAppId.isNotEmpty && targetId.isNotEmpty) {
            await DslCapabilityInstallHelper.toggleDependencyForHost(hostAppId, targetId, true);
          }
          return CapabilityInstallResult(ok: true, message: '已直接安装「${rule.title}」并启用');
        }
      } catch (_) {}
    }

    // 2) 若外部小程序自身规则声明了 installUrl（客户端零硬编码），直接下载安装
    if (req.installUrl.startsWith('http://') || req.installUrl.startsWith('https://')) {
      final synthetic = MarketRuleItem(
        id: targetId.isNotEmpty ? 'tool:$targetId' : 'ext:${req.role}',
        title: req.title,
        author: 'DeepCloud Community',
        version: '1',
        category: '工具',
        rawCategory: 'tool',
        description: req.description,
        icon: '',
        ruleUrl: req.installUrl,
      );
      final rule = await MarketService.instance.installOrUpdateRule(synthetic);
      await DslAppRepository.syncContributions();
      if (hostAppId.isNotEmpty && targetId.isNotEmpty) {
        await DslCapabilityInstallHelper.toggleDependencyForHost(hostAppId, targetId, true);
      }
      return CapabilityInstallResult(ok: true, message: '已直接安装「${rule.title}」并启用');
    }

    return CapabilityInstallResult(
      ok: false,
      message: '在已绑定规则仓库中未检索到「${req.title}」，请检查仓库内容或手动导入',
      needsManualImport: true,
    );
  }

  static String _normProto(String raw) {
    final clean = raw.trim().toLowerCase();
    for (final meta in kNetdiskProviderCatalog.values) {
      if (meta.provider == clean || meta.aliases.any((a) => a.trim().toLowerCase() == clean)) {
        return meta.provider;
      }
    }
    return clean;
  }

  static MarketRuleItem? findMatchingMarketItem(List<MarketRuleItem> items, CapabilityRequirement req) {
    final ids = [req.appId, ...req.aliases].map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toList();
    for (final sug in ids) {
      for (final item in items) {
        final id = item.id.trim().toLowerCase();
        if (id == sug || id == 'tool:$sug' || id.endsWith(':$sug')) return item;
      }
    }
    final targetRole = req.role.trim().toLowerCase();
    final targetProto = _normProto(req.protocol);
    if (targetProto.isNotEmpty) {
      for (final item in items) {
        final roleOk = targetRole.isEmpty || item.roles.any((r) => r.trim().toLowerCase() == targetRole);
        final protoOk = item.protocols.any((p) => _normProto(p) == targetProto);
        if (roleOk && protoOk) return item;
      }
    }
    final kwTerms = req.keywords.map((e) => e.trim().toLowerCase()).where((e) => e.length >= 2).toList();
    if (targetRole.isNotEmpty && kwTerms.isNotEmpty) {
      for (final item in items) {
        final hay = '${item.id} ${item.title} ${item.description} ${item.category} ${item.rawCategory}'.toLowerCase();
        final roleHit = item.roles.any((r) => r.trim().toLowerCase() == targetRole) || hay.contains(targetRole);
        final kwHit = kwTerms.any((t) => hay.contains(t));
        if (roleHit && kwHit) return item;
      }
      return null;
    }
    final terms = <String>[
      if (targetRole.isNotEmpty) targetRole,
      ...kwTerms.where((e) => e.length >= 3),
    ];
    for (final item in items) {
      final hay = '${item.id} ${item.title} ${item.description} ${item.category} ${item.rawCategory}'.toLowerCase();
      if (terms.any((t) => t.length >= 3 && hay.contains(t))) return item;
    }
    return null;
  }

  static Future<CapabilityInstallResult> importFromText(String rawText, {String hostAppId = ''}) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const CapabilityInstallResult(ok: false, message: '请输入规则链接、口令或 JSON');
    final res = await RuleImportService.instance.parseAndImport(trimmed, useAutoGroupRecommendation: true);
    await DslAppRepository.syncContributions();
    if (res.success && hostAppId.isNotEmpty) {
      for (final r in res.rules) {
        if (r.isDeepApp) {
          final slug = r.id.contains(':') ? r.id.split(':').last : r.id;
          await DslAppCapabilityBindingStore.setDependencyEnabled(hostAppId, slug, true);
        }
      }
    }
    return CapabilityInstallResult(ok: res.success, message: res.message);
  }

  static Future<CapabilityInstallResult?> importFromLocalFiles() async {
    final summary = await LocalResourceImportService.pickAndImportFiles();
    if (summary == null) return null;
    await DslAppRepository.syncContributions();
    return CapabilityInstallResult(ok: summary.totalCount > 0, message: summary.describe());
  }

  static Future<void> openMarket(BuildContext context, {String? category}) async {
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketPage(initialCategory: category)));
    await DslAppRepository.syncContributions();
  }

  static Future<CapabilityInstallResult?> showQuickImportDialog(
    BuildContext context, {
    CapabilityRequirement? targetRequirement,
    String hostAppId = '',
  }) async {
    final ctrl = TextEditingController();
    final action = await showDialog<({String mode, String text})>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          targetRequirement == null ? '快速导入能力组件' : '导入「${targetRequirement.title}」',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '支持粘贴 rule.json 直链、rules-index.json 规则仓库、dcapp1: 分享口令或 JSON；也可选择本地文件或前往规则仓库。',
                style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).hintColor),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  labelText: '组件直链 / dcapp1: 口令 / JSON',
                  hintText: 'https://.../rule.json 或 dcapp1:...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    tooltip: '粘贴剪贴板',
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    onPressed: () async {
                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) ctrl.text = data!.text!.trim();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop((mode: 'market', text: '')), child: const Text('规则仓库')),
          TextButton(onPressed: () => Navigator.of(ctx).pop((mode: 'file', text: '')), child: const Text('本地文件')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop((mode: 'text', text: ctrl.text.trim())), child: const Text('立即导入')),
        ],
      ),
    );
    ctrl.dispose();
    if (action == null || !context.mounted) return null;
    if (action.mode == 'market') {
      await openMarket(context);
      return null;
    }
    if (action.mode == 'file') return importFromLocalFiles();
    return importFromText(action.text, hostAppId: hostAppId);
  }
}
