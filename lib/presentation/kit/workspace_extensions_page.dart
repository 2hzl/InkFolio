import 'package:flutter/material.dart';
import '../../core/config/workspace_mode_preferences.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/slot_mount_models.dart';
import '../../core/kit/slot_auto_mount_helper.dart';
import '../../core/kit/workspace_kit_applier.dart';
import '../kernel/slot_bento_card.dart';
import '../kernel/slot_icon_view.dart';
import '../kernel/slot_live_preview_dialog.dart';
import '../kernel/slot_management_domains.dart';
import '../kernel/slot_management_page.dart';
import '../pages/market_page.dart';
import 'workspace_kit_preview_sheet.dart';

/// 面向 90% 普通用户的极简「界面与扩展」标准画廊：
/// - 仅保留 3 个自然场景分区：主页风格 / 音频背景 / 已装小工具；
/// - 完全隐藏空预留位置、`custom.*`、`app:*`、`entryPage` 与载体技术术语；
/// - 仅只读订阅 `WorkspaceModePreferences.freeAssemblyMode`（唯一修改源在系统设置）。
class WorkspaceExtensionsPage extends StatefulWidget {
  final VoidCallback? onOpenSystemSettings;

  const WorkspaceExtensionsPage({super.key, this.onOpenSystemSettings});

  /// 按当前全局模式智能路由：标准模式进极简画廊，自由拼装模式进完整插槽管理页
  static Future<void> openForCurrentMode(
    BuildContext context, {
    VoidCallback? onOpenSystemSettings,
    SlotManageDomain initialDomain = SlotManageDomain.home,
    String? focusSlotId,
  }) async {
    await WorkspaceModePreferences.instance.ensureLoaded();
    if (!context.mounted) return;
    if (WorkspaceModePreferences.instance.freeAssemblyMode) {
      await SlotManagementPage.open(
        context,
        initialDomain: initialDomain,
        focusSlotId: focusSlotId,
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkspaceExtensionsPage(
          onOpenSystemSettings: onOpenSystemSettings,
        ),
      ),
    );
  }

  @override
  State<WorkspaceExtensionsPage> createState() =>
      _WorkspaceExtensionsPageState();
}

class _WorkspaceExtensionsPageState extends State<WorkspaceExtensionsPage> {
  bool _hasRollback = false;

  @override
  void initState() {
    super.initState();
    UserSlotMountStore.instance.ensureLoaded();
    WorkspaceModePreferences.instance.ensureLoaded();
    _refreshRollbackFlag();
  }

  Future<void> _refreshRollbackFlag() async {
    final has = await WorkspaceKitApplier.hasRollbackSnapshot();
    if (mounted) setState(() => _hasRollback = has);
  }

