import 'dart:convert';
import 'dart:typed_data';
import 'package:deepcloud_mobile/core/auth/cloud_auth_service.dart';
import 'package:deepcloud_mobile/core/config/workspace_mode_preferences.dart';
import 'package:deepcloud_mobile/core/market/ink_wallet_service.dart';
import 'package:deepcloud_mobile/core/market/notification_inbox_service.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/presentation/components/hiker_accordion_sidebar.dart';
import 'package:deepcloud_mobile/presentation/components/hiker_sidebar_checkin_bar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _SidebarMockAdapter implements HttpClientAdapter {
  final int unreadCount;
  final int balance;

  _SidebarMockAdapter({
    this.unreadCount = 0,
    this.balance = 10,
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    Map<String, dynamic> data = {};
    if (path.contains('badge') || path.contains('unread')) {
      data = {'unreadCount': unreadCount};
    } else if (path.contains('ink/me')) {
      data = {
        'balance': balance,
        'checkedInToday': false,
      };
    }
    return ResponseBody.fromString(
      jsonEncode({'code': '200', 'message': 'success', 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleRules = [
    HikerRule(id: 'r1', title: '测试应用', group: '影视', url: 'hiker://empty'),
  ];

  setUp(() {
    WorkspaceModePreferences.instance.resetForTest(freeAssemblyMode: false);
    WorkspaceModePreferences.instance.debugReaderOverride = (_) async => null;
    WorkspaceModePreferences.instance.debugWriterOverride = (_, __) async {};
    NotificationInboxService.instance.reset();
    InkWalletService.instance.clearCache();
  });

  tearDown(() {
    WorkspaceModePreferences.instance.resetForTest(freeAssemblyMode: false);
    NotificationInboxService.instance.reset();
    InkWalletService.instance.clearCache();
    CloudAuthService.instance.setSessionForTesting(
      loggedIn: false,
      offlineGuestMode: false,
      sessionHydrated: true,
    );
    CloudAuthService.instance.dioForTesting = Dio();
  });

  testWidgets('narrow 330px sidebar renders checkin bar without drop icon or overflow', (tester) async {
    CloudAuthService.instance.dioForTesting = Dio()
      ..httpClientAdapter = _SidebarMockAdapter(unreadCount: 3, balance: 1234);
    CloudAuthService.instance.setSessionForTesting(
      token: 'tok',
      userId: '1',
      username: 'admin',
      loggedIn: true,
      offlineGuestMode: false,
      sessionHydrated: true,
    );
    NotificationInboxService.instance.setUnreadCountForTesting(3);

    await tester.binding.setSurfaceSize(const Size(330, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 330,
            height: 760,
            child: HikerAccordionSidebar(
              rules: sampleRules,
              currentRule: null,
              onSelectRule: (_) {},
              onRefreshRules: () {},
              onOpenImport: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.water_drop_rounded), findsNothing);
    expect(find.byKey(const ValueKey('sidebar_checkin_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar_inbox_unread_badge')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('checkin bar caps unread count badge at 99+', (tester) async {
    CloudAuthService.instance.dioForTesting = Dio()
      ..httpClientAdapter = _SidebarMockAdapter(unreadCount: 128);
    CloudAuthService.instance.setSessionForTesting(
      token: 'tok',
      userId: '2',
      username: 'alice',
      loggedIn: true,
      offlineGuestMode: false,
      sessionHydrated: true,
    );
    NotificationInboxService.instance.setUnreadCountForTesting(128);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 148,
            child: HikerSidebarCheckinBar(compact: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('sidebar_inbox_unread_badge')), findsOneWidget);
    expect(find.text('99+'), findsOneWidget);
    expect(find.byIcon(Icons.water_drop_rounded), findsNothing);
  });

  testWidgets('wide developer sidebar shows external indicator only on sources and slots', (tester) async {
    CloudAuthService.instance.dioForTesting = Dio()
      ..httpClientAdapter = _SidebarMockAdapter(unreadCount: 0);
    CloudAuthService.instance.setSessionForTesting(
      token: 'tok',
      userId: '3',
      username: 'dev',
      loggedIn: true,
      offlineGuestMode: false,
      sessionHydrated: true,
    );
    await WorkspaceModePreferences.instance.setDeveloperMode(true);

    await tester.binding.setSurfaceSize(const Size(720, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerAccordionSidebar(
            rules: sampleRules,
            currentRule: null,
            onSelectRule: (_) {},
            onRefreshRules: () {},
            onOpenImport: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final sourcesArrow = find.descendant(
      of: find.byKey(const ValueKey('sidebar_nav_sources')),
      matching: find.byIcon(Icons.north_east_rounded),
    );
    final slotsArrow = find.descendant(
      of: find.byKey(const ValueKey('sidebar_nav_slots')),
      matching: find.byIcon(Icons.north_east_rounded),
    );
    final historyArrow = find.descendant(
      of: find.byKey(const ValueKey('sidebar_nav_history')),
      matching: find.byIcon(Icons.north_east_rounded),
    );
    final appsArrow = find.descendant(
      of: find.byKey(const ValueKey('sidebar_nav_apps')),
      matching: find.byIcon(Icons.north_east_rounded),
    );
    expect(sourcesArrow, findsOneWidget);
    expect(slotsArrow, findsOneWidget);
    expect(historyArrow, findsNothing);
    expect(appsArrow, findsNothing);
  });
}
