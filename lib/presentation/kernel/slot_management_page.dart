import 'package:flutter/material.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/custom_slot_models.dart';
import '../../core/kernel/slot_mount_models.dart';
import 'app_scoped_slot_pane.dart';
import 'custom_slot_dialogs.dart';
import 'slot_appearance_dialog.dart';
import 'slot_management_dialogs.dart';
import 'slot_management_domains.dart';
import 'slot_management_row.dart';
import 'slot_management_widgets.dart';
import 'slot_segmented_tab_bar.dart';

/// 独立「插槽管理」页面：按域整理、默认精简新手视图、空槽折叠与按需开启开发者详情
class SlotManagementPage extends StatefulWidget {
  final SlotManageDomain initialDomain;
  final String? focusSlotId;

  const SlotManagementPage({
    super.key,
    this.initialDomain = SlotManageDomain.home,
    this.focusSlotId,
  });

  static Future<void> open(
    BuildContext context, {
    SlotManageDomain initialDomain = SlotManageDomain.home,
    String? focusSlotId,
  }) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SlotManagementPage(
            initialDomain: initialDomain,
            focusSlotId: focusSlotId,
          ),
        ),
      );

  @override
  State<SlotManagementPage> createState() => _SlotManagementPageState();
}

class _SlotManagementPageState extends State<SlotManagementPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _showDevDetails = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: SlotManageDomain.values.length,
      vsync: this,
      initialIndex: widget.initialDomain.index,
    )..addListener(_onTabChanged);
    UserCustomSlotStore.instance.ensureLoaded();
    UserSlotMountStore.instance.ensureLoaded();
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging && mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  SlotManageDomain get _currentDomain => SlotManageDomain.values[_tabController.index];

  bool _isExclusiveSlot(String slotId) =>
      slotId == 'home.surface' || slotId == 'player.background';

  String? _activeKeyFor(String slotId) {
    final ext = ContributionRegistry.instance.extensions;
    if (slotId == 'home.surface') return ext.activeHomeSurfaceKey;
    if (slotId == 'player.background') return ext.activeAudioBackgroundKey;
    return null;
  }

  Future<void> _setActiveKeyFor(String slotId, String? uniqueKey) {
    if (slotId == 'home.surface') {
      return UserSlotMountStore.instance.setActiveHomeSurface(uniqueKey);
    }
    return UserSlotMountStore.instance.setActiveAudioBackground(uniqueKey);
  }

  String? _presetMediaTypeFor(SlotManageDomain domain) => switch (domain) {
        SlotManageDomain.videoPlayer => 'video',
        SlotManageDomain.audioPlayer => 'audio',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge([
      UserCustomSlotStore.instance,
      UserSlotMountStore.instance,
      ContributionRegistry.instance,
    ]);
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final canMutate = _currentDomain != SlotManageDomain.mediaPipeline &&
        _currentDomain != SlotManageDomain.apps;

    return Scaffold(
      extendBodyBehindAppBar: false,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          '插槽管理',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.2),
        ),
        actions: [
          if (canMutate)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: FilledButton.tonalIcon(
                key: const ValueKey('slot_page_mount_rule_btn'),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('挂载规则', style: TextStyle(fontSize: 12.5)),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => showMountRuleToSlotDialog(
                  context,
                  domain: _currentDomain,
                  presetMediaType: _presetMediaTypeFor(_currentDomain),
                ),
              ),
            ),
          if (canMutate) ...[
            const SizedBox(width: 4),
            isWide
                ? TextButton.icon(
                    key: const ValueKey('slot_page_create_custom_btn'),
                    icon: const Icon(Icons.dashboard_customize_outlined, size: 17),
                    label: const Text('自定义'),
                    onPressed: () => showCustomSlotEditDialog(context, initialDomain: _currentDomain),
                  )
                : IconButton(
                    key: const ValueKey('slot_page_create_custom_btn'),
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    tooltip: '新建自定义插槽',
                    onPressed: () => showCustomSlotEditDialog(context, initialDomain: _currentDomain),
                  ),
          ],
          isWide
              ? TextButton.icon(
                  key: const ValueKey('slot_page_import_bundle_btn'),
                  icon: const Icon(Icons.folder_zip_outlined, size: 17),
                  label: const Text('导入包'),
                  onPressed: () => importWebBundleWithFeedback(context),
                )
              : IconButton(
                  key: const ValueKey('slot_page_import_bundle_btn'),
                  icon: const Icon(Icons.folder_zip_outlined),
                  tooltip: '导入扩展包 (.zip)',
                  onPressed: () => importWebBundleWithFeedback(context),
                ),
          IconButton(
            key: const ValueKey('slot_page_help_btn'),
            icon: const Icon(Icons.help_outline_rounded, size: 20),
            tooltip: '新手说明',
            onPressed: () => showSlotBeginnerGuideDialog(context),
          ),
          const SizedBox(width: 8),
        ],
        bottom: buildSlotSegmentedTabBar(context, controller: _tabController),
      ),
      body: AnimatedBuilder(
        animation: listenable,
        builder: (context, _) {
          final ext = ContributionRegistry.instance.extensions;
          final allSlots = ext.allRegisteredSlots;
          final rawOrder = ext.exportAssembly()['slotOrder'];
          final orderMap = rawOrder is Map
              ? rawOrder.map((k, v) => MapEntry('$k', int.tryParse('$v') ?? 100))
              : const <String, int>{};

          return TabBarView(
            controller: _tabController,
            children: [
              for (final domain in SlotManageDomain.values)
                domain == SlotManageDomain.apps
                    ? buildAppScopedSlotsPane(
                        context,
                        allSlots: allSlots,
                        orderMap: orderMap,
                        focusSlotId: widget.focusSlotId,
                        showDevDetails: _showDevDetails,
                        onToggleDevDetails: (v) => setState(() => _showDevDetails = v),
                        onSetActiveKey: _setActiveKeyFor,
                      )
                    : _buildDomainPane(context, domain, allSlots, orderMap),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDomainPane(
    BuildContext context,
    SlotManageDomain domain,
    List<ContributedSlotDescriptor> allSlots,
    Map<String, int> orderMap,
  ) {
    final customSlots = UserCustomSlotStore.instance.slotsForDomain(domain.name);
    final defs = <SlotDefinitionMeta>[
      ...kSlotDomainDefinitions[domain]!,
      for (final cs in customSlots)
        SlotDefinitionMeta(
          id: cs.id,
          label: '${cs.label}（自定义）',
          description: cs.description.isNotEmpty
              ? cs.description
              : '允许载体：${cs.allowedCarriers.map((c) => c.label).join(' / ')}',
        ),
    ];
    final ext = ContributionRegistry.instance.extensions;
    var totalCount = 0;
    var enabledCount = 0;
    final activeGroups = <({SlotDefinitionMeta meta, List<ContributedSlotDescriptor> items})>[];
    final unusedDefs = <SlotDefinitionMeta>[];

    for (final def in defs) {
      final items = filterDomainSlotEntries(allSlots, def, orderMap: orderMap);
      totalCount += items.length;
      if (_isExclusiveSlot(def.id)) {
        final activeKey = _activeKeyFor(def.id);
        enabledCount += (activeKey != null && items.any((s) => s.uniqueKey == activeKey)) ? 1 : 0;
      } else {
        enabledCount += items.where((s) => ext.isSlotEnabled(s.uniqueKey)).length;
      }
      final mustExpand = domain == SlotManageDomain.mediaPipeline ||
          def.id.startsWith('custom.') ||
          def.id == widget.focusSlotId ||
          items.isNotEmpty;
      if (mustExpand) {
        activeGroups.add((meta: def, items: items));
      } else {
        unusedDefs.add(def);
      }
    }

    final extraChip = domain == SlotManageDomain.browser
        ? ActionChip(
            key: const ValueKey('browser_devtools_shortcut_chip'),
            avatar: const Icon(Icons.keyboard_outlined, size: 14),
            label: Text(
              '调试键：${ext.effectiveBrowserDevToolsShortcut() ?? '无'}',
              style: const TextStyle(fontSize: 11.5),
            ),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onPressed: () => showBrowserDevToolsShortcutDialog(context),
          )
        : null;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            SlotDomainSummaryCard(
              domain: domain,
              totalCount: totalCount,
              enabledCount: enabledCount,
              slotCount: defs.length,
              showDevDetails: _showDevDetails,
              onToggleDevDetails: (v) => setState(() => _showDevDetails = v),
              extraChip: extraChip,
            ),
            const SizedBox(height: 14),
            if (activeGroups.isEmpty) ...[
              _buildEmptyDomainHint(context, domain),
              const SizedBox(height: 12),
            ] else
              for (final grp in activeGroups) ...[
                _buildSlotSection(context, domain, grp.meta, grp.items),
                const SizedBox(height: 14),
              ],
            if (unusedDefs.isNotEmpty)
              SlotUnusedSectionCard(
                domain: domain,
                unusedSlots: unusedDefs,
                showDevDetails: _showDevDetails,
                onMount: (meta) => showMountRuleToSlotDialog(
                  context,
                  domain: domain,
                  presetSlotId: meta.id,
                  presetMediaType: _presetMediaTypeFor(domain),
                  lockSlot: true,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyDomainHint(BuildContext context, SlotManageDomain domain) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          Icon(domain.icon, size: 28, color: theme.hintColor.withOpacity(0.7)),
          const SizedBox(height: 8),
          const Text('这里还没有添加扩展', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '点击下方按钮挂载已安装的小程序，或从右上角导入 .zip 扩展包',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('添加第一个扩展'),
            onPressed: () => showMountRuleToSlotDialog(
              context,
              domain: domain,
              presetMediaType: _presetMediaTypeFor(domain),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlotSection(
    BuildContext context,
    SlotManageDomain domain,
    SlotDefinitionMeta meta,
    List<ContributedSlotDescriptor> items,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final showIdSuffix = _showDevDetails || meta.id.startsWith('custom.');

    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: (isDark ? cs.surfaceContainer : Colors.white).withOpacity(isDark ? 0.34 : 0.46),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.08) : Colors.white.withOpacity(0.76),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 8, 9),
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
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                            if (showIdSuffix)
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
                if (meta.id.startsWith('custom.'))
                  Builder(builder: (_) {
                    final def = UserCustomSlotStore.instance.findById(meta.id);
                    if (def == null) return const SizedBox.shrink();
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('copy_custom_slot_dsl_${def.id}'),
                          icon: const Icon(Icons.code_rounded, size: 17),
                          tooltip: '复制 DSL 嵌入代码',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => copyCustomSlotDslSnippet(context, def.id),
                        ),
                        buildCustomSlotActionMenu(
                          context: context,
                          def: def,
                          onEdit: () => showCustomSlotEditDialog(
                            context,
                            initialDomain: domain,
                            existing: def,
                          ),
                          onToggleVisible: () => UserCustomSlotStore.instance.setEnabled(def.id, !def.enabled),
                          onDelete: () => UserCustomSlotStore.instance.removeCustomSlot(def.id),
                        ),
                      ],
                    );
                  }),
                if (_isExclusiveSlot(meta.id) && _activeKeyFor(meta.id) != null)
                  TextButton(
                    onPressed: () => _setActiveKeyFor(meta.id, null),
                    child: const Text('恢复默认'),
                  ),
                if (domain != SlotManageDomain.mediaPipeline)
                  TextButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('挂载'),
                    onPressed: () => showMountRuleToSlotDialog(
                      context,
                      domain: domain,
                      presetSlotId: meta.id,
                      presetMediaType: _presetMediaTypeFor(domain),
                      lockSlot: true,
                    ),
                  ),
              ],
            ),
          ),
          if (domain == SlotManageDomain.mediaPipeline)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Text(
                '仅展示已通过规则声明的流变换算子；请于规则或 URL 中使用 #pipe=<id> 显式启用',
                style: TextStyle(fontSize: 11.5, color: cs.primary),
              ),
            ),
          const Divider(height: 1),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Text(
                '暂无挂载项',
                style: TextStyle(fontSize: 12.5, color: theme.hintColor),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(14),
              child: SlotExtensionGrid(
                slotName: meta.id,
                items: items,
                isExclusive: _isExclusiveSlot(meta.id),
                activeKey: _activeKeyFor(meta.id),
                showDevDetails: _showDevDetails,
                onAddTap: domain == SlotManageDomain.mediaPipeline
                    ? null
                    : () => showMountRuleToSlotDialog(
                          context,
                          domain: domain,
                          presetSlotId: meta.id,
                          presetMediaType: _presetMediaTypeFor(domain),
                          lockSlot: true,
                        ),
                onSetActiveKey: _setActiveKeyFor,
              ),
            ),
        ],
      ),
    );
  }
}
