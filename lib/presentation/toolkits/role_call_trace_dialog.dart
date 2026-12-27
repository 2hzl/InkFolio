import 'package:flutter/material.dart';
import '../../core/dsl/dsl_role_dispatcher.dart';
import '../../core/dsl/role_call_trace_hub.dart';

/// 轻量跨规则 `callRole` 调用诊断日志弹窗（仅内存最近 50 条脱敏记录）
class RoleCallTraceDialog extends StatelessWidget {
  final String hostAppId;

  const RoleCallTraceDialog({super.key, required this.hostAppId});

  static Future<void> show(BuildContext context, {required String hostAppId}) =>
      showDialog<void>(
        context: context,
        builder: (_) => RoleCallTraceDialog(hostAppId: hostAppId),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: RoleCallTraceHub.instance,
      builder: (_, __) {
        final entries = RoleCallTraceHub.instance.entriesForHost(hostAppId);
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_rounded, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '跨规则调用日志',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
              ),
              if (entries.isNotEmpty)
                TextButton(
                  onPressed: RoleCallTraceHub.instance.clear,
                  child: const Text('清空'),
                ),
            ],
          ),
          content: SizedBox(
            width: 520,
            height: 360,
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      '暂无调用记录。\n触发任意跨规则能力调用后，此处将显示响应方、耗时与回退/失败原因。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                    ),
                  )
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                    itemBuilder: (_, idx) => _TraceEntryRow(entry: entries[idx]),
                  ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }
}

class _TraceEntryRow extends StatelessWidget {
  final RoleCallTraceEntry entry;

  const _TraceEntryRow({required this.entry});

  String _formatTime(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = entry.ok
        ? (entry.usedFallback ? const Color(0xFFF59E0B) : const Color(0xFF10B981))
        : const Color(0xFFEF4444);
    final badgeLabel = entry.ok
        ? (entry.usedFallback ? '回退' : '成功')
        : '失败';
    final providerText = entry.providerId.isNotEmpty ? entry.providerId : '未匹配提供方';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: badgeColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badgeLabel,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: badgeColor),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${DslRoleDispatcher.roleDisplayName(entry.role)} · ${entry.pipeline}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_formatTime(entry.timestamp)}  ·  $providerText  ·  ${entry.durationMs}ms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: theme.hintColor),
                ),
                if (entry.error.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.error,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: Colors.red.shade600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
