import 'package:flutter/material.dart';
import '../../../core/browser/browser_dsl_store.dart';
import '../../../core/browser/in_app_browser_page.dart';
import '../../components/tv_focusable_card.dart';

/// 网页浏览足迹卡片（只读展示 `BrowserDslStore` 非无痕访问记录，零侵入 `hk_history`）。
class WebHistoryCard extends StatelessWidget {
  final BrowserHistoryEntry entry;
  final VoidCallback onOpen;
  final VoidCallback? onDelete;

  const WebHistoryCard({
    super.key,
    required this.entry,
    required this.onOpen,
    this.onDelete,
  });

  static String formatHost(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return rawUrl.trim();
  }

  static String formatVisitedAgo(int visitedAtMs) {
    if (visitedAtMs <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(visitedAtMs),
    );
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    final dt = DateTime.fromMillisecondsSinceEpoch(visitedAtMs);
    return '${dt.month}/${dt.day}';
  }

  static void openEntry(BuildContext context, BrowserHistoryEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => InAppBrowserPage(url: entry.url, title: entry.title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final host = formatHost(entry.url);
    final ago = formatVisitedAgo(entry.visitedAt);

    return TvFocusable(
      key: ValueKey('web_history_item_${entry.id}'),
      onTap: onOpen,
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.public_rounded, size: 20, color: colors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title.trim().isNotEmpty ? entry.title.trim() : host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ago.isNotEmpty ? '$host · $ago' : host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  key: ValueKey('web_history_delete_${entry.id}'),
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: theme.hintColor.withOpacity(0.75)),
                  tooltip: '删除此条网页记录',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 网页浏览历史列表渲染与安全读取辅助。
class WebHistorySectionHelper {
  WebHistorySectionHelper._();

  static Future<List<BrowserHistoryEntry>> loadSafe({int limit = 100}) async {
    try {
      return await BrowserDslStore.instance.getHistory(limit: limit);
    } catch (_) {
      return const [];
    }
  }

  static Widget buildList({
    required List<BrowserHistoryEntry> entries,
    required ValueChanged<BrowserHistoryEntry> onOpen,
    ValueChanged<BrowserHistoryEntry>? onDelete,
  }) {
    if (entries.isEmpty) {
      return const Center(
        child: Text('暂无网页浏览记录', style: TextStyle(color: Colors.grey)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final entry = entries[idx];
        return WebHistoryCard(
          entry: entry,
          onOpen: () => onOpen(entry),
          onDelete: onDelete == null ? null : () => onDelete(entry),
        );
      },
    );
  }
}
