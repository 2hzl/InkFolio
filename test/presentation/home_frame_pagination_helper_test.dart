import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/domain/models/page_frame.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/domain/models/rule_item.dart';
import 'package:deepcloud_mobile/presentation/pages/home/home_frame_pagination_helper.dart';

void main() {
  final rule = HikerRule(id: 'shuqi', title: '书旗小说', url: 'hiker://empty');

  test('仅对非首页且带 fypage/autoPage 并缓存 resolvedCode 的栈帧启用分页', () {
    final homeFrame = PageFrame(
      sessionId: 's0',
      rule: rule,
      entry: 'home',
      targetUrl: 'hiker://empty#page=fypage#',
      pageTitle: '书旗小说',
      resolvedCode: 'setResult([]);',
    );
    final noFlagSub = PageFrame(
      sessionId: 's1',
      rule: rule,
      entry: 'subpage',
      targetUrl: 'hiker://empty#noHistory#',
      pageTitle: '详情',
      resolvedCode: 'setResult([]);',
    );
    final validSub = PageFrame(
      sessionId: 's2',
      rule: rule,
      entry: 'subpage',
      targetUrl: 'hiker://empty#page=fypage#noHistory#',
      pageTitle: '开始阅读（第 1 章）',
      resolvedCode: r'$.require("shuqi").readPage(d, b, i); setResult(d);',
      items: [RuleItem(title: '第一章正文')],
    );

    expect(HomeFramePaginationHelper.supportsFramePagination(homeFrame), isFalse);
    expect(HomeFramePaginationHelper.supportsFramePagination(noFlagSub), isFalse);
    expect(HomeFramePaginationHelper.supportsFramePagination(validSub), isTrue);
  });

  test('loadNextFramePage 按 pageIndex+1 追加下一章，返回空列表时标记 hasMore=false', () async {
    final requestedPages = <int>[];
    final page1 = PageFrame(
      sessionId: 's2',
      rule: rule,
      entry: 'subpage',
      targetUrl: 'hiker://empty#page=fypage#noHistory#',
      pageTitle: '开始阅读（第 1 章）',
      resolvedCode: 'setResult([]);',
      items: [RuleItem(title: '第 1 章正文')],
    );

    final page2 = await HomeFramePaginationHelper.loadNextFramePage(
      frame: page1,
      executor: (frame, nextPage) async {
        requestedPages.add(nextPage);
        return [RuleItem(title: '第 2 章正文')];
      },
    );

    expect(page2, isNotNull);
    expect(requestedPages, [2]);
    expect(page2!.pageIndex, 2);
    expect(page2.hasMore, isTrue);
    expect(page2.items.map((e) => e.title).toList(), ['第 1 章正文', '第 2 章正文']);

    final page3 = await HomeFramePaginationHelper.loadNextFramePage(
      frame: page2,
      executor: (frame, nextPage) async {
        requestedPages.add(nextPage);
        return const [];
      },
    );
    expect(requestedPages, [2, 3]);
    expect(page3!.hasMore, isFalse);
    expect(page3.items.length, 2);

    // hasMore == false 后不再发起请求
    final page4 = await HomeFramePaginationHelper.loadNextFramePage(
      frame: page3,
      executor: (_, nextPage) async {
        requestedPages.add(nextPage);
        return [RuleItem(title: '不应加载')];
      },
    );
    expect(page4, isNull);
    expect(requestedPages, [2, 3]);
  });
}
