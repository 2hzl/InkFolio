import 'package:flutter/material.dart';
import '../../core/agent/agent_models.dart';
import '../../core/agent/app_command_bus.dart';
import '../../core/database/app_database.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/custom_slot_models.dart';
import '../../core/kernel/host_slot_context_hub.dart';
import '../../core/kernel/slot_mount_models.dart';
import '../../core/kernel/slot_registry.dart';
import 'kernel_slot_action_runner.dart';
import 'slot_carrier_host.dart';
import 'slot_management_domains.dart';
import 'slot_management_page.dart';

/// 供任意 DeepPage DSL 小程序声明与消费命名插槽的通用组件（`ExtensionSlot`）
///
/// - 自动识别 `custom.*` 全局自定义插槽（无需手动填 `scope: 'host'`）；
/// - 自动注入宿主只读上下文 `host` 并维护 `slot_ch_<seq>` 子向父双向事件通道；
/// - 补齐占位跳转、动作触发与海阔规则打开交互闭环。
class DslExtensionSlotWidget extends StatefulWidget {
  final String hostAppId;
  final Map<String, dynamic> props;
  final VoidCallback? onPlaceholderTap;
  final void Function(String eventName, Map<String, dynamic> payload)? onSlotEvent;

  const DslExtensionSlotWidget({
    super.key,
    required this.hostAppId,
    required this.props,
    this.onPlaceholderTap,
    this.onSlotEvent,
  });

  static String resolveSlotNameFor(String hostAppId, Map<String, dynamic> props) {
    final rawSlot = '${props['slot'] ?? ''}'.trim();
    final scope = '${props['scope'] ?? 'app'}'.trim().toLowerCase();
    if (scope == 'host' || rawSlot.startsWith('app:') || rawSlot.startsWith('custom.')) {
      return rawSlot;
    }
    return SlotAndExtensionRegistry.scopedSlotName(hostAppId, rawSlot);
  }

  String resolveSlotName() => resolveSlotNameFor(hostAppId, props);

  @override
  State<DslExtensionSlotWidget> createState() => _DslExtensionSlotWidgetState();
}

class _DslExtensionSlotWidgetState extends State<DslExtensionSlotWidget> {
  String? _eventChannelId;

  @override
  void initState() {
    super.initState();
    UserCustomSlotStore.instance.ensureLoaded();
    _syncChannel();
  }

