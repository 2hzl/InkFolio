import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/kit/workspace_kit_applier.dart';
import '../../core/kit/workspace_kit_exporter.dart';
import '../../core/kit/workspace_kit_models.dart';
import '../../core/market/rule_clipboard_detector.dart';

/// 面向普通用户的开箱方案「人话预览确认卡」（含预检差分、实时进度与一键撤销）
Future<WorkspaceKitApplyResult?> showWorkspaceKitPreviewDialog(
  BuildContext context,
  WorkspaceKitManifest kit, {
  Future<WorkspaceKitDiff> Function(WorkspaceKitManifest)? preflightOverride,
  Future<WorkspaceKitApplyResult> Function(
    WorkspaceKitManifest kit,
    WorkspaceKitApplyMode mode,
    void Function(WorkspaceKitApplyProgress progress) onProgress,
  )? applierOverride,
}) async {
  final diff = await (preflightOverride != null
      ? preflightOverride(kit)
      : WorkspaceKitApplier.preflight(kit));
  if (!context.mounted) return null;

  final result = await showDialog<WorkspaceKitApplyResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _WorkspaceKitPreviewDialog(
      diff: diff,
      applierOverride: applierOverride,
    ),
  );

  if (result != null && result.ok && context.mounted) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.removeCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        content: Text(result.message),
        action: result.canRollback
            ? SnackBarAction(
                label: '撤销恢复',
                onPressed: () async {
                  final ok = await WorkspaceKitApplier.rollbackLatest();
                  if (ok && context.mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(content: Text('已恢复应用方案前的界面布局')),
                    );
                  }
                },
              )
            : null,
      ),
    );
  }
  return result;
}

/// 粘贴 `dckit1:` 短口令或 `.dckit.json` 触发开箱方案导入
Future<void> showWorkspaceKitImportDialog(BuildContext context) async {
  String rawInput = '';
  String? errText;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('导入开箱方案'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '粘贴朋友分享的 dckit1: 方案口令，或 .dckit.json 方案内容，一键配齐常用组件与布局。',
                style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).hintColor),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('kit_import_input'),
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: 'dckit1:... 或 { "schema": "deepcloud.workspace-kit/v1", ... }',
                  border: const OutlineInputBorder(),
                  errorText: errText,
                ),
                onChanged: (v) {
                  rawInput = v;
                  if (errText != null) setState(() => errText = null);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('kit_import_next_btn'),
            onPressed: () {
              final kit = WorkspaceKitCodec.tryDecode(rawInput);
              if (kit == null) {
                setState(() => errText = '未识别出有效的开箱方案口令或 JSON');
                return;
              }
              Navigator.of(ctx).pop();
              showWorkspaceKitPreviewDialog(context, kit);
            },
            child: const Text('下一步预览'),
          ),
        ],
      ),
    ),
  );
}

