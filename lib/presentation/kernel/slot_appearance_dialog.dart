import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/kernel/contribution_models.dart';
import '../../core/kernel/contribution_registry.dart';
import '../../core/kernel/slot_mount_models.dart';
import '../../core/kernel/slot_shortcut_codec.dart';
import 'slot_icon_view.dart';

const List<String> _kShortcutPresets = ['F9', 'F10', 'F12', 'Ctrl+Shift+D', 'Alt+1'];

/// 自定义插槽展示图标与快捷键弹窗（支持内置图标库 / Emoji / 图片 URL + 实时按键录制 + 冲突检测）
Future<void> showSlotAppearanceDialog(
  BuildContext context,
  ContributedSlotDescriptor desc,
) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SlotAppearanceDialog(desc: desc),
    );

/// 墨海浏览器全局开发者工具切换快捷键设置弹窗（默认 `F12`，可改为任意组合键或禁用）
Future<void> showBrowserDevToolsShortcutDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _BrowserDevToolsShortcutDialog(),
    );

class _ShortcutRecorderField extends StatefulWidget {
  final String? value;
  final String excludeKey;
  final ValueChanged<String?> onChanged;

  const _ShortcutRecorderField({
    required this.value,
    required this.excludeKey,
    required this.onChanged,
  });

  @override
  State<_ShortcutRecorderField> createState() => _ShortcutRecorderFieldState();
}

class _ShortcutRecorderFieldState extends State<_ShortcutRecorderField> {
  bool _recording = false;
  final FocusNode _focusNode = FocusNode(debugLabel: 'slot-shortcut-recorder');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _startRecording() {
    setState(() => _recording = true);
    _focusNode.requestFocus();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (!_recording || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.isShiftPressed) {
      setState(() => _recording = false);
      return KeyEventResult.handled;
    }
    if ((event.logicalKey == LogicalKeyboardKey.backspace ||
            event.logicalKey == LogicalKeyboardKey.delete) &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      setState(() => _recording = false);
      widget.onChanged(null);
      return KeyEventResult.handled;
    }
    final captured = SlotShortcutCodec.fromKeyEvent(event);
    if (captured == null) return KeyEventResult.handled;
    setState(() => _recording = false);
    widget.onChanged(captured);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = ContributionRegistry.instance.extensions;
    final conflictKey = widget.value != null
        ? ext.findShortcutConflict(widget.value, excludeKey: widget.excludeKey)
        : null;
    final reserved = SlotShortcutCodec.isBrowserReserved(widget.value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          focusNode: _focusNode,
          onKeyEvent: _handleKey,
          child: InkWell(
            key: const ValueKey('slot_shortcut_record_btn'),
            borderRadius: BorderRadius.circular(10),
            onTap: _startRecording,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _recording
                    ? cs.primaryContainer.withOpacity(0.45)
                    : cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _recording ? cs.primary : cs.outlineVariant,
                  width: _recording ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _recording ? Icons.keyboard_alt_rounded : Icons.keyboard_outlined,
                    size: 18,
                    color: _recording ? cs.primary : theme.hintColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _recording
                          ? '请按下目标组合键…（Esc 取消 / Backspace 清空）'
                          : (widget.value != null && widget.value!.isNotEmpty
                              ? widget.value!
                              : '未绑定（点击录制快捷键）'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: widget.value != null ? FontWeight.w600 : FontWeight.w400,
                        color: _recording
                            ? cs.primary
                            : (widget.value != null ? null : theme.hintColor),
                      ),
                    ),
                  ),
                  if (widget.value != null && widget.value!.isNotEmpty)
                    IconButton(
                      key: const ValueKey('slot_shortcut_clear_btn'),
                      icon: const Icon(Icons.close_rounded, size: 17),
                      tooltip: '清空快捷键',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() => _recording = false);
                        widget.onChanged(null);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in _kShortcutPresets)
              ActionChip(
                label: Text(preset, style: const TextStyle(fontSize: 11.5)),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() => _recording = false);
                  widget.onChanged(preset);
                },
              ),
          ],
        ),
        if (conflictKey != null) ...[
          const SizedBox(height: 8),
          Text(
            '与「${ext.shortcutOwnerLabel(conflictKey)}」冲突；保存将替换原绑定。',
            style: TextStyle(fontSize: 11.5, color: cs.error, fontWeight: FontWeight.w500),
          ),
        ] else if (reserved) ...[
          const SizedBox(height: 8),
          Text(
            '提示：${widget.value} 是常见浏览器热键，部分场景可能与网页冲突。',
            style: TextStyle(fontSize: 11.5, color: cs.tertiary),
          ),
        ],
      ],
    );
  }
}

class _SlotAppearanceDialog extends StatefulWidget {
  final ContributedSlotDescriptor desc;

  const _SlotAppearanceDialog({required this.desc});

