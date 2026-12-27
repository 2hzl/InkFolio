import 'package:flutter/material.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/slot_mount_models.dart';
import 'slot_card_primitives.dart';
import 'slot_live_preview_dialog.dart';

/// 视觉单选类插槽的 Bento 横幅预览大卡（`home.surface` / `player.background`）
class SlotBentoBannerCard extends StatelessWidget {
  final String slotName;
  final List<ContributedSlotDescriptor> items;
  final int index;
  final bool enabled;
  final String? activeKey;
  final bool showDevDetails;
  final Future<void> Function(String slotId, String? uniqueKey) onSetActiveKey;

  const SlotBentoBannerCard({
    super.key,
    required this.slotName,
    required this.items,
    required this.index,
    required this.enabled,
    required this.activeKey,
    this.showDevDetails = false,
    required this.onSetActiveKey,
  });

  @override
  Widget build(BuildContext context) {
    final meta = SlotCardMeta.from(
      slotName: slotName,
      items: items,
      index: index,
      isExclusive: true,
      showDevDetails: showDevDetails,
    );
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final isHome = slotName == 'home.surface';

    return FrostedSlotCardShell(
      enabled: enabled,
      onTap: () => onSetActiveKey(slotName, enabled ? null : meta.desc.uniqueKey),
      builder: (context, hovered) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
            child: InkWell(
              onTap: () => SlotLivePreviewDialog.show(context, meta.desc),
              child: Container(
                height: 128,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: enabled
                        ? (isHome
                            ? [cs.primary.withOpacity(0.22), cs.tertiary.withOpacity(0.16)]
                            : [const Color(0xFF6366F1).withOpacity(0.28), const Color(0xFF06B6D4).withOpacity(0.20)])
                        : [cs.surfaceContainerHighest.withOpacity(0.6), cs.surfaceContainerLow.withOpacity(0.5)],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _MiniStageWireframe(isHome: isHome, enabled: enabled),
                    ),
                    Positioned(
                      top: 10,
                      left: 12,
                      child: SlotStatusDotChip(
                        enabled ? meta.activeBadgeText : '未启用',
                        enabled ? const Color(0xFF10B981) : theme.hintColor,
                        frostedBg: true,
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 6,
                      child: Radio<String>(
                        value: meta.desc.uniqueKey,
                        groupValue: activeKey,
                        toggleable: true,
                        visualDensity: VisualDensity.compact,
                        onChanged: (val) => onSetActiveKey(slotName, val),
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(hovered ? 0.56 : 0.34),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow_rounded, size: 13, color: Colors.white),
                            SizedBox(width: 2),
                            Text(
                              '点击预览',
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                SlotSquircleIconBadge(icon: meta.effectiveIcon, enabled: enabled, size: 40),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meta.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: enabled ? cs.onSurface : theme.hintColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta.subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                      ),
                    ],
                  ),
                ),
                if (meta.shortcut != null && meta.shortcut!.isNotEmpty)
                  SlotMiniTag(meta.shortcut!, cs.primary.withOpacity(0.14), fg: cs.primary),
              ],
            ),
          ),
          if (showDevDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  SlotMiniTag(meta.sourceLabel, meta.canRemove ? cs.secondaryContainer : cs.surfaceContainerHighest),
                  SlotMiniTag(meta.carrier.label, cs.surfaceContainerHighest),
                ],
              ),
            ),
          SlotCardFooter(
            slotName: slotName,
            items: items,
            index: index,
            meta: meta,
            showDevDetails: showDevDetails,
            hovered: hovered,
          ),
        ],
      ),
    );
  }
}

/// 常规多扩展插槽的苹果风毛玻璃画廊卡片
class SlotExtensionCard extends StatelessWidget {
  final String slotName;
  final List<ContributedSlotDescriptor> items;
  final int index;
  final bool enabled;
  final bool isExclusive;
  final String? activeKey;
  final bool showDevDetails;
  final Future<void> Function(String slotId, String? uniqueKey) onSetActiveKey;