/// 将当前配置脱敏导出为 `dckit1:` 分享口令并复制到剪贴板
Future<void> showWorkspaceKitExportDialog(BuildContext context) async {
  String kitName = '我的开箱方案';
  String kitDesc = '';
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('导出当前配置为开箱方案'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '导出内容仅包含规则引用与界面布局，已自动剔除所有账号凭据、密钥与敏感权限，可放心分享。',
              style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).hintColor),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: kitName,
              decoration: const InputDecoration(
                labelText: '方案名称',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => kitName = v,
            ),
            const SizedBox(height: 10),
            TextFormField(
              decoration: const InputDecoration(
                labelText: '一句话简介（可选）',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => kitDesc = v,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          key: const ValueKey('kit_export_copy_btn'),
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: const Text('生成并复制口令'),
          onPressed: () async {
            final manifest = await WorkspaceKitExporter.exportCurrent(
              name: kitName,
              description: kitDesc,
            );
            final code = WorkspaceKitCodec.encodeShareCode(manifest);
            RuleClipboardDetector.instance.markAsExported(code);
            await Clipboard.setData(ClipboardData(text: code));
            if (ctx.mounted) Navigator.of(ctx).pop();
            if (context.mounted) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text('已复制「${manifest.name}」开箱口令（已自动脱敏）'),
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}

class _WorkspaceKitPreviewDialog extends StatefulWidget {
  final WorkspaceKitDiff diff;
  final Future<WorkspaceKitApplyResult> Function(
    WorkspaceKitManifest kit,
    WorkspaceKitApplyMode mode,
    void Function(WorkspaceKitApplyProgress progress) onProgress,
  )? applierOverride;

  const _WorkspaceKitPreviewDialog({
    required this.diff,
    this.applierOverride,
  });

  @override
  State<_WorkspaceKitPreviewDialog> createState() =>
      _WorkspaceKitPreviewDialogState();
}

class _WorkspaceKitPreviewDialogState
    extends State<_WorkspaceKitPreviewDialog> {
  WorkspaceKitApplyMode _mode = WorkspaceKitApplyMode.mergeOverlay;
  bool _applying = false;
  WorkspaceKitApplyProgress? _progress;

  Future<void> _startApply() async {
    setState(() => _applying = true);
    void onProgress(WorkspaceKitApplyProgress p) {
      if (mounted) setState(() => _progress = p);
    }

    final res = widget.applierOverride != null
        ? await widget.applierOverride!(widget.diff.kit, _mode, onProgress)
        : await WorkspaceKitApplier.apply(
            widget.diff.kit,
            mode: _mode,
            onProgress: onProgress,
          );
    if (mounted) Navigator.of(context).pop(res);
  }

  @override
  Widget build(BuildContext context) {
    final kit = widget.diff.kit;
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;

    final impactLines = <String>[
      if (widget.diff.missingRules.isNotEmpty)
        '将自动安装 ${widget.diff.missingRules.length} 个新组件并补齐所需运行底座',
      if (widget.diff.reusedRules.isNotEmpty)
        '复用本机已安装的 ${widget.diff.reusedRules.length} 个组件',
      if (widget.diff.willChangeHomeSurface) '将自动切换为方案推荐的默认主页',
      if (widget.diff.willChangeAudioBackground) '将自动切换音频播放背景样式',
      if (widget.diff.mountCount > 0) '同步应用 ${widget.diff.mountCount} 项界面布局配置',
    ];
    if (impactLines.isEmpty) {
      impactLines.add('同步应用该方案的界面与开关偏好');
    }

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.auto_awesome_rounded, color: cs.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kit.name, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                Text(
                  '开箱方案 · v${kit.version} · ${kit.author}',
                  style: TextStyle(fontSize: 11.5, color: hint, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (kit.description.isNotEmpty) ...[
              Text(kit.description, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outlineVariant.withOpacity(0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in impactLines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.check_circle_outline_rounded, size: 15, color: cs.primary),
                          const SizedBox(width: 6),
                          Expanded(child: Text(line, style: const TextStyle(fontSize: 12.5))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 14, color: Colors.teal.shade600),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '纯本地配置 · 不含账号凭据 · 应用前自动备份支持一键撤销',
                    style: TextStyle(fontSize: 11.5, color: Colors.teal.shade700),
                  ),
                ),
              ],
            ),
            if (!_applying) ...[
              const SizedBox(height: 10),
              SegmentedButton<WorkspaceKitApplyMode>(
                segments: const [
                  ButtonSegment(
                    value: WorkspaceKitApplyMode.mergeOverlay,
                    label: Text('增量叠加（推荐）', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: WorkspaceKitApplyMode.fullSwitch,
                    label: Text('完整切换布局', style: TextStyle(fontSize: 12)),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ],
            if (_applying) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(
                value: _progress == null
                    ? null
                    : (_progress!.step / _progress!.totalSteps).clamp(0.1, 1.0),
              ),
              const SizedBox(height: 6),
              Text(
                _progress?.stageLabel ?? '正在一键配置...',
                style: TextStyle(fontSize: 12, color: hint),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(null),
          child: const Text('暂不应用'),
        ),
        FilledButton.icon(
          key: const ValueKey('kit_preview_apply_btn'),
          onPressed: _applying ? null : _startApply,
          icon: const Icon(Icons.bolt_rounded, size: 17),
          label: Text(_applying ? '配置中...' : '一键应用'),
        ),
      ],
    );
  }
}
