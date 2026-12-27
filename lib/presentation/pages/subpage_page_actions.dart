part of 'subpage_page.dart';

extension _SubpagePageActions on _SubpagePageState {
  Future<(HikerRule, String?)> _resolveEffectiveRule() {
    final cleanPath = _activeUrl
        .replaceFirst(RegExp(r'^hiker:\/\/page\/'), '')
        .split('?')[0]
        .split('#')[0]
        .trim();
    return SubpageRuleResolver.resolve(
      activeUrl: _activeUrl,
      cleanPath: cleanPath.isNotEmpty ? cleanPath : widget.subpagePath,
      fallbackRule: _effectiveRule ?? widget.rule,
    );
  }

  void _handleSubpageItemTap(RuleItem item) {
    final activeRule = _effectiveRule ?? widget.rule;
    final targetUrl = (item.url ?? '').trim();
    if (_dispatchInputToNextAction(item, targetUrl, activeRule)) return;

    final detailTitle = HomeInlinePlayerHost.extractDramaTitleFromItems(_items);
    HikerActionDispatcher.dispatchClick(
      context: context,
      item: item.copyWith(
        extra: ComicContextHelper.buildClickExtra(
          item: item,
          seriesTitle: ComicContextHelper.resolveSeriesTitle(
            item,
            widget.parentItem,
            detailTitle,
            _pageTitle,
          ),
          detailUrl: _activeUrl,
          frameItems: _items,
          baseExtra: _jsEngine?.pageParams,
        ),
      ),
      rule: activeRule,
      onVarChanged: (k, v) =>
          HikerIsolateRunner.enqueueVarWrite(k, v, activeRule.title),
      onRefresh: _initSubpage,
      onBack: (refresh) {
        if (mounted) SafeNavigator.safePop(context, refresh);
      },
      onUpdateItems: (items) => _updateItems((_) => items),
      onUiAction: (action) {
        HikerUiActionBatcher.enqueueFor(
          this,
          action,
          (batch) => _updateItems(
            (items) => HikerUiActions.applyActions(items, batch),
          ),
        );
      },
      onPlayVideo: (videoUrl, title) =>
          _openSubpageVideo(item, activeRule, videoUrl, title),
      currentUrl: _activeUrl,
      currentHtml: _jsEngine?.preloadedHtml ?? widget.parentHtml,
      currentItems: _items,
    );
  }

  bool _dispatchInputToNextAction(
    RuleItem item,
    String targetUrl,
    HikerRule activeRule,
  ) {
    if (item.colType != ArticleColType.input ||
        (targetUrl != 'hiker://empty' && targetUrl.isNotEmpty)) {
      return false;
    }
    InteractiveInputTile.syncOnChange(
      item.extra['onChange']?.toString(),
      item.input ?? '',
      ruleTitle: activeRule.title,
    );
    final next = _items.cast<RuleItem?>().firstWhere(
          (it) => _isNextActionItem(it, item),
          orElse: () => null,
        );
    if (next == null) return false;
    _handleSubpageItemTap(next);
    return true;
  }

  bool _isNextActionItem(RuleItem? item, RuleItem current) {
    if (item == null || item == current) return false;
    final url = (item.url ?? '').trim();
    if (url.isEmpty || url == 'hiker://empty') return false;
    if (item.colType == ArticleColType.pic1Full ||
        item.colType == ArticleColType.pic1Center) {
      return false;
    }
    return url.contains('@lazyRule=') ||
        url.contains('@rule=') ||
        url.contains('toast://') ||
        url.startsWith('http');
  }

