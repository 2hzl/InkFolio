import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/browser/browser_dsl_store.dart';
import 'package:deepcloud_mobile/presentation/pages/favorites/history_list_tab_view.dart';
import 'package:deepcloud_mobile/presentation/pages/favorites/web_history_card.dart';

void main() {
  testWidgets('HistoryListTabView 在来源下拉展示网页浏览历史，支持切换、打开与删除且不侵入 hk_history',
      (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final webEntries = [
      BrowserHistoryEntry(
        id: 'w1',
        title: 'MDN 文档',
        url: 'https://developer.mozilla.org/zh-CN/',
        visitedAt: now - 120000,
      ),
      BrowserHistoryEntry(
        id: 'w2',
        title: 'GitHub',
        url: 'https://github.com/trending',
        visitedAt: now - 3600000,
      ),
    ];

    String selected = '全部';
    BrowserHistoryEntry? opened;
    BrowserHistoryEntry? deleted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => HistoryListTabView(
              history: const [
                {
                  'id': 1,
                  'rule_title': '影客',
                  'series_title': '明日乐园',
                  'episode_title': '第1集',
                  'media_type': 'video',
                  'progress': 60,
                  'duration': 600,
                },
              ],
              historyRules: const ['全部', '影客'],
              historyRuleCounts: const {'影客': 1},
              displayList: const [
                {
                  'id': 1,
                  'rule_title': '影客',
                  'series_title': '明日乐园',
                  'episode_title': '第1集',
                  'media_type': 'video',
                  'progress': 60,
                  'duration': 600,
                },
              ],
              selectedHistoryRule: selected,
              rulesByTitle: const {},
              hasMore: false,
              isLoadingMore: false,
              onLoadMore: () {},
              onSelectHistoryRule: (v) => setState(() => selected = v),
              onOpenHistoryItem: (_) {},
              webHistory: webEntries,
              onOpenWebHistory: (e) => opened = e,
              onRemoveWebHistory: (e) => deleted = e,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认仍展示媒体足迹，但下拉中已出现「网页浏览 (2)」
    expect(find.text('明日乐园'), findsOneWidget);
    expect(find.byKey(const ValueKey('history_rule_dropdown')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('history_rule_dropdown')));
    await tester.pumpAndSettle();
    expect(find.text('网页浏览'), findsOneWidget);

    await tester.tap(find.text('网页浏览').last);
    await tester.pumpAndSettle();

    expect(find.text('MDN 文档'), findsOneWidget);
    expect(find.textContaining('developer.mozilla.org'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.textContaining('github.com'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('web_history_item_w1')));
    expect(opened?.id, 'w1');
    await tester.tap(find.byKey(const ValueKey('web_history_delete_w2')));
    expect(deleted?.id, 'w2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('仅存网页历史（hk_history 为空）时直接展示网页浏览记录', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = BrowserHistoryEntry(
      id: 'only_w1',
      title: '维基百科',
      url: 'https://zh.wikipedia.org/',
      visitedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryListTabView(
            history: const [],
            historyRules: const ['全部'],
            historyRuleCounts: const {},
            displayList: const [],
            selectedHistoryRule: '全部',
            rulesByTitle: const {},
            hasMore: false,
            isLoadingMore: false,
            onLoadMore: () {},
            onSelectHistoryRule: (_) {},
            onOpenHistoryItem: (_) {},
            webHistory: [entry],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(WebHistoryCard), findsOneWidget);
    expect(find.text('维基百科'), findsOneWidget);
    expect(find.text('暂无播放足迹'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
