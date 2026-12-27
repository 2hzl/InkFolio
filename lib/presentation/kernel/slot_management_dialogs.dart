import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/web_bundle_permission_store.dart';

/// 展示编译前端包（WebBundle）已声明/已授予/已拒绝权限，并支持一键撤销授权
Future<void> showWebBundlePermissionsDialog(
  BuildContext context,
  ContributedSlotDescriptor desc,
) async {
  await WebBundlePermissionStore.instance.ensureLoaded();
  if (!context.mounted) return;
  final rec = WebBundlePermissionStore.instance.recordOf(desc.providerId);
  final declared = desc.permissions;
  final allKeys = <String>{...declared, ...rec.granted, ...rec.denied}.toList()..sort();
  final hasStored = rec.granted.isNotEmpty || rec.denied.isNotEmpty;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('前端包权限 · ${desc.label.isNotEmpty ? desc.label : desc.providerId}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: allKeys.isEmpty
            ? const Text('该前端包未声明任何额外权限，仅运行于隔离沙箱内。')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '来源 ID：${desc.providerId}',
                    style: TextStyle(fontSize: 12, color: Theme.of(ctx).hintColor),
                  ),
                  const SizedBox(height: 10),
                  for (final perm in allKeys) ...[
                    Builder(builder: (_) {
                      final isSensitive =
                          WebBundlePermissionStore.sensitivePermissions.contains(perm);
                      final String statusText;
                      final Color statusColor;
                      if (!isSensitive) {
                        statusText = '基础';
                        statusColor = Theme.of(ctx).colorScheme.secondary;
                      } else if (rec.granted.contains(perm)) {
                        statusText = '已授权';
                        statusColor = Theme.of(ctx).colorScheme.primary;
                      } else if (rec.denied.contains(perm)) {
                        statusText = '已拒绝';
                        statusColor = Theme.of(ctx).colorScheme.error;
                      } else {
                        statusText = '待授权';
                        statusColor = Theme.of(ctx).hintColor;
                      }
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    WebBundlePermissionStore.labelOf(perm),
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  Text(
                                    perm,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(ctx).hintColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
      ),
      actions: [
        if (hasStored)
          TextButton(
            key: ValueKey('revoke_bundle_perms_${desc.providerId}'),
            onPressed: () async {
              await WebBundlePermissionStore.instance.revoke(desc.providerId);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('已撤销「${desc.providerId}」的敏感权限，下次加载将重新询问'),
                  ),
                );
              }
            },
            child: const Text('撤销全部授权'),
          ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

/// 生成并复制可直接粘贴到自定义 DSL 页面的 `ExtensionSlot` 节点代码片段
Future<void> copyCustomSlotDslSnippet(BuildContext context, String slotId) async {
  final snippet = const JsonEncoder.withIndent('  ').convert({
    'id': 'slot_${slotId.replaceAll('.', '_')}',
    'type': 'ExtensionSlot',
    'props': {
      'slot': slotId,
      'context': {
        'keyword': r'${state.keyword}',
      },
      'onEvent': [
        {
          'type': 'toast',
          'message': r'收到插槽事件: ${event.name}',
        },
      ],
    },
  });
  await Clipboard.setData(ClipboardData(text: snippet));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('已复制 $slotId 的 DSL 嵌入代码')),
  );
}
