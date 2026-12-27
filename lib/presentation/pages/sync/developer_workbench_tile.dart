import 'package:flutter/material.dart';
import '../../../core/config/workspace_mode_preferences.dart';
import '../../../core/device/device_profile.dart';
import '../../components/tv_focusable_card.dart';
import '../market_page.dart';
import '../workbench/code_workbench_page.dart';

/// 设置页底部的「开发者模式与工作台」区块（唯一权威开关，受登录态门禁保护）
class DeveloperWorkbenchTile extends StatefulWidget {
  final bool isDark;

  const DeveloperWorkbenchTile({super.key, required this.isDark});

  @override
  State<DeveloperWorkbenchTile> createState() => _DeveloperWorkbenchTileState();
}

class _DeveloperWorkbenchTileState extends State<DeveloperWorkbenchTile> {
  @override
  void initState() {
    super.initState();
    WorkspaceModePreferences.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTv = DeviceProfile.isTv(context);

    return AnimatedBuilder(
      animation: WorkspaceModePreferences.instance,
      builder: (context, _) {
        final devEnabled = WorkspaceModePreferences.instance.developerMode;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DeveloperModeSwitchTile(isDark: widget.isDark, enabled: devEnabled),
            if (devEnabled) ...[
              const SizedBox(height: 10),
              TvFocusable(
                borderRadius: BorderRadius.circular(14),
                scaleMultiplier: isTv ? 1.03 : 1.01,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('代码编译工作台')),
                      body: CodeWorkbenchPage(
                        onOpenMarket: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const MarketPage()),
                        ),
                      ),
                    ),
                  ),
                ),
                builder: (context, isFocused) {
                  final cardBg = isFocused
                      ? (widget.isDark
                          ? theme.colorScheme.primary.withAlpha(55)
                          : theme.colorScheme.primaryContainer.withAlpha(160))
                      : (widget.isDark ? theme.colorScheme.surface : Colors.white);
                  final cardBorder = isFocused
                      ? Border.all(
                          color: theme.colorScheme.primary,
                          width: isTv ? 2.5 : 2.0,
                        )
                      : Border.all(
                          color: widget.isDark
                              ? Colors.white12
                              : Colors.grey.withAlpha(50),
                          width: 1.0,
                        );

                  return Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isTv ? 20 : 16,
                      vertical: isTv ? 16 : 14,
                    ),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: cardBorder,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(isTv ? 12 : 10),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.withAlpha(isFocused ? 50 : 25),
                            borderRadius: BorderRadius.circular(isTv ? 12 : 10),
                          ),
                          child: Icon(
                            Icons.terminal_rounded,
                            color: Colors.blueGrey,
                            size: isTv ? 26 : 22,
                          ),
                        ),
                        SizedBox(width: isTv ? 16 : 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '代码编译工作台 (IDE)',
                                style: TextStyle(
                                  fontSize: isTv ? 16 : 14.5,
                                  fontWeight: isFocused
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '多语言代码调试、运行与编译器环境配置',
                                style: TextStyle(
                                  fontSize: isTv ? 13 : 12,
                                  color:
                                      theme.colorScheme.onSurface.withAlpha(140),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.withAlpha(24),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            '开发者',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.blueGrey,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class _DeveloperModeSwitchTile extends StatelessWidget {
  final bool isDark;
  final bool enabled;

  const _DeveloperModeSwitchTile({
    required this.isDark,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? cs.surface : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enabled
              ? cs.primary.withAlpha(110)
              : (isDark ? Colors.white12 : Colors.grey.withAlpha(50)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.primary.withAlpha(24),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.dashboard_customize_rounded,
              color: cs.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '开发者模式',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  enabled
                      ? '已开启：已解锁侧栏开发者专区（能力底座、源管理、插槽台、工作台）与代码工作台'
                      : '默认关闭：保持极简纯净界面；开启后解锁能力底座、源管理、完整插槽台与开发者工具',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withAlpha(145),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            key: const ValueKey('settings_free_assembly_mode_switch'),
            value: enabled,
            onChanged: (v) =>
                WorkspaceModePreferences.instance.setDeveloperMode(v),
          ),
        ],
      ),
    );
  }
}
