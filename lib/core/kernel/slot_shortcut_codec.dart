import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 插槽与浏览器扩展统一快捷键编解码与匹配工具（纯 Dart/Flutter，可独立单测）
class SlotShortcutCodec {
  SlotShortcutCodec._();

  /// 墨海浏览器开发者工具/首个扩展面板全局切换键在 `slotShortcuts` 中的保留键
  static const String browserDevToolsKey = 'host::browser.devtools';

  /// 默认开发者工具切换快捷键
  static const String defaultBrowserDevToolsShortcut = 'F12';

  static const Set<String> _reservedBrowserCombos = {
    'Ctrl+T',
    'Ctrl+W',
    'Ctrl+R',
    'Ctrl+L',
    'Ctrl+N',
    'Ctrl+F',
    'Ctrl+H',
    'Meta+T',
    'Meta+W',
    'Meta+R',
    'Meta+L',
    'Meta+N',
    'Meta+F',
  };

  static final Map<String, LogicalKeyboardKey> _namedKeys = {
    'F1': LogicalKeyboardKey.f1,
    'F2': LogicalKeyboardKey.f2,
    'F3': LogicalKeyboardKey.f3,
    'F4': LogicalKeyboardKey.f4,
    'F5': LogicalKeyboardKey.f5,
    'F6': LogicalKeyboardKey.f6,
    'F7': LogicalKeyboardKey.f7,
    'F8': LogicalKeyboardKey.f8,
    'F9': LogicalKeyboardKey.f9,
    'F10': LogicalKeyboardKey.f10,
    'F11': LogicalKeyboardKey.f11,
    'F12': LogicalKeyboardKey.f12,
    'Space': LogicalKeyboardKey.space,
    'Enter': LogicalKeyboardKey.enter,
    'Tab': LogicalKeyboardKey.tab,
    'Escape': LogicalKeyboardKey.escape,
    'Backspace': LogicalKeyboardKey.backspace,
    'Delete': LogicalKeyboardKey.delete,
    'Home': LogicalKeyboardKey.home,
    'End': LogicalKeyboardKey.end,
    'PageUp': LogicalKeyboardKey.pageUp,
    'PageDown': LogicalKeyboardKey.pageDown,
    'Up': LogicalKeyboardKey.arrowUp,
    'Down': LogicalKeyboardKey.arrowDown,
    'Left': LogicalKeyboardKey.arrowLeft,
    'Right': LogicalKeyboardKey.arrowRight,
    '`': LogicalKeyboardKey.backquote,
    '-': LogicalKeyboardKey.minus,
    '=': LogicalKeyboardKey.equal,
    '[': LogicalKeyboardKey.bracketLeft,
    ']': LogicalKeyboardKey.bracketRight,
    '\\': LogicalKeyboardKey.backslash,
    ';': LogicalKeyboardKey.semicolon,
    "'": LogicalKeyboardKey.quoteSingle,
    ',': LogicalKeyboardKey.comma,
    '.': LogicalKeyboardKey.period,
    '/': LogicalKeyboardKey.slash,
  };

  static final Map<LogicalKeyboardKey, String> _keyToName = {
    for (final e in _namedKeys.entries) e.value: e.key,
  };

  static final Set<LogicalKeyboardKey> _modifierKeys = {
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.superKey,
  };

