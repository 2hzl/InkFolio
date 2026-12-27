import 'package:flutter/material.dart';
import '../../core/kernel/custom_slot_models.dart';
import 'slot_management_domains.dart';

/// 面向初学者的各域通俗说明
String friendlyDomainSubtitle(SlotManageDomain domain) => switch (domain) {
      SlotManageDomain.home => '选择启动时默认打开的首页（同时只能选 1 个）',
      SlotManageDomain.sidebar => '控制左侧导航里出现的额外工具，打开开关就能用',
      SlotManageDomain.videoPlayer => '给视频播放器添加侧栏面板、浮层或底部快捷按钮',
      SlotManageDomain.audioPlayer => '更换听歌背景皮肤，或在播放舞台添加小工具',
      SlotManageDomain.browser => '给墨海浏览器地址栏或新标签页添加扩展工具',
      SlotManageDomain.apps => '管理某个小程序内部预留的扩展位置',
      SlotManageDomain.mediaPipeline => '只读视图：查看规则声明的流处理组件（需手动绑定启用）',
    };

/// 顶部简洁域汇总卡片（含启用计数、可选浏览器调试键与「开发者详情」开关）
class SlotDomainSummaryCard extends StatelessWidget {
  final SlotManageDomain domain;
  final int totalCount;
  final int enabledCount;
  final int slotCount;
  final bool showDevDetails;
  final ValueChanged<bool> onToggleDevDetails;
  final Widget? extraChip;

  const SlotDomainSummaryCard({
    super.key,
    required this.domain,
    required this.totalCount,
    required this.enabledCount,
    required this.slotCount,
    required this.showDevDetails,
    required this.onToggleDevDetails,
    this.extraChip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pills = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _statPill(
          '已启用 $enabledCount',
          enabledCount > 0
              ? const Color(0xFF10B981).withOpacity(0.14)
              : cs.surfaceContainerHighest,
          enabledCount > 0 ? const Color(0xFF059669) : theme.hintColor,
        ),
        _statPill('共 $totalCount 项', cs.surfaceContainerHighest, cs.onSurfaceVariant),
        if (showDevDetails)
          _statPill('$slotCount 个插槽位', cs.surfaceContainerHighest, theme.hintColor),
        if (extraChip != null) extraChip!,
        FilterChip(
          key: const ValueKey('slot_page_dev_details_chip'),
          avatar: Icon(
            Icons.code_rounded,
            size: 14,
            color: showDevDetails ? cs.primary : theme.hintColor,
          ),
          label: const Text('开发者详情', style: TextStyle(fontSize: 11.5)),
          selected: showDevDetails,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onSelected: onToggleDevDetails,
        ),
      ],
    );

    final headerInfo = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: cs.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(domain.icon, size: 18, color: cs.primary),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${domain.label}扩展',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 1),
              Text(
                friendlyDomainSubtitle(domain),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: theme.hintColor),
              ),
            ],
          ),
        ),
      ],
    );

    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: (isDark ? cs.surfaceContainer : Colors.white).withOpacity(isDark ? 0.42 : 0.56),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.08) : Colors.white.withOpacity(0.75),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.14 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 720) {
            return Row(
              children: [
                Expanded(child: headerInfo),
                const SizedBox(width: 12),
                pills,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              headerInfo,
              const SizedBox(height: 10),
              pills,
            ],
          );
        },
      ),
    );
  }

  Widget _statPill(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(
          text,
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg),
        ),
      );
}

/// 折叠收纳未挂载的预留插槽，避免大量空卡片干扰初学者视野
class SlotUnusedSectionCard extends StatefulWidget {
  final SlotManageDomain domain;
  final List<SlotDefinitionMeta> unusedSlots;
  final bool showDevDetails;
  final ValueChanged<SlotDefinitionMeta> onMount;

