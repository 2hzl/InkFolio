import '../../domain/models/rule.dart';
import '../database/app_database.dart';
import '../kernel/contribution_registry.dart';
import '../kernel/custom_slot_models.dart';
import '../kernel/slot_mount_models.dart';
import 'workspace_kit_models.dart';
import 'workspace_kit_security.dart';

/// 将当前客户端运行态导出为严格脱敏的 `deepcloud.workspace-kit/v1` 开箱方案包
///
/// 安全红线：
/// 1. 递归剥离所有敏感凭据键（cookie/token/authorization/apiKey/secret/password/stoken）；
/// 2. 绝不导出 `WebBundlePermissionStore` 已授予权限记录；
/// 3. 绝不导出本地绝对路径（如 `C:\...`、`/Users/...`、`file://...`）。
class WorkspaceKitExporter {
  WorkspaceKitExporter._();

  static final RegExp _sensitiveKeyRe = RegExp(
    r'(cookie|token|authorization|apikey|api_key|secret|password|passwd|stoken|session|credential|private_key)',
    caseSensitive: false,
  );

  static final RegExp _localPathRe = RegExp(
    r'(^file://|^[a-zA-Z]:[\\/]|^/(Users|home|var|tmp|data|storage|mnt)/)',
    caseSensitive: false,
  );

  static Future<WorkspaceKitManifest> exportCurrent({
    required String name,
    String? id,
    String description = '',
    String author = 'DeepCloud User',
    List<String> tags = const ['自定义方案'],
    List<HikerRule>? rulesOverride,
    Map<String, dynamic>? assemblyOverride,
    List<SlotMountDescriptor>? mountsOverride,
    List<CustomSlotDefinition>? customSlotsOverride,
  }) async {
    final cleanName = name.trim().isNotEmpty ? name.trim() : '我的工作区方案';
    final cleanId = (id != null && id.trim().isNotEmpty)
        ? id.trim()
        : _slugifyId(cleanName);

    final rules = rulesOverride ?? await AppDatabase.instance.getAllRuleMetadata();
    final rawAssembly = assemblyOverride ??
        ContributionRegistry.instance.extensions.exportAssembly();
    final rawMounts = mountsOverride ?? UserSlotMountStore.instance.mounts;
    final rawCustomSlots =
        customSlotsOverride ?? UserCustomSlotStore.instance.slots;

    final ruleRefs = <WorkspaceKitRuleRef>[];
    final seenIds = <String>{};
    for (final rule in rules) {
      final rid = rule.id.trim();
      if (rid.isEmpty || !seenIds.add(rid)) continue;
      final sourceUrl = _safePublicUrl(rule.url);
      final isHttp = sourceUrl.isNotEmpty;
      ruleRefs.add(
        WorkspaceKitRuleRef(
          id: rid,
          title: rule.title.trim().isNotEmpty ? rule.title.trim() : rid,
          source: isHttp ? 'url' : 'repo',
          url: isHttp ? sourceUrl : '',
        ),
      );
    }

    final bundleRefs = <WorkspaceKitBundleRef>[];
    final seenBundles = <String>{};
    final sanitizedMounts = <Map<String, dynamic>>[];
    for (final m in rawMounts) {
      if (m.carrier == SlotCarrier.webBundle) {
        final bid = m.providerId.trim();
        final publicUrl = _safePublicUrl('${m.target['sourceUrl'] ?? m.target['url'] ?? ''}');
        if (bid.isNotEmpty && publicUrl.isNotEmpty && seenBundles.add(bid)) {
          bundleRefs.add(
            WorkspaceKitBundleRef(
              id: bid,
              title: m.label.trim().isNotEmpty ? m.label.trim() : bid,
              url: publicUrl,
              optional: true,
            ),
          );
        }
        // 绝不把含本机绝对 bundlePath 或已授权限的 WebBundle 挂载原样泄露出去
        continue;
      }
      final mJson = sanitizeMap(m.toJson());
      mJson.remove('permissions');
      sanitizedMounts.add(mJson);
    }

    final sanitizedCustomSlots = rawCustomSlots
        .map((c) => sanitizeMap(c.toJson()))
        .toList();

    final sanitizedAssembly = sanitizeMap(rawAssembly);

    return WorkspaceKitManifest(
      id: cleanId,
      name: cleanName,
      version: '1.0.0',
      author: author.trim().isNotEmpty ? author.trim() : 'DeepCloud User',
      description: description.trim().isNotEmpty
          ? description.trim()
          : '包含 ${ruleRefs.length} 项应用与当前界面布局配置（纯声明式，不含任何隐私凭据）',
      tags: tags,
      requiresRepo: ruleRefs.any((r) => r.source == 'repo'),
      rules: ruleRefs,
      webBundles: bundleRefs,
      autoResolveDependencies: true,
      assembly: sanitizedAssembly,
      mounts: sanitizedMounts,
      customSlots: sanitizedCustomSlots,
    );
  }

  /// 递归深度清洗：删除敏感凭据字段与本地绝对路径字符串
  static Map<String, dynamic> sanitizeMap(Map<String, dynamic> input) {
    final out = <String, dynamic>{};
    input.forEach((key, value) {
      if (_sensitiveKeyRe.hasMatch(key)) return;
      if (key == 'bundlePath' || key == 'grantedPermissions' || key == 'deniedPermissions') {
        return;
      }
      final cleaned = _sanitizeValue(value);
      if (cleaned != null) {
        out[key] = cleaned;
      }
    });
    return out;
  }

  static dynamic _sanitizeValue(dynamic value) {
    if (value == null || value is num || value is bool) return value;
    if (value is String) {
      final t = value.trim();
      if (_localPathRe.hasMatch(t) || WorkspaceKitSecurity.containsInlineSecret(t)) {
        return null;
      }
      return value;
    }
    if (value is List) {
      return value.map(_sanitizeValue).where((e) => e != null).toList();
    }
    if (value is Map) {
      return sanitizeMap(Map<String, dynamic>.from(value));
    }
    return '$value';
  }

  static String _safePublicUrl(String raw) {
    final t = raw.trim();
    return WorkspaceKitSecurity.isSafePublicUrl(t) ? t : '';
  }

  static String _slugifyId(String name) {
    final ascii = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final suffix = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    return ascii.isNotEmpty ? 'kit-$ascii' : 'kit-$suffix';
  }
}
