import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/device/app_device_info_service.dart';
import '../../../core/device/device_profile.dart';
import 'app_update_dialog.dart';
import 'post_update_changelog_dialog.dart';

/// 应用与系统硬件诊断信息弹窗 (AppInfoDialog)
class AppInfoDialog extends StatefulWidget {
  const AppInfoDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => const AppInfoDialog(),
    );
  }

  @override
  State<AppInfoDialog> createState() => _AppInfoDialogState();
}

class _AppInfoDialogState extends State<AppInfoDialog> {
  AppDeviceInfo? _info;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await AppDeviceInfoService.instance.getDeviceInfo();
    if (mounted) {
      setState(() {
        _info = data;
        _loading = false;
      });
    }
  }

  void _copyAll() {
    if (_info == null) return;
    Clipboard.setData(ClipboardData(text: _info!.diagnosticText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已成功复制应用与设备信息到剪贴板'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(isDark ? 50 : 25),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.info_outline, color: theme.colorScheme.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      '应用与设备信息',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: _loading
                    ? const SizedBox(
                        height: 180,
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
                      )
                    : SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildHeaderBadge(theme, isDark),
                            const SizedBox(height: 14),
                            _buildInfoRow('应用版本', _info!.clientVersion),
                            _buildInfoRow('包名标识', _info!.packageName),
                            _buildInfoRow('操作系统', '${_info!.osName} ${_info!.osVersion}'),
                            _buildInfoRow('设备品牌', _info!.deviceBrand),
                            _buildInfoRow('硬件型号', _info!.deviceModel),
                            _buildInfoRow('芯片架构', _info!.architecture),
                            _buildInfoRow('设备性质', _info!.isPhysicalDevice ? '物理真机' : '仿真器 / 虚拟机'),
                            _buildInfoRow('形态判定', DeviceProfile.describeFormFactor(context)),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: theme.dividerColor.withAlpha(110)),
              const SizedBox(height: 12),
              _buildFooterActions(theme, isDark),
            ],
          ),
        ),
      ),
    );
  }

  void _openChangelog() {
    Navigator.pop(context);
    PostUpdateChangelogDialog.show(context, clientVersion: _info?.clientVersion);
  }

  void _openUpdater() {
    Navigator.pop(context);
    AppUpdateDialog.show(context);
  }

  Widget _buildFooterActions(ThemeData theme, bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 400) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _buildCompactAction(theme, isDark, Icons.new_releases_outlined, '更新日志', _openChangelog)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildCompactAction(theme, isDark, Icons.system_update_rounded, '检查更新', _openUpdater)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildCompactAction(theme, isDark, Icons.copy, '复制全部', _loading ? null : _copyAll)),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('完成'),
              ),
            ],
          );
        }
        return Row(
          children: [
            TextButton.icon(onPressed: _openChangelog, icon: const Icon(Icons.new_releases_outlined, size: 16), label: const Text('更新日志')),
            TextButton.icon(onPressed: _openUpdater, icon: const Icon(Icons.system_update_rounded, size: 16), label: const Text('检查更新')),
            TextButton.icon(onPressed: _loading ? null : _copyAll, icon: const Icon(Icons.copy, size: 16), label: const Text('复制全部')),
            const Spacer(),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('完成')),
          ],
        );
      },
    );
  }

  Widget _buildCompactAction(ThemeData theme, bool isDark, IconData icon, String label, VoidCallback? onTap) {
    final fg = onTap == null ? theme.disabledColor : theme.colorScheme.primary;
    return Material(
      color: isDark ? Colors.white.withAlpha(12) : theme.colorScheme.primary.withAlpha(14),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBadge(ThemeData theme, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? Colors.blue.withAlpha(25) : Colors.blue.withAlpha(15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.blue.withAlpha(60) : Colors.blue.withAlpha(40),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_outlined, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_info!.appName} 官方客户端 · 纯白盒中立沙箱',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface.withAlpha(200),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurface.withAlpha(140),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
