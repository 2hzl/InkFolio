import 'package:flutter/material.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import 'slot_bento_card.dart';

export 'slot_bento_card.dart' show SlotBentoBannerCard, SlotExtensionCard;

/// 响应式插槽卡片网格：视觉单选槽自动渲染 Bento 横幅大卡，普通槽渲染毛玻璃画廊卡片
class SlotExtensionGrid extends StatelessWidget {
  final String slotName;
  final List<ContributedSlotDescriptor> items;
  final bool isExclusive;
  final String? activeKey;
  final bool showDevDetails;
  final VoidCallback? onAddTap;
  final Future<void> Function(String slotId, String? uniqueKey) onSetActiveKey;

  const SlotExtensionGrid({
    super.key,
    required this.slotName,
    required this.items,
    required this.isExclusive,
    required this.activeKey,
    this.showDevDetails = false,
    this.onAddTap,
    required this.onSetActiveKey,
  });

  @override
  Widget build(BuildContext context) {
    final ext = ContributionRegistry.instance.extensions;
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 14.0;
        final w = constraints.maxWidth;
        final cols = isExclusive
            ? (w >= 1120 ? 3 : (w >= 680 ? 2 : 1))
            : (w >= 1120 ? 4 : (w >= 820 ? 3 : (w >= 540 ? 2 : 1)));
        final rawWidth = (w - spacing * (cols - 1)) / cols;
        final cardWidth = isExclusive
            ? rawWidth.clamp(0.0, 380.0)
            : rawWidth.clamp(0.0, 360.0);
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < items.length; i++)
              SizedBox(
                width: cardWidth,
                child: isExclusive
                    ? SlotBentoBannerCard(
                        slotName: slotName,
                        items: items,
                        index: i,
                        enabled: activeKey == items[i].uniqueKey,
                        activeKey: activeKey,
                        showDevDetails: showDevDetails,
                        onSetActiveKey: onSetActiveKey,
                      )
                    : SlotExtensionCard(
                        slotName: slotName,
                        items: items,
                        index: i,
                        enabled: ext.isSlotEnabled(items[i].uniqueKey),
                        isExclusive: false,
                        activeKey: activeKey,
                        showDevDetails: showDevDetails,
                        onSetActiveKey: onSetActiveKey,
                      ),
              ),
            if (onAddTap != null)
              SizedBox(
                width: cardWidth,
                child: _SlotAddGhostCard(
                  tall: isExclusive,
                  label: isExclusive ? '添加更多可选页面' : '添加扩展到此位置',
                  onTap: onAddTap!,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SlotAddGhostCard extends StatelessWidget {
  final bool tall;
  final String label;
  final VoidCallback onTap;

  const _SlotAddGhostCard({
    this.tall = false,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: (isDark ? cs.surfaceContainer : Colors.white).withOpacity(isDark ? 0.30 : 0.42),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: tall ? 236 : 168),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: (isDark ? Colors.white : cs.primary).withOpacity(isDark ? 0.14 : 0.18),
              width: 1.1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primary.withOpacity(0.11),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(Icons.add_rounded, size: 22, color: cs.primary),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '选择已安装的小程序或规则',
                style: TextStyle(fontSize: 11.5, color: theme.hintColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
