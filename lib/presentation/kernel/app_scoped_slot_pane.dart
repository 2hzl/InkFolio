import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/kernel/app_slot_host_scanner.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import 'slot_management_domains.dart';
import 'slot_management_row.dart';
import 'slot_management_widgets.dart';

/// 解析 `app:<appId>.<slot>` 中的应用 ID 与插槽短名
({String appId, String slotName})? parseAppScopedSlotId(String fullId) {
  if (!fullId.startsWith('app:')) return null;
  final body = fullId.substring(4);
  final dot = body.indexOf('.');
  if (dot <= 0 || dot >= body.length - 1) return null;
  return (appId: body.substring(0, dot), slotName: body.substring(dot + 1));
}

/// 合并已扫描的 `<ExtensionSlot>` 声明与已注册的 `app:*` 挂载，按 `appId` 分组
Map<String, ({String appName, List<SlotDefinitionMeta> defs})>
    collectAppScopedSlotGroups({
  required List<DeclaredAppSlotMeta> declared,
  required List<ContributedSlotDescriptor> allSlots,
}) {
  final map = <String, ({String appName, Map<String, SlotDefinitionMeta> byId})>{};

  void ensureApp(String appId, String appName) {
    map.putIfAbsent(appId, () => (appName: appName, byId: <String, SlotDefinitionMeta>{}));
  }

  for (final d in declared) {
    ensureApp(d.appId, d.appName);
    map[d.appId]!.byId[d.slotId] = SlotDefinitionMeta(
      id: d.slotId,
      label: d.slotId.substring('app:${d.appId}.'.length),
      description: d.description,
    );
  }

  for (final s in allSlots) {
    final parsed = parseAppScopedSlotId(s.slot);
    if (parsed == null) continue;
    ensureApp(parsed.appId, parsed.appId);
    map[parsed.appId]!.byId.putIfAbsent(
      s.slot,
      () => SlotDefinitionMeta(
        id: s.slot,
        label: parsed.slotName,
        description: '由插件或用户挂载引用（宿主页面可放置 <ExtensionSlot slot="${parsed.slotName}">）',
      ),
    );
  }

  final sortedKeys = map.keys.toList()
    ..sort((a, b) => map[a]!.appName.compareTo(map[b]!.appName));
  return {
    for (final k in sortedKeys)
      k: (appName: map[k]!.appName, defs: map[k]!.byId.values.toList()),
  };
}

/// 复制供其他 DSL 小程序挂载至指定 `app:<appId>.<slot>` 的 `contributes.slots` 声明片段
Future<void> copyAppSlotContributeSnippet(BuildContext context, String fullSlotId) async {
  final shortName = parseAppScopedSlotId(fullSlotId)?.slotName ?? 'plugin_panel';
  final snippet = const JsonEncoder.withIndent('  ').convert({
    'contributes': {
      'slots': [
        {
          'id': 'ext_${shortName.replaceAll('.', '_')}',
          'slot': fullSlotId,
          'label': '扩展卡片',
          'icon': 'widgets',
          'entryPage': 'home',
          'order': 10,
        },
      ],
    },
  });
  await Clipboard.setData(ClipboardData(text: snippet));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('已复制挂载到 $fullSlotId 的插件声明片段')),
  );
}