  static final Map<String, LogicalKeyboardKey> _alphaDigitKeys = {
    for (var i = 0; i < 26; i++)
      String.fromCharCode(65 + i): LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + i),
    for (var i = 0; i < 10; i++)
      '$i': LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i),
  };

  static final Map<LogicalKeyboardKey, String> _alphaDigitToName = {
    for (final e in _alphaDigitKeys.entries) e.value: e.key,
  };

  static String? _canonicalKeyToken(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return null;
    final lower = clean.toLowerCase();
    if (lower == 'esc') return 'Escape';
    if (lower == 'del') return 'Delete';
    if (lower == 'arrowup') return 'Up';
    if (lower == 'arrowdown') return 'Down';
    if (lower == 'arrowleft') return 'Left';
    if (lower == 'arrowright') return 'Right';
    if (lower == 'pgup') return 'PageUp';
    if (lower == 'pgdn') return 'PageDown';
    final upper = clean.toUpperCase();
    if (_alphaDigitKeys.containsKey(upper)) return upper;
    for (final name in _namedKeys.keys) {
      if (name.toLowerCase() == lower) return name;
    }
    return null;
  }

  /// 将任意快捷键写法规范化为 `Ctrl+Alt+Shift+Meta+<Key>`；非法输入返回 `null`
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split('+').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return null;

    var ctrl = false, alt = false, shift = false, meta = false;
    String? mainKey;
    for (final part in parts) {
      final lower = part.toLowerCase();
      if (lower == 'ctrl' || lower == 'control') {
        ctrl = true;
      } else if (lower == 'alt' || lower == 'option') {
        alt = true;
      } else if (lower == 'shift') {
        shift = true;
      } else if (lower == 'meta' || lower == 'cmd' || lower == 'command' || lower == 'win' || lower == 'super') {
        meta = true;
      } else {
        if (mainKey != null) return null;
        final resolved = _canonicalKeyToken(part);
        if (resolved == null) return null;
        mainKey = resolved;
      }
    }
    if (mainKey == null) return null;
    final out = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      if (meta) 'Meta',
      mainKey,
    ];
    return out.join('+');
  }

  /// 从真实按键事件录制规范化快捷键字符串（忽略纯修饰键与非 `KeyDownEvent`）
  static String? fromKeyEvent(KeyEvent event, {HardwareKeyboard? keyboard}) {
    if (event is! KeyDownEvent) return null;
    final key = event.logicalKey;
    if (_modifierKeys.contains(key)) return null;
    String? mainName = _keyToName[key] ?? _alphaDigitToName[key];
    if (mainName == null) {
      final label = key.keyLabel.trim();
      mainName = _canonicalKeyToken(label);
    }
    if (mainName == null) return null;
    final kb = keyboard ?? HardwareKeyboard.instance;
    final ctrl = kb.isControlPressed;
    final alt = kb.isAltPressed;
    final shift = kb.isShiftPressed;
    final meta = kb.isMetaPressed;
    final out = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      if (meta) 'Meta',
      mainName,
    ];
    return out.join('+');
  }

  /// 解析为 Flutter `SingleActivator`
  static SingleActivator? toActivator(String? raw) {
    final norm = normalize(raw);
    if (norm == null) return null;
    final parts = norm.split('+');
    final mainToken = parts.last;
    final key = _namedKeys[mainToken] ?? _alphaDigitKeys[mainToken];
    if (key == null) return null;
    final mods = parts.take(parts.length - 1).toSet();
    return SingleActivator(
      key,
      control: mods.contains('Ctrl'),
      alt: mods.contains('Alt'),
      shift: mods.contains('Shift'),
      meta: mods.contains('Meta'),
    );
  }

  /// 判断按键事件是否命中指定快捷键
  static bool matchesKeyEvent(String? raw, KeyEvent event, {HardwareKeyboard? keyboard}) {
    final expected = normalize(raw);
    if (expected == null) return false;
    final actual = fromKeyEvent(event, keyboard: keyboard);
    return actual == expected;
  }

  /// 无 Ctrl/Alt/Meta 修饰且非 F1-F12/Escape 的单键（如 `D`、`1`）在输入框聚焦时应让位
  static bool requiresNonEditableFocus(String? raw) {
    final norm = normalize(raw);
    if (norm == null) return true;
    final parts = norm.split('+');
    final mods = parts.take(parts.length - 1).toSet();
    if (mods.contains('Ctrl') || mods.contains('Alt') || mods.contains('Meta')) {
      return false;
    }
    final main = parts.last;
    if (RegExp(r'^F([1-9]|1[0-2])$').hasMatch(main) || main == 'Escape') {
      return false;
    }
    return true;
  }

  /// 判断是否为浏览器常见保留快捷键（仅提醒，不强制阻断）
  static bool isBrowserReserved(String? raw) {
    final norm = normalize(raw);
    if (norm == null) return false;
    return _reservedBrowserCombos.contains(norm);
  }

  /// 拼接展示标签与快捷键提示（如 `WASM 调试器 (Ctrl+Shift+D)`）
  static String formatWithShortcut(String label, String? shortcut) {
    final norm = normalize(shortcut);
    if (norm == null) return label;
    return label.isEmpty ? norm : '$label ($norm)';
  }

  /// 判断当前全局焦点是否在文本输入控件内
  static bool isEditableTextFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}