  @override
  State<_SlotAppearanceDialog> createState() => _SlotAppearanceDialogState();
}

class _SlotAppearanceDialogState extends State<_SlotAppearanceDialog> {
  late String _selectedIcon;
  late String? _shortcut;
  late final TextEditingController _customIconCtrl;

  @override
  void initState() {
    super.initState();
    final ext = ContributionRegistry.instance.extensions;
    _selectedIcon = (ext.effectiveIconOf(widget.desc) ?? '').trim();
    _shortcut = ext.effectiveShortcutOf(widget.desc.uniqueKey, authorDefault: widget.desc.shortcut);
    _customIconCtrl = TextEditingController(text: _selectedIcon);
  }

  @override
  void dispose() {
    _customIconCtrl.dispose();
    super.dispose();
  }

  void _pickIcon(String key) => setState(() {
        _selectedIcon = key;
        _customIconCtrl.text = key;
      });

  void _save() {
    final ext = ContributionRegistry.instance.extensions;
    final conflictKey = _shortcut != null
        ? ext.findShortcutConflict(_shortcut, excludeKey: widget.desc.uniqueKey)
        : null;
    final cleanIcon = _selectedIcon.trim();
    final defaultIcon = (widget.desc.icon ?? '').trim();
    unawaited(UserSlotMountStore.instance.setSlotAppearance(
      widget.desc.uniqueKey,
      icon: cleanIcon == defaultIcon ? null : cleanIcon,
      shortcut: _shortcut,
      clearConflictKey: conflictKey,
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = widget.desc.label.isNotEmpty ? widget.desc.label : widget.desc.providerId;
    final previewIcon = _selectedIcon.isNotEmpty ? _selectedIcon : widget.desc.icon;

    return AlertDialog(
      title: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: cs.primaryContainer,
            child: SlotIconView(icon: previewIcon, size: 18, color: cs.onPrimaryContainer),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '外观与快捷键 · $title',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('展示图标', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  TextButton(
                    onPressed: () => _pickIcon((widget.desc.icon ?? '').trim()),
                    child: const Text('恢复默认图标', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('slot_custom_icon_input'),
                controller: _customIconCtrl,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '图标名、Emoji（如 🐞）或 https 图片地址',
                  prefixIcon: Icon(Icons.palette_outlined, size: 18),
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _selectedIcon = v.trim()),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in kSlotIconPresets)
                    InkWell(
                      key: ValueKey('slot_icon_preset_${preset.key}'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _pickIcon(preset.key),
                      child: Tooltip(
                        message: preset.label,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _selectedIcon == preset.key
                                ? cs.primaryContainer
                                : cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _selectedIcon == preset.key ? cs.primary : cs.outlineVariant.withOpacity(0.5),
                            ),
                          ),
                          child: Icon(
                            preset.icon,
                            size: 18,
                            color: _selectedIcon == preset.key ? cs.primary : cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('快捷键绑定', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '在对应域（浏览器 / 播放器 / 侧边栏）按下即可快速切换或触发。',
                style: TextStyle(fontSize: 11.5, color: theme.hintColor),
              ),
              const SizedBox(height: 8),
              _ShortcutRecorderField(
                value: _shortcut,
                excludeKey: widget.desc.uniqueKey,
                onChanged: (v) => setState(() => _shortcut = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          key: const ValueKey('slot_appearance_save_btn'),
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _BrowserDevToolsShortcutDialog extends StatefulWidget {
  const _BrowserDevToolsShortcutDialog();

  @override
  State<_BrowserDevToolsShortcutDialog> createState() => _BrowserDevToolsShortcutDialogState();
}

class _BrowserDevToolsShortcutDialogState extends State<_BrowserDevToolsShortcutDialog> {
  String? _shortcut;

  @override
  void initState() {
    super.initState();
    _shortcut = ContributionRegistry.instance.extensions.effectiveBrowserDevToolsShortcut();
  }

  void _save() {
    final ext = ContributionRegistry.instance.extensions;
    final conflictKey = _shortcut != null
        ? ext.findShortcutConflict(_shortcut, excludeKey: SlotShortcutCodec.browserDevToolsKey)
        : null;
    unawaited(UserSlotMountStore.instance.setSlotShortcut(
      SlotShortcutCodec.browserDevToolsKey,
      _shortcut,
      clearConflictKey: conflictKey,
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('浏览器调试快捷键', style: TextStyle(fontSize: 16)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '用于快速展开/收起墨海浏览器首个扩展面板（默认 F12，清空即禁用）。',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 10),
            _ShortcutRecorderField(
              value: _shortcut,
              excludeKey: SlotShortcutCodec.browserDevToolsKey,
              onChanged: (v) => setState(() => _shortcut = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            unawaited(UserSlotMountStore.instance.resetBrowserDevToolsShortcut());
            Navigator.of(context).pop();
          },
          child: const Text('恢复默认 F12'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