  const SlotUnusedSectionCard({
    super.key,
    required this.domain,
    required this.unusedSlots,
    required this.showDevDetails,
    required this.onMount,
  });

  @override
  State<SlotUnusedSectionCard> createState() => _SlotUnusedSectionCardState();
}

class _SlotUnusedSectionCardState extends State<SlotUnusedSectionCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: (isDark ? cs.surfaceContainer : Colors.white).withOpacity(isDark ? 0.34 : 0.48),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.07) : Colors.white.withOpacity(0.72),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('slot_unused_toggle_${widget.domain.name}'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 17,
                    color: theme.hintColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '未使用的预留位置（${widget.unusedSlots.length} 个）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    _expanded ? '收起' : '展开按需添加',
                    style: TextStyle(fontSize: 12, color: cs.primary),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 18,
                    color: cs.primary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const spacing = 10.0;
                  final w = constraints.maxWidth;
                  final cols = w >= 820 ? 3 : (w >= 500 ? 2 : 1);
                  final cardW = (w - spacing * (cols - 1)) / cols;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final slot in widget.unusedSlots)
                        SizedBox(
                          width: cardW,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow.withOpacity(0.75),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: cs.outlineVariant.withOpacity(0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.widgets_outlined, size: 16, color: theme.hintColor),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        widget.showDevDetails ? '${slot.label}  ·  ${slot.id}' : slot.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  slot.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: theme.hintColor, height: 1.35),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.tonalIcon(
                                    icon: const Icon(Icons.add_rounded, size: 15),
                                    label: const Text('挂载', style: TextStyle(fontSize: 12)),
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                    ),
                                    onPressed: () => widget.onMount(slot),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 面向初学者的「插槽是什么」三步说明弹窗
Future<void> showSlotBeginnerGuideDialog(BuildContext context) {
  Widget step(BuildContext ctx, String numText, String title, String desc) {
    final cs = Theme.of(ctx).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              numText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(desc, style: TextStyle(fontSize: 12, color: Theme.of(ctx).hintColor, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.lightbulb_outline_rounded, size: 20),
          SizedBox(width: 8),
          Text('什么是插槽？', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '插槽就是软件预留的“扩展口”。你可以按需打开、排序或移除插件，不用时关掉开关即可。',
              style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).hintColor, height: 1.45),
            ),
            const SizedBox(height: 14),
            step(ctx, '1', '开关控制', '打开右侧开关即立即出现在对应位置（主页与播放背景同时只能选 1 个）。'),
            step(ctx, '2', '添加扩展', '点右上角「挂载规则」把已装小程序放到指定位置，或点「导入包」装入 .zip 扩展包。'),
            step(ctx, '3', '个性化与排序', '点调色板图标可换图标和快捷键；多项扩展可通过右侧「⋮」菜单上移/下移。'),
            step(ctx, '4', '进阶视图', '需要看技术标识、载体类型或过滤条件时，打开顶部「开发者详情」开关即可。'),
          ],
        ),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('知道了')),
      ],
    ),
  );
}

/// 自定义插槽头部紧凑菜单（收纳编辑 / 显示隐藏 / 删除）
Widget buildCustomSlotActionMenu({
  required BuildContext context,
  required CustomSlotDefinition def,
  required VoidCallback onEdit,
  required VoidCallback onToggleVisible,
  required VoidCallback onDelete,
}) =>
    PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: const Icon(Icons.more_vert_rounded, size: 18),
      padding: EdgeInsets.zero,
      onSelected: (val) {
        if (val == 'edit') onEdit();
        if (val == 'toggle') onToggleVisible();
        if (val == 'delete') onDelete();
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('编辑自定义插槽')),
        PopupMenuItem(value: 'toggle', child: Text(def.enabled ? '停用此插槽' : '启用此插槽')),
        const PopupMenuItem(
          value: 'delete',
          child: Text('删除此插槽', style: TextStyle(color: Colors.red)),
        ),
      ],
    );
