import 'package:flutter/material.dart';
import '../../../core/config/workspace_mode_preferences.dart';
import '../../../core/device/device_profile.dart';
import '../../components/tv_focusable_card.dart';
import '../../kit/workspace_extensions_page.dart';

/// 设置页「外观与偏好」中的「界面与扩展」入口卡片（普通用户进极简画廊，开发者进插槽台）。
class WorkspaceExtensionsSettingsTile extends StatelessWidget {
  final bool isDark;

  const WorkspaceExtensionsSettingsTile({super.key, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isTv = DeviceProfile.isTv(context);

    return AnimatedBuilder(
      animation: WorkspaceModePreferences.instance,
      builder: (context, _) {
        final devMode = WorkspaceModePreferences.instance.developerMode;
        return TvFocusable(
          key: const ValueKey('settings_workspace_extensions_tile'),
          borderRadius: BorderRadius.circular(14),
          scaleMultiplier: isTv ? 1.03 : 1.01,
          onTap: () => WorkspaceExtensionsPage.openForCurrentMode(context),
          builder: (context, isFocused) => Container(
            padding: EdgeInsets.symmetric(
              horizontal: isTv ? 20 : 16,
              vertical: isTv ? 16 : 14,
            ),
            decoration: BoxDecoration(
              color: isFocused
                  ? (isDark
                      ? cs.primary.withAlpha(55)
                      : cs.primaryContainer.withAlpha(160))
                  : (isDark ? cs.surface : Colors.white),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isFocused
                    ? cs.primary
                    : (isDark ? Colors.white12 : Colors.grey.withAlpha(50)),
                width: isFocused ? (isTv ? 2.5 : 2.0) : 1.0,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(isTv ? 12 : 10),
                  decoration: BoxDecoration(
                    color: cs.primary.withAlpha(isFocused ? 50 : 24),
                    borderRadius: BorderRadius.circular(isTv ? 12 : 10),
                  ),
                  child: Icon(
                    Icons.auto_awesome_mosaic_outlined,
                    color: cs.primary,
                    size: isTv ? 26 : 22,
                  ),
                ),
                SizedBox(width: isTv ? 16 : 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        devMode ? '界面与扩展（插槽台）' : '界面与扩展',
                        style: TextStyle(
                          fontSize: isTv ? 16 : 14.5,
                          fontWeight:
                              isFocused ? FontWeight.bold : FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        devMode
                            ? '开发者模式：管理完整 6 域 22 槽与自定义挂载'
                            : '自定义主页风格、音频背景与已装小工具',
                        style: TextStyle(
                          fontSize: isTv ? 13 : 12,
                          color: cs.onSurface.withAlpha(140),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: theme.hintColor),
              ],
            ),
          ),
        );
      },
    );
  }
}
