import 'package:flutter/material.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import 'slot_carrier_host.dart';
import 'slot_icon_view.dart';

/// 实时效果预览弹窗：直接挂载真实 `SlotCarrierHost`，支持桌面 / 手机视口切换
class SlotLivePreviewDialog extends StatefulWidget {
  final ContributedSlotDescriptor descriptor;

  const SlotLivePreviewDialog({super.key, required this.descriptor});

  static Future<void> show(BuildContext context, ContributedSlotDescriptor descriptor) =>
      showDialog<void>(
        context: context,
        builder: (_) => SlotLivePreviewDialog(descriptor: descriptor),
      );

  @override
  State<SlotLivePreviewDialog> createState() => _SlotLivePreviewDialogState();
}

class _SlotLivePreviewDialogState extends State<SlotLivePreviewDialog> {
  bool _mobileViewport = false;

  bool get _isAudioBackground => widget.descriptor.slot == 'player.background';

  Map<String, dynamic> get _previewContext => {
        'preview': true,
        'surface': widget.descriptor.slot.startsWith('home.')
            ? 'home'
            : (widget.descriptor.slot.startsWith('browser.') ? 'browser' : 'player'),
        if (widget.descriptor.slot == 'player.background') 'mediaType': 'audio',
        'title': '示例曲目 · 星河漫游',
        'artist': 'DeepCloud 预览',
        'lyric': '这是一行用于预览背景效果的示例歌词',
      };

  @override
  Widget build(BuildContext context) {
    final desc = widget.descriptor;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final screen = MediaQuery.sizeOf(context);
    final targetW = _mobileViewport ? 375.0 : 860.0;
    final targetH = _mobileViewport ? 560.0 : 500.0;
    final clampedW = targetW.clamp(280.0, (screen.width - 64).clamp(280.0, 960.0));
    final clampedH = targetH.clamp(260.0, (screen.height - 150).clamp(260.0, 620.0));
    final title = desc.label.isNotEmpty ? desc.label : desc.providerId;
    final icon = ContributionRegistry.instance.extensions.effectiveIconOf(desc);

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: clampedW + 32),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: SlotIconView(icon: icon, size: 18, color: cs.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$title · 实时预览',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          desc.carrier == 'webBundle'
                              ? '正在渲染独立前端扩展包真实画面'
                              : '正在以真实容器加载预览内容',
                          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                        ),
                      ],
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.desktop_windows_outlined, size: 15),
                        label: Text('桌面', style: TextStyle(fontSize: 11.5)),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.smartphone_outlined, size: 15),
                        label: Text('手机', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                    selected: {_mobileViewport},
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onSelectionChanged: (s) => setState(() => _mobileViewport = s.first),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    tooltip: '关闭预览',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: clampedW,
                  height: clampedH,
                  decoration: BoxDecoration(
                    color: _isAudioBackground ? const Color(0xFF0F172A) : cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(_mobileViewport ? 28 : 16),
                    border: Border.all(color: cs.outlineVariant.withOpacity(0.5)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.10),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _isAudioBackground
                      ? _buildAudioBackgroundPreview(desc)
                      : SlotCarrierHost(
                          descriptor: desc,
                          readOnlyContext: _previewContext,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAudioBackgroundPreview(ContributedSlotDescriptor desc) => Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: SlotCarrierHost(
              descriptor: desc,
              readOnlyContext: _previewContext,
              interactive: false,
              pushSnapshots: true,
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withOpacity(0.45),
                    border: Border.all(color: Colors.white.withOpacity(0.24), width: 3),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 28),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.music_note_rounded, size: 42, color: Colors.white70),
                ),
                const SizedBox(height: 18),
                const Text(
                  '星河漫游 · DeepCloud',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(
                  '这是一行用于预览背景皮肤层次的示例歌词',
                  style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.75)),
                ),
              ],
            ),
          ),
        ],
      );
}