  void _openSubpageVideo(
    RuleItem item,
    HikerRule activeRule,
    String videoUrl,
    String title,
  ) {
    final safeUrl = videoUrl.trim();
    final safeTitle = title.trim().isNotEmpty ? title.trim() : item.title;
    if (HikerMediaRouter.tryDispatchAudio(
      context,
      url: safeUrl,
      title: safeTitle,
      rule: activeRule,
      detailUrl: _activeUrl,
      items: _items,
      anchorItem: item,
    )) {
      return;
    }
    final fusedUrl = EpisodeCluster.resolveFusedVideoUrl(
      _items,
      item,
      resolvedUrl: safeUrl,
    );
    final playlist = EpisodeCluster.buildPlayerPlaylist(_items, item);
    final pageSeries = PageTitleResolver.sanitize(_pageTitle) ?? '';
    final safeSeriesTitle =
        pageSeries.isNotEmpty && pageSeries != '子页面' ? pageSeries : null;
    final rawItemUrl = (item.url ?? '').trim();
    final pageParams = _jsEngine?.pageParams;
    final detailExtra = pageParams != null && pageParams.isNotEmpty
        ? Map<String, dynamic>.from(pageParams)
        : null;
    PlayerLaunchGuard.pushVideoPlayerRoute(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          videoUrl: fusedUrl.isNotEmpty ? fusedUrl : safeUrl,
          sourceUrl: rawItemUrl.isNotEmpty ? rawItemUrl : null,
          title: safeTitle.isNotEmpty ? safeTitle : '播放',
          seriesTitle: safeSeriesTitle,
          ruleTitle: activeRule.title,
          detailUrl: _activeUrl,
          detailExtra: detailExtra,
          episodes: playlist.episodes.isNotEmpty ? playlist.episodes : null,
          initialEpisodeIndex: playlist.initialIndex,
        ),
      ),
    );
  }

  /// 桌面端独立 `x5_webview_single` 沉浸页的非重叠顶部返回条，防止 Win32 HWND 遮挡返回按钮
  Widget _buildDesktopStandaloneBackBar(
    BuildContext context, {
    required bool showRefresh,
  }) {
    final theme = Theme.of(context);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.dividerColor.withOpacity(0.25), width: 0.8),
        ),
      ),
      child: Row(
        children: [
          ImmersiveBackButton(
            hitSize: 32,
            iconSize: 18,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              HikerRichText.getPlainText(_pageTitle),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (showRefresh)
            IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 18),
              tooltip: '刷新子页面',
              visualDensity: VisualDensity.compact,
              onPressed: _initSubpage,
            ),
          const DesktopWindowControls(),
        ],
      ),
    );
  }

  bool get _supportsPagination =>
      HikerPageFlags.parse(_activeUrl).supportsPagination;

  void _handleSubpageScroll() {
    if (!_supportsPagination ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore ||
        !_scrollController.hasClients) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 300) {
      _loadNextPage();
    }
  }

  Future<void> _loadNextPage() async {
    final code = _cachedSubpageCode;
    final rule = _effectiveRule ?? widget.rule;
    if (code == null || code.isEmpty || _isLoadingMore || !_hasMore) return;
    final epoch = _pageEpoch;
    final nextPage = _currentPage + 1;
    // ignore: invalid_use_of_protected_member
    setState(() => _isLoadingMore = true);
    final engine = HikerIsolateRunner.acquire(rule: rule);
    try {
      final sandboxUrl = HikerActionDispatcher.resolveSubpageExecutionUrl(
        _activeUrl,
        widget.parentItem,
      );
      await engine.initSandbox(
        currentUrl: sandboxUrl,
        page: nextPage,
        input: sandboxUrl,
        initialHtml: widget.parentHtml,
        initialPageParams: _cachedPageParams,
      );
      final moreItems = await engine.executeCode(code);
      if (!mounted || epoch != _pageEpoch) return;
      // ignore: invalid_use_of_protected_member
      setState(() {
        _isLoadingMore = false;
        if (moreItems.isEmpty) {
          _hasMore = false;
        } else {
          _currentPage = nextPage;
          _items = [..._items, ...moreItems];
        }
      });
    } catch (e) {
      debugPrint('[SubpagePage] 加载第 $nextPage 页失败: $e');
      if (mounted && epoch == _pageEpoch) {
        // ignore: invalid_use_of_protected_member
        setState(() => _isLoadingMore = false);
      }
    } finally {
      engine.recycleOrDispose();
    }
  }

  Widget? _buildPaginationFooter(BuildContext context) {
    if (!_supportsPagination) return null;
    if (!_isLoadingMore && _hasMore) return null;
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('subpage_pagination_footer'),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: _isLoadingMore
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('正在加载第 ${_currentPage + 1} 页...',
                      style: TextStyle(fontSize: 12, color: theme.hintColor)),
                ],
              )
            : Text('已加载全部内容',
                style: TextStyle(fontSize: 12, color: theme.hintColor)),
      ),
    );
  }
}
