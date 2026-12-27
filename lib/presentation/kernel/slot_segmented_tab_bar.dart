import 'dart:ui';
import 'package:flutter/material.dart';
import 'slot_management_domains.dart';

/// 紧致贴合内容的悬浮毛玻璃胶囊分段页签栏（方案 B）
PreferredSizeWidget buildSlotSegmentedTabBar(
  BuildContext context, {
  required TabController controller,
}) =>
    PreferredSize(
      preferredSize: const Size.fromHeight(58),
      child: _SlotSegmentedPillBar(controller: controller),
    );

class _SlotSegmentedPillBar extends StatelessWidget {
  final TabController controller;

  const _SlotSegmentedPillBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
      child: Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (_, __) => Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: (isDark ? cs.surfaceContainer : Colors.white)
                            .withOpacity(isDark ? 0.52 : 0.62),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withOpacity(0.10)
                              : Colors.white.withOpacity(0.85),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(isDark ? 0.18 : 0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final domain in SlotManageDomain.values) ...[
                            _PillTabButton(
                              domain: domain,
                              selected: controller.index == domain.index,
                              onTap: () => controller.animateTo(domain.index),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PillTabButton extends StatelessWidget {
  final SlotManageDomain domain;
  final bool selected;
  final VoidCallback onTap;

  const _PillTabButton({
    required this.domain,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final fg = selected ? cs.primary : cs.onSurfaceVariant;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? cs.primaryContainer.withOpacity(0.88) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.22 : 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(domain.icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(
              domain.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
