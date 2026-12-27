import 'package:flutter/material.dart';
import '../../core/config/community_support_links.dart';
import '../pages/sync/contact_link_brand_icon.dart';
import '../pages/sync/contact_us_dialog.dart';

/// 侧边栏底部快捷社区入口栏（QQ / 仓库1 / 仓库2 / TG）。
/// 展开态紧邻「+ 导入」上方以单行四枚圆角徽章展示；窄图标轨收起为单按钮弹出完整弹窗。
class HikerSidebarCommunityBar extends StatelessWidget {
  final bool compact;
  final bool iconOnly;
  final bool isDark;
  final Future<bool> Function(Uri uri)? launcherOverride;

  const HikerSidebarCommunityBar({
    super.key,
    required this.compact,
    required this.iconOnly,
    required this.isDark,
    this.launcherOverride,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hPad = iconOnly ? 4.0 : (compact ? 6.0 : 10.0);

    return ValueListenableBuilder<List<CommunityLinkItem>>(
      valueListenable: CommunitySupportLinks.contactLinksNotifier,
      builder: (context, links, _) {
        if (links.isEmpty) return const SizedBox.shrink();
        if (iconOnly) {
          return Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
            child: _buildCollapsedButton(context, theme),
          );
        }
        final showOverflow = links.length > 4;
        final visible = showOverflow ? links.take(3).toList() : links;
        final gap = compact ? 3.0 : 4.0;

        return Padding(
          key: const ValueKey('sidebar_community_bar'),
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
          child: Row(
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(
                  child: _CommunityIconChip(
                    item: visible[i],
                    compact: compact,
                    isDark: isDark,
                    launcherOverride: launcherOverride,
                  ),
                ),
              ],
              if (showOverflow) ...[
                SizedBox(width: gap),
                Expanded(child: _buildCollapsedButton(context, theme)),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCollapsedButton(BuildContext context, ThemeData theme) {
    final colors = theme.colorScheme;
    return Tooltip(
      message: '联系我们',
      child: InkWell(
        key: const ValueKey('sidebar_contact_dialog_btn'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => ContactUsDialog.show(
          context,
          launcherOverride: launcherOverride,
        ),
        child: Container(
          height: compact ? 32 : 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withOpacity(isDark ? 0.30 : 0.48),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.dividerColor.withOpacity(isDark ? 0.28 : 0.18),
              width: 0.8,
            ),
          ),
          child: Icon(
            Icons.forum_outlined,
            size: 16,
            color: theme.hintColor,
          ),
        ),
      ),
    );
  }
}

class _CommunityIconChip extends StatelessWidget {
  final CommunityLinkItem item;
  final bool compact;
  final bool isDark;
  final Future<bool> Function(Uri uri)? launcherOverride;

  const _CommunityIconChip({
    required this.item,
    required this.compact,
    required this.isDark,
    this.launcherOverride,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = ContactLinkBrandIcon.effectiveColorFor(item, isDark);
    final label = CommunitySupportLinks.compactLabelFor(item);
    final radius = compact ? 9.0 : 10.0;
    final badgeSize = compact ? 22.0 : 24.0;

    return Tooltip(
      message: '点击打开 $label（长按复制）',
      child: InkWell(
        key: ValueKey('sidebar_contact_link_${item.id}'),
        borderRadius: BorderRadius.circular(radius),
        onTap: () => CommunitySupportLinks.openExternalLink(
          context,
          url: item.url,
          label: label,
          launcherOverride: launcherOverride,
        ),
        onLongPress: () => CommunitySupportLinks.copyLink(
          context,
          url: item.url,
          label: label,
        ),
        child: Container(
          height: compact ? 32 : 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isDark
                ? theme.colorScheme.surfaceContainerHighest.withAlpha(68)
                : theme.colorScheme.surfaceContainerLowest.withAlpha(235),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: accent.withAlpha(isDark ? 92 : 62),
              width: 0.9,
            ),
          ),
          child: Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              color: accent.withAlpha(isDark ? 38 : 20),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: ContactLinkBrandIcon(
              item: item,
              size: compact ? 13 : 15,
              colorOverride: accent,
            ),
          ),
        ),
      ),
    );
  }
}
