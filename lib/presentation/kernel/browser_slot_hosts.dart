import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/custom_slot_models.dart';
import '../../core/kernel/host_slot_context_hub.dart';
import '../../core/kernel/slot_mount_models.dart';
import '../../core/kernel/slot_shortcut_codec.dart';
import 'kernel_slot_action_runner.dart';
import 'slot_carrier_host.dart';
import 'slot_icon_view.dart';

/// 浏览器扩展停靠方位（对齐成熟桌面浏览器 DevTools：右侧停靠 / 底部停靠）
enum BrowserSlotDockPosition { right, bottom }

/// 合并 `browser.toolbar` 与归属 `browser` 域的已启用 `custom.*` 插槽（去重并按 `order` 排序）
List<ContributedSlotDescriptor> resolveBrowserToolbarSlots() {
  final ext = ContributionRegistry.instance.extensions;
  final seen = <String>{};
  final merged = <ContributedSlotDescriptor>[];
  final customItems = <ContributedSlotDescriptor>[
    for (final cs in UserCustomSlotStore.instance.slotsForDomain(CustomSlotDomainKey.browser.key))
      if (cs.enabled) ...ext.resolveSlot(cs.id),
  ];
  for (final item in [...ext.resolveSlot('browser.toolbar'), ...customItems]) {
    if (seen.add(item.uniqueKey)) merged.add(item);
  }
  merged.sort((a, b) => ext
      .effectiveOrderOf(a.uniqueKey, a.order)
      .compareTo(ext.effectiveOrderOf(b.uniqueKey, b.order)));
  return merged;
}

/// 墨海浏览器顶栏/底栏扩展按钮组（未挂载任何扩展时返回 `SizedBox.shrink()` 零占位）
class BrowserToolbarSlotButtons extends StatelessWidget {
  final String? activeSlotKey;
  final ValueChanged<ContributedSlotDescriptor> onTogglePanel;
  final Color? iconColor;

  const BrowserToolbarSlotButtons({
    super.key,
    this.activeSlotKey,
    required this.onTogglePanel,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge([
      ContributionRegistry.instance,
      UserCustomSlotStore.instance,
    ]);
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final slots = resolveBrowserToolbarSlots();
        if (slots.isEmpty) return const SizedBox.shrink();
        final primary = Theme.of(context).colorScheme.primary;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final desc in slots)
              Builder(builder: (_) {
                final ext = ContributionRegistry.instance.extensions;
                final effIcon = ext.effectiveIconOf(desc);
                final sc = ext.effectiveShortcutOf(desc.uniqueKey, authorDefault: desc.shortcut);
                final baseLabel = desc.label.isNotEmpty ? desc.label : desc.providerId;
                return IconButton(
                  key: ValueKey('browser_slot_btn_${desc.uniqueKey}'),
                  icon: SlotIconView(
                    icon: effIcon,
                    size: 19,
                    color: desc.uniqueKey == activeSlotKey ? primary : iconColor,
                  ),
                  tooltip: SlotShortcutCodec.formatWithShortcut(baseLabel, sc),
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () {
                    if (SlotCarrier.fromKey(desc.carrier) == SlotCarrier.action) {
                      runKernelSlotActions(context, desc);
                    } else {
                      onTogglePanel(desc);
                    }
                  },
                );
              }),
          ],
        );
      },
    );
  }
}

/// 浏览器扩展停靠/抽屉面板（支持 DSL / WebBundle / 海阔载体，注入实时 URL/标题与 `host` 快照）
class BrowserSlotDockPanel extends StatelessWidget {
  final ContributedSlotDescriptor descriptor;
  final String currentUrl;
  final String currentTitle;
  final VoidCallback onClose;
  final BrowserSlotDockPosition dockPosition;
  final VoidCallback? onToggleDockPosition;