/// 「插槽管理 → 小程序」动态页签：展示全部已扫描与已引用的 `app:<appId>.<slot>` 应用专属插槽
Widget buildAppScopedSlotsPane(
  BuildContext context, {
  required List<ContributedSlotDescriptor> allSlots,
  required Map<String, int> orderMap,
  String? focusSlotId,
  bool showDevDetails = false,
  ValueChanged<bool>? onToggleDevDetails,
  required Future<void> Function(String slotId, String? uniqueKey) onSetActiveKey,
}) {
  final ext = ContributionRegistry.instance.extensions;
  final groups = collectAppScopedSlotGroups(
    declared: ext.declaredAppSlots,
    allSlots: allSlots,
  );
  final theme = Theme.of(context);
  final cs = theme.colorScheme;

  if (groups.isEmpty) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outlineVariant.withOpacity(0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.apps_outlined, size: 20, color: cs.primary),
                  const SizedBox(width: 8),
                  const Text('暂无小程序专属插槽', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '在任意 DeepPage DSL 小程序页面中添加 {"type": "ExtensionSlot", "props": {"slot": "demo_panel"}} 后，此处会自动显示并支持挂载插件、启停排序、自定义图标与快捷键。',
                style: TextStyle(fontSize: 12.5, color: theme.hintColor, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  var totalSlots = 0;
  var totalMounts = 0;
  var enabledMounts = 0;
  for (final g in groups.values) {
    totalSlots += g.defs.length;
    for (final d in g.defs) {
      final items = filterDomainSlotEntries(allSlots, d, orderMap: orderMap);
      totalMounts += items.length;
      enabledMounts += items.where((s) => ext.isSlotEnabled(s.uniqueKey)).length;
    }
  }

  return Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1200),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          SlotDomainSummaryCard(
            domain: SlotManageDomain.apps,
            totalCount: totalMounts,
            enabledCount: enabledMounts,
            slotCount: totalSlots,
            showDevDetails: showDevDetails,
            onToggleDevDetails: onToggleDevDetails ?? (_) {},
          ),
          const SizedBox(height: 14),
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
              child: Text(
                showDevDetails ? '${entry.value.appName}  ·  ${entry.key}' : entry.value.appName,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.primary),
              ),
            ),
            for (final meta in entry.value.defs) ...[
              Builder(builder: (_) {
                final items = filterDomainSlotEntries(allSlots, meta, orderMap: orderMap);
                final isFocused = focusSlotId != null && focusSlotId == meta.id;
                final isDark = theme.brightness == Brightness.dark;
                return Container(
                  key: ValueKey('app_slot_card_${meta.id}'),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: (isDark ? cs.surfaceContainer : Colors.white)
                        .withOpacity(isDark ? 0.34 : 0.46),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isFocused
                          ? cs.primary
                          : (isDark
                              ? Colors.white.withOpacity(0.08)
                              : Colors.white.withOpacity(0.76)),
                      width: isFocused ? 1.8 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: meta.label,
                                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                                        ),
                                        if (showDevDetails)
                                          TextSpan(
                                            text: '  ·  ${meta.id}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                              color: theme.hintColor,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(meta.description, style: TextStyle(fontSize: 12, color: theme.hintColor)),
                                ],
                              ),
                            ),
                            IconButton(
                              key: ValueKey('copy_app_slot_snippet_${meta.id}'),
                              icon: const Icon(Icons.code_rounded, size: 17),
                              tooltip: '复制插件挂载声明片段',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => copyAppSlotContributeSnippet(context, meta.id),
                            ),
                            TextButton.icon(
                              key: ValueKey('mount_app_slot_${meta.id}'),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('挂载'),
                              onPressed: () => showMountRuleToSlotDialog(
                                context,
                                domain: SlotManageDomain.apps,
                                presetSlotId: meta.id,
                                lockSlot: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          child: Text('暂无挂载项（点击右上角「挂载」添加扩展）', style: TextStyle(fontSize: 12.5, color: theme.hintColor)),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: SlotExtensionGrid(
                            slotName: meta.id,
                            items: items,
                            isExclusive: false,
                            activeKey: null,
                            showDevDetails: showDevDetails,
                            onAddTap: () => showMountRuleToSlotDialog(
                              context,
                              domain: SlotManageDomain.apps,
                              presetSlotId: meta.id,
                              lockSlot: true,
                            ),
                            onSetActiveKey: onSetActiveKey,
                          ),
                        ),
                    ],
                  ),
                );
              }),
            ],
            const SizedBox(height: 4),
          ],
        ],
      ),
    ),
  );
}
