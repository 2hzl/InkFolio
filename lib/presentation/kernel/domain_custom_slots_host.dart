import 'package:flutter/material.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/custom_slot_models.dart';
import '../../core/kernel/host_slot_context_hub.dart';
import '../../core/kernel/slot_mount_models.dart';
import 'kernel_slot_action_runner.dart';
import 'player_panel_controller.dart';
import 'slot_carrier_host.dart';

/// 解析指定宿主域下所有已启用且至少有挂载项的自定义插槽（`custom.*`）描述列表
List<ContributedSlotDescriptor> resolveEnabledDomainCustomMounts(
  CustomSlotDomainKey domain, {
  Map<String, dynamic> evalContext = const {},
}) {
  final ext = ContributionRegistry.instance.extensions;
  final defs = UserCustomSlotStore.instance.slotsForDomain(domain.key);
  final seen = <String>{};
  final result = <ContributedSlotDescriptor>[];
  for (final def in defs) {
    if (!def.enabled) continue;
    for (final desc in ext.resolveSlot(def.id, evalContext: evalContext)) {
      if (seen.add(desc.uniqueKey)) result.add(desc);
    }
  }
  result.sort((a, b) => ext
      .effectiveOrderOf(a.uniqueKey, a.order)
      .compareTo(ext.effectiveOrderOf(b.uniqueKey, b.order)));
  return result;
}

/// 宿主域自定义插槽（`custom.*`）通用渲染区：
/// - 无已启用自定义挂载项时返回 `SizedBox.shrink()`（绝对零占位）；
/// - 挂载后自动向子载体注入脱敏只读 `host` 快照，支持多挂载切换。
class DomainCustomSlotsHost extends StatefulWidget {
  final CustomSlotDomainKey domain;
  final Map<String, dynamic> readOnlyContext;
  final bool compact;

  const DomainCustomSlotsHost({
    super.key,
    required this.domain,
    this.readOnlyContext = const {},
    this.compact = false,
  });

  @override
  State<DomainCustomSlotsHost> createState() => _DomainCustomSlotsHostState();
}

class _DomainCustomSlotsHostState extends State<DomainCustomSlotsHost> {
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    UserCustomSlotStore.instance.ensureLoaded();
    UserSlotMountStore.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge([
      UserCustomSlotStore.instance,
      ContributionRegistry.instance,
      HostSlotContextHub.instance,
    ]);
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final mergedCtx = <String, dynamic>{
          ...widget.readOnlyContext,
          'surface': widget.domain.key,
          'host': HostSlotContextHub.instance.buildHostSnapshot(),
        };
        final items = resolveEnabledDomainCustomMounts(
          widget.domain,
          evalContext: mergedCtx,
        );
        if (items.isEmpty) return const SizedBox.shrink();

        final safeIdx = _activeIndex.clamp(0, items.length - 1);
        final active = items[safeIdx];
        final def = UserCustomSlotStore.instance.findById(active.slot);
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final isActionOnly = SlotCarrier.fromKey(active.carrier) == SlotCarrier.action &&
            !(active.entryPage?.trim().isNotEmpty ?? false);
        final isModalPref = def?.presentation == SlotPresentation.modal;
        final isPlayerDomain = HostSlotContextHub.isPlayerDomainSlot(active.slot);
        final height = widget.compact ? 112.0 : 180.0;

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant.withOpacity(0.45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                child: Row(
                  children: [
                    Icon(Icons.extension_outlined, size: 15, color: cs.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: items.length == 1
                          ? Text(
                              active.label.isNotEmpty
                                  ? active.label
                                  : (def?.label ?? active.slot),
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            )
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (var i = 0; i < items.length; i++) ...[
                                    if (i > 0) const SizedBox(width: 6),
                                    ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        items[i].label.isNotEmpty
                                            ? items[i].label
                                            : items[i].slot,
                                      ),
                                      selected: i == safeIdx,
                                      onSelected: (_) =>
                                          setState(() => _activeIndex = i),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                    Text(
                      active.slot,
                      style: TextStyle(fontSize: 10.5, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (isModalPref)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      key: ValueKey('custom_slot_modal_btn_${active.slot}'),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(
                        active.label.isNotEmpty ? active.label : (def?.label ?? '打开弹窗'),
                      ),
                      onPressed: () => PlayerSlotPresentationController.instance
                          .showModalDialog(context, active, readOnlyContext: mergedCtx),
                    ),
                  ),
                )
              else if (isActionOnly)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SlotCarrierHost(
                      descriptor: active,
                      readOnlyContext: mergedCtx,
                      pushSnapshots: isPlayerDomain,
                      onActionTriggered: () =>
                          runKernelSlotActions(context, active, readOnlyContext: mergedCtx),
                    ),
                  ),
                )
              else
                SizedBox(
                  height: height,
                  child: SlotCarrierHost(
                    descriptor: active,
                    readOnlyContext: mergedCtx,
                    pushSnapshots: isPlayerDomain,
                    onActionTriggered: () =>
                        runKernelSlotActions(context, active, readOnlyContext: mergedCtx),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