  const SlotExtensionCard({
    super.key,
    required this.slotName,
    required this.items,
    required this.index,
    required this.enabled,
    required this.isExclusive,
    required this.activeKey,
    this.showDevDetails = false,
    required this.onSetActiveKey,
  });

  @override
  Widget build(BuildContext context) {
    final meta = SlotCardMeta.from(
      slotName: slotName,
      items: items,
      index: index,
      isExclusive: isExclusive,
      showDevDetails: showDevDetails,
    );
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return FrostedSlotCardShell(
      enabled: enabled,
      onTap: isExclusive ? () => onSetActiveKey(slotName, enabled ? null : meta.desc.uniqueKey) : null,
      builder: (context, hovered) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SlotSquircleIconBadge(icon: meta.effectiveIcon, enabled: enabled, size: 44),
                    const Spacer(),
                    if (isExclusive)
                      Radio<String>(
                        value: meta.desc.uniqueKey,
                        groupValue: activeKey,
                        toggleable: true,
                        visualDensity: VisualDensity.compact,
                        onChanged: (val) => onSetActiveKey(slotName, val),
                      )
                    else
                      Transform.scale(
                        scale: 0.86,
                        alignment: Alignment.centerRight,
                        child: Switch.adaptive(
                          value: enabled,
                          onChanged: (val) =>
                              UserSlotMountStore.instance.setSlotEnabled(meta.desc.uniqueKey, val),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  meta.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: enabled ? cs.onSurface : theme.hintColor,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SlotStatusDotChip(
                      enabled ? (isExclusive ? meta.activeBadgeText : '已启用') : '未启用',
                      enabled ? const Color(0xFF10B981) : theme.hintColor,
                    ),
                    if (meta.shortcut != null && meta.shortcut!.isNotEmpty)
                      SlotMiniTag(meta.shortcut!, cs.primary.withOpacity(0.14), fg: cs.primary),
                    if (showDevDetails) ...[
                      SlotMiniTag(
                        meta.sourceLabel,
                        meta.canRemove ? cs.secondaryContainer : cs.surfaceContainerHighest,
                      ),
                      SlotMiniTag(meta.carrier.label, cs.surfaceContainerHighest),
                      if (meta.showPresentationBadge)
                        SlotMiniTag(
                          SlotPresentation.fromKey(meta.desc.presentation).label,
                          cs.tertiaryContainer,
                        ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  meta.subtitleText,
                  maxLines: showDevDetails ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: theme.hintColor, height: 1.35),
                ),
              ],
            ),
          ),
          SlotCardFooter(
            slotName: slotName,
            items: items,
            index: index,
            meta: meta,
            showDevDetails: showDevDetails,
            hovered: hovered,
          ),
        ],
      ),
    );
  }
}

class _MiniStageWireframe extends StatelessWidget {
  final bool isHome;
  final bool enabled;

  const _MiniStageWireframe({required this.isHome, required this.enabled});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = enabled ? cs.primary.withOpacity(0.28) : cs.onSurface.withOpacity(0.08);
    if (isHome) {
      return Center(
        child: Container(
          width: 128,
          height: 58,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.55),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withOpacity(0.8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.only(right: 3),
                      decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Expanded(
                        child: Container(
                          margin: EdgeInsets.only(right: i < 2 ? 4 : 0),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.5),
              border: Border.all(color: accent, width: 4),
            ),
            child: Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(width: 58, height: 6, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(9))),
              const SizedBox(height: 6),
              Container(width: 40, height: 5, decoration: BoxDecoration(color: accent.withOpacity(0.65), borderRadius: BorderRadius.circular(9))),
              const SizedBox(height: 6),
              Container(width: 48, height: 5, decoration: BoxDecoration(color: accent.withOpacity(0.45), borderRadius: BorderRadius.circular(9))),
            ],
          ),
        ],
      ),
    );
  }
}
