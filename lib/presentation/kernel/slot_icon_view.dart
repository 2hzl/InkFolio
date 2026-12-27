import 'package:flutter/material.dart';

/// 预置插槽图标目录条目
typedef SlotIconPreset = ({String key, String label, IconData icon});

/// 内置 40+ 精选插槽图标（覆盖调试、浏览器、网络、媒体、音频、阅读、代码、AI、工具等场景）
const List<SlotIconPreset> kSlotIconPresets = [
  (key: 'extension', label: '扩展', icon: Icons.extension_outlined),
  (key: 'bug_report', label: '调试', icon: Icons.bug_report_outlined),
  (key: 'terminal', label: '终端', icon: Icons.terminal_rounded),
  (key: 'code', label: '代码', icon: Icons.code_rounded),
  (key: 'data_object', label: 'JSON', icon: Icons.data_object_rounded),
  (key: 'public', label: '浏览器', icon: Icons.public_rounded),
  (key: 'travel_explore', label: '探索', icon: Icons.travel_explore_rounded),
  (key: 'language', label: '网络', icon: Icons.language_rounded),
  (key: 'wifi_tethering', label: '抓包', icon: Icons.wifi_tethering_rounded),
  (key: 'radar', label: '嗅探', icon: Icons.radar_rounded),
  (key: 'speed', label: '性能', icon: Icons.speed_rounded),
  (key: 'analytics', label: '分析', icon: Icons.analytics_outlined),
  (key: 'auto_awesome', label: '智能', icon: Icons.auto_awesome_outlined),
  (key: 'bolt', label: '快捷', icon: Icons.bolt_rounded),
  (key: 'rocket_launch', label: '启动', icon: Icons.rocket_launch_outlined),
  (key: 'widgets', label: '组件', icon: Icons.widgets_outlined),
  (key: 'dashboard', label: '看板', icon: Icons.dashboard_outlined),
  (key: 'tune', label: '调优', icon: Icons.tune_rounded),
  (key: 'settings', label: '设置', icon: Icons.settings_outlined),
  (key: 'build', label: '工具', icon: Icons.build_outlined),
  (key: 'play', label: '播放', icon: Icons.play_arrow_rounded),
  (key: 'movie', label: '影视', icon: Icons.movie_outlined),
  (key: 'live_tv', label: '直播', icon: Icons.live_tv_rounded),
  (key: 'subtitles', label: '字幕', icon: Icons.subtitles_outlined),
  (key: 'comment', label: '弹幕', icon: Icons.chat_bubble_outline_rounded),
  (key: 'headphones', label: '音频', icon: Icons.headphones_rounded),
  (key: 'music_note', label: '音乐', icon: Icons.music_note_rounded),
  (key: 'graphic_eq', label: '音效', icon: Icons.graphic_eq_rounded),
  (key: 'palette', label: '皮肤', icon: Icons.palette_outlined),
  (key: 'menu_book', label: '阅读', icon: Icons.menu_book_outlined),
  (key: 'description', label: '文档', icon: Icons.description_outlined),
  (key: 'folder', label: '文件', icon: Icons.folder_outlined),
  (key: 'cloud', label: '云端', icon: Icons.cloud_outlined),
  (key: 'download', label: '下载', icon: Icons.download_rounded),
  (key: 'search', label: '搜索', icon: Icons.search_rounded),
  (key: 'star', label: '星标', icon: Icons.star_outline_rounded),
  (key: 'favorite', label: '收藏', icon: Icons.favorite_border_rounded),
  (key: 'bookmark', label: '书签', icon: Icons.bookmark_border_rounded),
  (key: 'groups', label: '房间', icon: Icons.groups_2_outlined),
  (key: 'forum', label: '社区', icon: Icons.forum_outlined),
  (key: 'shield', label: '安全', icon: Icons.shield_outlined),
  (key: 'lock', label: '隐私', icon: Icons.lock_outline_rounded),
  (key: 'layers', label: '图层', icon: Icons.layers_outlined),
  (key: 'visibility', label: '预览', icon: Icons.visibility_outlined),
];

final Map<String, IconData> _presetIconMap = {
  for (final p in kSlotIconPresets) p.key: p.icon,
};

/// 将语义图标名解析为 `IconData`（兼容旧别名）
IconData resolveExtendedSlotIcon(String? name) {
  final clean = (name ?? '').trim();
  if (clean.isEmpty) return Icons.extension_outlined;
  final direct = _presetIconMap[clean];
  if (direct != null) return direct;
  return switch (clean) {
    'file-text' => Icons.description_outlined,
    'sparkles' => Icons.auto_awesome_outlined,
    'group' || 'cast' || 'together' => Icons.groups_2_outlined,
    'tv' => Icons.live_tv_rounded,
    'headset' => Icons.headphones_rounded,
    'chat' => Icons.forum_outlined,
    'globe' || 'browser' || 'web' => Icons.public_rounded,
    'puzzle' => Icons.extension_outlined,
    'bug' || 'devtools' => Icons.bug_report_outlined,
    _ => Icons.extension_outlined,
  };
}

/// 判断图标值是否为 Emoji 表情（支持 `emoji:🐞` 前缀或直接传入非 ASCII 表情符）
bool isEmojiSlotIcon(String? raw) {
  final clean = (raw ?? '').trim();
  if (clean.isEmpty) return false;
  if (clean.startsWith('emoji:')) return clean.substring(6).trim().isNotEmpty;
  if (clean.startsWith('http://') || clean.startsWith('https://')) return false;
  if (RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(clean)) return false;
  return clean.runes.length <= 4;
}

/// 提取 Emoji 文本
String extractEmojiSlotIcon(String raw) {
  final clean = raw.trim();
  return clean.startsWith('emoji:') ? clean.substring(6).trim() : clean;
}

/// 判断图标值是否为网络图片 URL
bool isNetworkImageSlotIcon(String? raw) {
  final clean = (raw ?? '').trim().toLowerCase();
  return clean.startsWith('https://') || clean.startsWith('http://');
}

/// 统一插槽图标渲染器：自动支持内置图标名、Emoji 字符与 `http(s)` 图片 URL
class SlotIconView extends StatelessWidget {
  final String? icon;
  final double size;
  final Color? color;

  const SlotIconView({
    super.key,
    required this.icon,
    this.size = 18,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final clean = (icon ?? '').trim();
    if (isEmojiSlotIcon(clean)) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Text(
            extractEmojiSlotIcon(clean),
            style: TextStyle(fontSize: (size * 0.86).clamp(11.0, 28.0), height: 1.0),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (isNetworkImageSlotIcon(clean)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular((size * 0.24).clamp(3.0, 8.0)),
        child: Image.network(
          clean,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(Icons.extension_outlined, size: size, color: color),
        ),
      );
    }
    return Icon(resolveExtendedSlotIcon(clean), size: size, color: color);
  }
}