  @override
  void didUpdateWidget(covariant DslExtensionSlotWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.onSlotEvent == null) != (widget.onSlotEvent == null)) {
      _syncChannel();
    }
  }

  void _syncChannel() {
    if (widget.onSlotEvent != null && _eventChannelId == null) {
      _eventChannelId = HostSlotContextHub.instance.registerEventChannel(
        (name, payload) => widget.onSlotEvent?.call(name, payload),
      );
    } else if (widget.onSlotEvent == null && _eventChannelId != null) {
      HostSlotContextHub.instance.unregisterEventChannel(_eventChannelId);
      _eventChannelId = null;
    }
  }

  @override
  void dispose() {
    HostSlotContextHub.instance.unregisterEventChannel(_eventChannelId);
    super.dispose();
  }

  Future<void> _openTargetRule(BuildContext context, String ruleIdOrTitle) async {
    try {
      final rules = await AppDatabase.instance.getAllRules();
      if (!context.mounted) return;
      for (final r in rules) {
        if (r.id == ruleIdOrTitle || r.title == ruleIdOrTitle) {
          final res = await AppCommandBus.instance.dispatch(
            AgentInvocation(
              tool: 'switch_rule',
              args: {'name': r.title},
              channelMode: AgentChannelMode.direct,
            ),
          );
          if (!context.mounted) return;
          if (!res.isOk) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(res.message ?? '打开规则失败：${r.title}'),
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return;
        }
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未找到规则：$ruleIdOrTitle'), duration: const Duration(seconds: 1)),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final slotName = widget.resolveSlotName();
    if (slotName.isEmpty) return const SizedBox.shrink();

    final layout = '${widget.props['layout'] ?? 'column'}'.trim().toLowerCase();
    final emptyFallback = '${widget.props['emptyFallback'] ?? 'hide'}'.trim().toLowerCase();
    final maxItems = int.tryParse('${widget.props['maxItems'] ?? 0}') ?? 0;
    final explicitHeight = double.tryParse('${widget.props['height'] ?? ''}');
    final rawCtx = widget.props['context'];
    final baseCtx = rawCtx is Map ? Map<String, dynamic>.from(rawCtx) : const <String, dynamic>{};

    return AnimatedBuilder(
      animation: Listenable.merge([
        ContributionRegistry.instance,
        HostSlotContextHub.instance,
        UserCustomSlotStore.instance,
      ]),
      builder: (context, _) {
        if (!ContributionRegistry.instance.extensions.acceptsSlotName(slotName) &&
            !SlotAndExtensionRegistry.isValidSlotName(slotName)) {
          return const SizedBox.shrink();
        }
        if (slotName.startsWith('custom.')) {
          final def = UserCustomSlotStore.instance.findById(slotName);
          if (def != null && !def.enabled) return const SizedBox.shrink();
        }
        final mergedCtx = <String, dynamic>{
          ...baseCtx,
          'host': HostSlotContextHub.instance.buildHostSnapshot(),
          if (_eventChannelId != null) '__slotEventChannel': _eventChannelId,
        };
        var items = ContributionRegistry.instance.extensions.resolveSlot(
          slotName,
          evalContext: mergedCtx,
        );
        if (maxItems > 0 && items.length > maxItems) {
          items = items.take(maxItems).toList();
        }
        if (items.isEmpty) {
          if (emptyFallback != 'placeholder') return const SizedBox.shrink();
          return OutlinedButton.icon(
            icon: const Icon(Icons.extension_outlined, size: 16),
            label: const Text('添加扩展插槽'),
            onPressed: widget.onPlaceholderTap ?? () {
              final domain = switch (slotName) {
                _ when slotName.startsWith('app:') => SlotManageDomain.apps,
                _ when slotName.startsWith('custom.') => switch (
                      UserCustomSlotStore.instance.findById(slotName)?.domain) {
                    CustomSlotDomainKey.sidebar => SlotManageDomain.sidebar,
                    CustomSlotDomainKey.videoPlayer => SlotManageDomain.videoPlayer,
                    CustomSlotDomainKey.audioPlayer => SlotManageDomain.audioPlayer,
                    CustomSlotDomainKey.browser => SlotManageDomain.browser,
                    _ => SlotManageDomain.home,
                  },
                _ when slotName.startsWith('sidebar.') => SlotManageDomain.sidebar,
                _ when slotName.startsWith('browser.') => SlotManageDomain.browser,
                _ => SlotManageDomain.home,
              };
              SlotManagementPage.open(context, initialDomain: domain, focusSlotId: slotName);
            },
          );
        }

        final isPlayerDomain = HostSlotContextHub.isPlayerDomainSlot(slotName);
        final children = items.map((desc) {
          final isHeavyCarrier = desc.carrier == SlotCarrier.dsl.key ||
              desc.carrier == SlotCarrier.webBundle.key ||
              (desc.entryPage?.trim().isNotEmpty ?? false);
          final view = SlotCarrierHost(
            descriptor: desc,
            readOnlyContext: mergedCtx,
            pushSnapshots: isPlayerDomain,
            onSlotEvent: widget.onSlotEvent,
            onActionTriggered: () => runKernelSlotActions(context, desc, readOnlyContext: mergedCtx),
            onOpenHikerRule: () => _openTargetRule(
              context,
              '${desc.target['ruleId'] ?? desc.providerId}',
            ),
          );
          if (!isHeavyCarrier) return view;
          final safeH = (explicitHeight != null && explicitHeight > 0) ? explicitHeight : 220.0;
          return SizedBox(height: safeH, child: view);
        }).toList();

        return switch (layout) {
          'single' => children.first,
          'row' => Wrap(spacing: 8, runSpacing: 8, children: children),
          'grid' => LayoutBuilder(
              builder: (_, box) {
                final cols = box.maxWidth >= 600 ? 2 : 1;
                final w = (box.maxWidth - (cols - 1) * 10) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: children.map((c) => SizedBox(width: w, child: c)).toList(),
                );
              },
            ),
          _ => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  children[i],
                ],
              ],
            ),
        };
      },
    );
  }
}
