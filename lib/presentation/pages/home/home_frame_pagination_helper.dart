import 'package:flutter/foundation.dart';
import '../../../core/engine/hiker_isolate_runner.dart';
import '../../../core/router/hiker_page_flags.dart';
import '../../../domain/models/page_frame.dart';
import '../../../domain/models/rule_item.dart';

/// HomePage 子栈帧（如桌面端《书旗小说》阅读页）自动分页加载器。
/// 识别 `targetUrl` 含 `#page=fypage#` / `#autoPage#` / `fypage` 且缓存了 `resolvedCode` 的非首页帧。
class HomeFramePaginationHelper {
  HomeFramePaginationHelper._();

  static bool supportsFramePagination(PageFrame frame) =>
      frame.entry != 'home' &&
      (frame.resolvedCode?.trim().isNotEmpty ?? false) &&
      HikerPageFlags.parse(frame.targetUrl).supportsPagination;

  static Future<PageFrame?> loadNextFramePage({
    required PageFrame frame,
    Future<List<RuleItem>> Function(PageFrame frame, int nextPage)? executor,
  }) async {
    if (!frame.hasMore || frame.isLoading || !supportsFramePagination(frame)) {
      return null;
    }
    final nextPage = frame.pageIndex + 1;
    final List<RuleItem> moreItems;
    if (executor != null) {
      moreItems = await executor(frame, nextPage);
    } else {
      final engine = HikerIsolateRunner.acquire(rule: frame.rule);
      try {
        await engine.initSandbox(
          currentUrl: frame.targetUrl,
          page: nextPage,
          input: frame.targetUrl,
          initialHtml: frame.parentHtml,
          initialPageParams: frame.pageParams,
        );
        moreItems = await engine.executeCode(frame.resolvedCode!);
      } catch (e) {
        debugPrint('[HomeFramePagination] 加载第 $nextPage 页失败: $e');
        return null;
      } finally {
        engine.recycleOrDispose();
      }
    }
    if (moreItems.isEmpty) {
      return frame.copyWith(hasMore: false);
    }
    return frame.copyWith(
      pageIndex: nextPage,
      items: List<RuleItem>.from(frame.items)..addAll(moreItems),
    );
  }
}