  Future<void> _handleRollback() async {
    final ok = await WorkspaceKitApplier.rollbackLatest();
    await _refreshRollbackFlag();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(ok ? '已恢复上次方案前的界面布局' : '暂无可撤销的历史快照')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge([
      UserSlotMountStore.instance,
      ContributionRegistry.instance,
      WorkspaceModePreferences.instance,
    ]);
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '界面与扩展',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        actions: [
          if (_hasRollback)
            TextButton.icon(
              key: const ValueKey('ext_simple_rollback_btn'),
              icon: const Icon(Icons.undo_rounded, size: 17),
              label: const Text('撤销恢复'),
              onPressed: _handleRollback,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: FilledButton.tonalIcon(
              key: const ValueKey('ext_simple_import_kit_btn'),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: Text(isWide ? '导入开箱方案' : '导入方案', style: const TextStyle(fontSize: 12.5)),
              onPressed: () async {
                await showWorkspaceKitImportDialog(context);
                await _refreshRollbackFlag();
              },
            ),
          ),
          const SizedBox(width: 4),
          isWide
              ? TextButton.icon(
                  key: const ValueKey('ext_simple_export_kit_btn'),
                  icon: const Icon(Icons.ios_share_rounded, size: 17),
                  label: const Text('导出方案'),
                  onPressed: () => showWorkspaceKitExportDialog(context),
                )
              : IconButton(
                  key: const ValueKey('ext_simple_export_kit_btn'),
                  icon: const Icon(Icons.ios_share_rounded),
                  tooltip: '导出当前配置为开箱方案',
                  onPressed: () => showWorkspaceKitExportDialog(context),
                ),
          const SizedBox(width: 6),
        ],
      ),
      body: AnimatedBuilder(
        animation: listenable,
        builder: (context, _) {
          final ext = ContributionRegistry.instance.extensions;
          final all = ext.allRegisteredSlots;
          final homes = all.where((s) => s.slot == 'home.surface').toList();
          final audioBgs = all.where((s) => s.slot == 'player.background').toList();
          final tools = all
              .where((s) =>
                  s.slot != 'home.surface' &&
                  s.slot != 'player.background' &&
                  !s.slot.startsWith('media.pipeline.'))
              .toList();

          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                children: [
                  _buildExclusiveGallery(
                    context: context,
                    keyPrefix: 'simple_home',
                    title: '主页风格',
                    subtitle: '选择一个即可立即替换默认首页，随时可一键恢复纯净默认',
                    slotName: 'home.surface',
                    items: homes,
                    activeKey: ext.activeHomeSurfaceKey,
                    onSelect: (k) => UserSlotMountStore.instance.setActiveHomeSurface(k),
                  ),
                  const SizedBox(height: 18),
                  _buildExclusiveGallery(
                    context: context,
                    keyPrefix: 'simple_audio_bg',
                    title: '音频播放背景',
                    subtitle: '为听歌页面换上动态或沉浸式视觉背景',
                    slotName: 'player.background',
                    items: audioBgs,
                    activeKey: ext.activeAudioBackgroundKey,
                    onSelect: (k) =>
                        UserSlotMountStore.instance.setActiveAudioBackground(k),
                  ),
                  const SizedBox(height: 18),
                  _buildToolsSection(context, tools),
                  const SizedBox(height: 22),
                  _buildFreeAssemblyHintCard(context),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildExclusiveGallery({
    required BuildContext context,
    required String keyPrefix,
    required String title,
    required String subtitle,
    required String slotName,
    required List<ContributedSlotDescriptor> items,
    required String? activeKey,
    required Future<void> Function(String?) onSelect,
  }) {
    final hint = Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: hint)),
                ],
              ),
            ),
            if (activeKey != null)
              TextButton(
                key: ValueKey('${keyPrefix}_reset_btn'),
                onPressed: () => onSelect(null),
                child: const Text('恢复默认'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          _EmptyHintBox(
            text: '暂未安装可选$title，可前往规则市场或导入开箱方案一键添加',
            actionLabel: '去规则市场看看',
            onAction: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MarketPage()),
            ),
          )
        else
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (var i = 0; i < items.length; i++)
                SizedBox(
                  width: 340,
                  child: SlotBentoBannerCard(
                    slotName: slotName,
                    items: items,
                    index: i,
                    enabled: activeKey == items[i].uniqueKey,
                    activeKey: activeKey,
                    showDevDetails: false,
                    onSetActiveKey: (_, key) => onSelect(key),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildToolsSection(
    BuildContext context,
    List<ContributedSlotDescriptor> tools,
  ) {
    final ext = ContributionRegistry.instance.extensions;
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('已安装的小工具', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          '安装后自动出现在对应位置，这里只需一键开关即可控制显隐',
          style: TextStyle(fontSize: 12, color: hint),
        ),
        const SizedBox(height: 10),
        if (tools.isEmpty)
          const _EmptyHintBox(
            text: '还没有安装侧栏、播放器或浏览器小工具；导入任意开箱方案即可自动配齐',
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final desc in tools)
                SizedBox(
                  width: 340,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: ext.isSlotEnabled(desc.uniqueKey)
                            ? cs.primary.withOpacity(0.35)
                            : cs.outlineVariant.withOpacity(0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withOpacity(0.55),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: SlotIconView(
                            icon: ext.effectiveIconOf(desc),
                            size: 20,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                desc.label.isNotEmpty ? desc.label : desc.id,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '位置：${SlotAutoMountReport.friendlySlotLocation(desc.slot)}',
                                style: TextStyle(fontSize: 12, color: hint),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '预览效果',
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          onPressed: () => SlotLivePreviewDialog.show(context, desc),
                        ),
                        Switch.adaptive(
                          key: ValueKey('simple_tool_switch_${desc.uniqueKey}'),
                          value: ext.isSlotEnabled(desc.uniqueKey),
                          onChanged: (v) async {
                            ext.setSlotEnabled(desc.uniqueKey, v);
                            await UserSlotMountStore.instance.saveAssemblyState();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildFreeAssemblyHintCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    final freeMode = WorkspaceModePreferences.instance.freeAssemblyMode;
    return Container(
      key: const ValueKey('ext_simple_free_mode_hint'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow.withOpacity(0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.tune_rounded, size: 19, color: hint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              freeMode
                  ? '已开启「自由拼装模式」，可随时进入完整插槽工作台'
                  : '需要手动指定任意插槽、新建自定义区域或挂载小程序子页面？请前往「系统设置 → 开发者工具」开启自由拼装模式',
              style: TextStyle(fontSize: 12.5, color: hint),
            ),
          ),
          if (freeMode)
            TextButton(
              onPressed: () => SlotManagementPage.open(context),
              child: const Text('进入专业台'),
            )
          else if (widget.onOpenSystemSettings != null)
            TextButton(
              onPressed: widget.onOpenSystemSettings,
              child: const Text('去设置'),
            ),
        ],
      ),
    );
  }
}

class _EmptyHintBox extends StatelessWidget {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyHintBox({
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 10),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