  const BrowserSlotDockPanel({
    super.key,
    required this.descriptor,
    required this.currentUrl,
    required this.currentTitle,
    required this.onClose,
    this.dockPosition = BrowserSlotDockPosition.right,
    this.onToggleDockPosition,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ctx = <String, dynamic>{
      'surface': 'browser',
      'url': currentUrl,
      'title': currentTitle,
      'host': HostSlotContextHub.instance.buildHostSnapshot(),
    };
    final borderSide = BorderSide(color: cs.outlineVariant.withOpacity(0.55));
    return Material(
      color: cs.surface,
      child: Container(
        decoration: BoxDecoration(
          border: dockPosition == BrowserSlotDockPosition.bottom
              ? Border(top: borderSide)
              : Border(left: borderSide),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(
                children: [
                  SlotIconView(
                    icon: ContributionRegistry.instance.extensions.effectiveIconOf(descriptor),
                    size: 17,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      descriptor.label.isNotEmpty ? descriptor.label : descriptor.providerId,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onToggleDockPosition != null)
                    IconButton(
                      key: const ValueKey('browser_slot_dock_toggle'),
                      icon: Icon(
                        dockPosition == BrowserSlotDockPosition.right
                            ? Icons.horizontal_split_rounded
                            : Icons.vertical_split_rounded,
                        size: 18,
                      ),
                      tooltip: '切换停靠位置（右侧 / 底部）',
                      visualDensity: VisualDensity.compact,
                      onPressed: onToggleDockPosition,
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: '关闭扩展面板',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SlotCarrierHost(
                descriptor: descriptor,
                readOnlyContext: ctx,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 可拖拽调尺寸、支持右侧/底部切换与 `F12` 快捷键的成熟浏览器 DevTools 停靠布局
class BrowserResizableSlotLayout extends StatefulWidget {
  final Widget browserBody;
  final ContributedSlotDescriptor? activeSlot;
  final String currentUrl;
  final String currentTitle;
  final VoidCallback onCloseSlot;
  final VoidCallback onShortcutToggle;
  final ValueChanged<ContributedSlotDescriptor>? onToggleSpecificSlot;

  const BrowserResizableSlotLayout({
    super.key,
    required this.browserBody,
    required this.activeSlot,
    required this.currentUrl,
    required this.currentTitle,
    required this.onCloseSlot,
    required this.onShortcutToggle,
    this.onToggleSpecificSlot,
  });

  @override
  State<BrowserResizableSlotLayout> createState() => _BrowserResizableSlotLayoutState();
}

class _BrowserResizableSlotLayoutState extends State<BrowserResizableSlotLayout> {
  BrowserSlotDockPosition _dockPosition = BrowserSlotDockPosition.right;
  double _rightWidth = 440.0;
  double _bottomHeight = 320.0;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    super.dispose();
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final captured = SlotShortcutCodec.fromKeyEvent(event);
    if (captured == null) return false;
    final editing = SlotShortcutCodec.isEditableTextFocused();
    if (editing && SlotShortcutCodec.requiresNonEditableFocus(captured)) return false;

    final ext = ContributionRegistry.instance.extensions;
    for (final slot in resolveBrowserToolbarSlots()) {
      final sc = ext.effectiveShortcutOf(slot.uniqueKey, authorDefault: slot.shortcut);
      if (sc != null && sc == captured) {
        if (SlotCarrier.fromKey(slot.carrier) == SlotCarrier.action) {
          runKernelSlotActions(context, slot);
        } else if (widget.onToggleSpecificSlot != null) {
          widget.onToggleSpecificSlot!(slot);
        } else {
          widget.onShortcutToggle();
        }
        return true;
      }
    }
    final devKey = ext.effectiveBrowserDevToolsShortcut();
    if (devKey != null && devKey == captured) {
      widget.onShortcutToggle();
      return true;
    }
    return false;
  }

  void _toggleDock() => setState(() {
        _dockPosition = _dockPosition == BrowserSlotDockPosition.right
            ? BrowserSlotDockPosition.bottom
            : BrowserSlotDockPosition.right;
      });

  Widget _buildSplitter({
    required bool vertical,
    required void Function(DragUpdateDetails) onDragUpdate,
  }) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: vertical ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: vertical ? onDragUpdate : null,
        onVerticalDragUpdate: vertical ? null : onDragUpdate,
        child: Container(
          width: vertical ? 6 : double.infinity,
          height: vertical ? double.infinity : 6,
          color: cs.outlineVariant.withOpacity(0.18),
          alignment: Alignment.center,
          child: Container(
            width: vertical ? 2 : 36,
            height: vertical ? 36 : 2,
            decoration: BoxDecoration(
              color: cs.outlineVariant.withOpacity(0.8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(builder: (context, constraints) {
      final slot = widget.activeSlot;
      if (slot == null || constraints.maxWidth < 840) return widget.browserBody;
      final panel = BrowserSlotDockPanel(
        descriptor: slot,
        currentUrl: widget.currentUrl,
        currentTitle: widget.currentTitle,
        dockPosition: _dockPosition,
        onToggleDockPosition: _toggleDock,
        onClose: widget.onCloseSlot,
      );
      if (_dockPosition == BrowserSlotDockPosition.bottom) {
        final maxH = math.max(240.0, constraints.maxHeight * 0.70);
        final h = _bottomHeight.clamp(220.0, maxH);
        return Column(
          children: [
            Expanded(child: widget.browserBody),
            _buildSplitter(
              vertical: false,
              onDragUpdate: (d) => setState(() => _bottomHeight = (_bottomHeight - d.delta.dy).clamp(220.0, maxH)),
            ),
            SizedBox(height: h, child: panel),
          ],
        );
      }
      final maxW = math.max(340.0, constraints.maxWidth * 0.68);
      final w = _rightWidth.clamp(320.0, maxW);
      return Row(
        children: [
          Expanded(child: widget.browserBody),
          _buildSplitter(
            vertical: true,
            onDragUpdate: (d) => setState(() => _rightWidth = (_rightWidth - d.delta.dx).clamp(320.0, maxW)),
          ),
          SizedBox(width: w, child: panel),
        ],
      );
    });
    return content;
  }
}

/// 窄屏下以底部抽屉打开浏览器扩展面板
Future<void> openBrowserSlotBottomSheet(
  BuildContext context, {
  required ContributedSlotDescriptor descriptor,
  required String currentUrl,
  required String currentTitle,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => FractionallySizedBox(
        heightFactor: 0.78,
        child: BrowserSlotDockPanel(
          descriptor: descriptor,
          currentUrl: currentUrl,
          currentTitle: currentTitle,
          dockPosition: BrowserSlotDockPosition.bottom,
          onClose: () => Navigator.of(sheetCtx).maybePop(),
        ),
      ),
    );
