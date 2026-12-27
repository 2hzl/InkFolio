import 'dart:async';
import 'package:deepcloud_mobile/core/dsl/dsl_action_executor.dart';
import 'package:deepcloud_mobile/core/dsl/dsl_isolate_executor.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/host_slot_context_hub.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_bridge_dispatcher.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_permission_store.dart';
import 'package:deepcloud_mobile/domain/dsl/deep_page_models.dart';
import 'package:deepcloud_mobile/presentation/dsl/dsl_sidebar_panel_host.dart';
import 'package:deepcloud_mobile/presentation/dsl/dsl_v3_controls_builder.dart';
import 'package:deepcloud_mobile/presentation/kernel/custom_slot_dialogs.dart';
import 'package:deepcloud_mobile/presentation/kernel/domain_custom_slots_host.dart';
import 'package:deepcloud_mobile/presentation/kernel/dsl_extension_slot_widget.dart';
import 'package:deepcloud_mobile/presentation/kernel/player_panel_controller.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StaleRaceExecutor extends DslIsolateExecutor {
  final Map<String, Completer<DslPipelineOutcome>> completers = {};
  final List<String> seenKeywords = [];
  final List<CancelToken?> seenTokens = [];

  @override
  Future<DslPipelineOutcome> execute(
    DeepAppPackage pkg,
    String pipelineName,
    Map<String, dynamic> context, {
    CancelToken? cancelToken,
    bool bypassCache = false,
    int callDepth = 0,
    void Function(dynamic)? onPartialData,
    Future<({int status, String body, String finalUrl})> Function(
            Map<String, dynamic>)?
        customHttpAdapter,
  }) {
    final route = context['route'] is Map ? context['route'] as Map : const {};
    final kw = '${route['keyword'] ?? ''}';
    seenKeywords.add(kw);
    seenTokens.add(cancelToken);
    final c = Completer<DslPipelineOutcome>();
    completers[kw] = c;
    return c.future;
  }
}

void main() {
  setUp(() {
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserCustomSlotStore.instance.resetForTest();
    UserSlotMountStore.instance.resetForTest();
    HostSlotContextHub.instance.resetForTest();
    DslSidebarPanelHost.testAppResolver = null;
    WebBundlePermissionStore.instance.configureForTest(
      read: (_) async => null,
      write: (_, __) async {},
    );
  });

  tearDown(() {
    DslSidebarPanelHost.testAppResolver = null;
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserCustomSlotStore.instance.resetForTest();
    UserSlotMountStore.instance.resetForTest();
    HostSlotContextHub.instance.resetForTest();
  });

  test('DslExtensionSlotWidget resolves custom.* globally without requiring scope: host', () {
    expect(
      DslExtensionSlotWidget.resolveSlotNameFor('my-app', const {'slot': 'custom.demo'}),
      'custom.demo',
    );
    expect(
      DslExtensionSlotWidget.resolveSlotNameFor('my-app', const {'slot': 'panel'}),
      'app:my-app.panel',
    );
    expect(
      DslExtensionSlotWidget.resolveSlotNameFor(
        'my-app',
        const {'slot': 'player.overlay', 'scope': 'host'},
      ),
      'player.overlay',
    );
  });

  testWidgets('DslSidebarPanelHost reacts to initialContext updates and exposes host/slotData',
      (tester) async {
    HostSlotContextHub.instance.updateHostContext(
      surface: 'home',
      currentRuleId: 'rule_123',
      currentRuleTitle: '示例影视',
      themeBrightness: 'dark',
    );

    final pkg = DeepAppPackage.fromJson({
      'kind': 'deepcloud-app',
      'schemaVersion': 3,
      'app': {'id': 'slot-echo', 'name': 'EchoSlot', 'entryPage': 'home'},
      'pages': {
        'home': {
          'title': 'Echo',
          'onLoad': [
            {
              'type': 'setState',
              'patch': {
                'kw': r'${route.slotData.keyword}',
                'ruleTitle': r'${route.host.currentRuleTitle}',
              },
            },
          ],
          'root': {
            'id': 'r',
            'type': 'Page',
            'children': [
              {
                'id': 't1',
                'type': 'Text',
                'props': {'text': r'KW=${state.kw}|RULE=${state.ruleTitle}'},
              },
            ],
          },
        },
      },
    });
    DslSidebarPanelHost.testAppResolver = (_) async => pkg;

    const desc = ContributedSlotDescriptor(
      id: 'echo',
      providerId: 'slot-echo',
      slot: 'custom.echo',
      label: 'Echo',
      carrier: 'dsl',
      target: {'appId': 'slot-echo', 'entryPage': 'home'},
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DslSidebarPanelHost(
            slot: desc,
            initialContext: {'keyword': 'first'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('KW=first|RULE=示例影视'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DslSidebarPanelHost(
            slot: desc,
            initialContext: {'keyword': 'second'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('KW=second|RULE=示例影视'), findsOneWidget);
  });

  test('slotEmit and WebBundle slot.emit dispatch events back to parent channel', () async {
    final received = <(String, Map<String, dynamic>)>[];
    final ch = HostSlotContextHub.instance.registerEventChannel(
      (name, payload) => received.add((name, payload)),
    );

    final pkg = DeepAppPackage.fromJson({
      'kind': 'deepcloud-app',
      'schemaVersion': 3,
      'app': {'id': 'emitter', 'name': 'Emitter', 'entryPage': 'home'},
      'pages': {
        'home': {
          'title': 'Emitter',
          'root': {'id': 'r', 'type': 'Page', 'children': []},
        },
      },
    });

    final exec = DslActionExecutor(pipelineExecutor: DslIsolateExecutor());
    await exec.executeActions(
      actions: const [
        {
          'type': 'slotEmit',
          'event': 'pick',
          'payload': {'id': 'ep-1'},
        },
      ],
      pkg: pkg,
      state: const {},
      route: {'__slotEventChannel': ch},
      form: const {},
      onStateUpdated: (_) {},
      onNavigate: (_, __) {},
    );

    expect(received.length, 1);
    expect(received.first.$1, 'pick');
    expect(received.first.$2['id'], 'ep-1');

    final dispatcher = WebBundleBridgeDispatcher(
      providerId: 'bundle-x',
      permissions: const ['player.read'],
      slotEventEmitter: (name, payload) =>
          HostSlotContextHub.instance.emitToChannel(ch, name, payload),
    );
    final resp = await dispatcher.handleRawArgs([
      {
        'method': 'slot.emit',
        'payload': {
          'event': 'select',
          'payload': {'value': 42},
        },
      },
    ]);
    expect(resp['ok'], isTrue);
    expect(received.length, 2);
    expect(received.last.$1, 'select');
    expect(received.last.$2['value'], 42);
  });

  testWidgets('HostSlotContextHub detects player custom slots and DomainCustomSlotsHost has zero footprint when empty',
      (tester) async {
    UserCustomSlotStore.instance.seedForTest(const [
      CustomSlotDefinition(
        id: 'custom.video_tools',
        label: '视频工具箱',
        domain: CustomSlotDomainKey.videoPlayer,
      ),
      CustomSlotDefinition(
        id: 'custom.home_tip',
        label: '主页贴士',
        domain: CustomSlotDomainKey.home,
      ),
    ]);

    expect(HostSlotContextHub.isPlayerDomainSlot('player.sidePanel'), isTrue);
    expect(HostSlotContextHub.isPlayerDomainSlot('custom.video_tools'), isTrue);
    expect(HostSlotContextHub.isPlayerDomainSlot('custom.home_tip'), isFalse);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DomainCustomSlotsHost(domain: CustomSlotDomainKey.home),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('custom.home_tip'), findsNothing);

    ContributionRegistry.instance.extensions.setUserMounts([
      const ContributedSlotDescriptor(
        id: 'act_tip',
        providerId: 'tip-ext',
        slot: 'custom.home_tip',
        label: '点我触发',
        carrier: 'action',
      ),
    ]);
    ContributionRegistry.instance.notifyContributionChanged();
    await tester.pumpAndSettle();
    expect(find.text('custom.home_tip'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '点我触发'), findsOneWidget);
  });

  test('WebBundlePermissionStore.recordOf and revoke round-trip cleanly', () async {
    await WebBundlePermissionStore.instance.recordDecision(
      providerId: 'wb-1',
      granted: const ['net.request'],
      denied: const ['player.capture'],
    );
    final rec = WebBundlePermissionStore.instance.recordOf('wb-1');
    expect(rec.granted, {'net.request'});
    expect(rec.denied, {'player.capture'});

    await WebBundlePermissionStore.instance.revoke('wb-1');
    final after = WebBundlePermissionStore.instance.recordOf('wb-1');
    expect(after.granted, isEmpty);
    expect(after.denied, isEmpty);
  });

  test('ExtensionSlot accepts single-Map props.onEvent, List props.onEvent, and node.events', () {
    final triggered = <String>[];
    Widget buildFor(DeepNodeDefinition node) => DslV3ControlsBuilder.buildIfMatched(
          node: node,
          props: node.props,
          bound: null,
          exprScope: const {},
          buildChild: (_, {item, index, siblingItems}) => const SizedBox.shrink(),
          onTrigger: (acts, {item, index, event}) {
            triggered.add('${acts.first['type']}:${event?['name']}:${event?['id']}');
          },
          hostAppId: 'host-a',
        )!;

    final mapNode = DeepNodeDefinition.fromJson({
      'id': 's1',
      'type': 'ExtensionSlot',
      'props': {
        'slot': 'custom.demo',
        'onEvent': {'type': 'toast', 'message': 'hi'},
      },
    });
    final listNode = DeepNodeDefinition.fromJson({
      'id': 's2',
      'type': 'ExtensionSlot',
      'props': {
        'slot': 'custom.demo',
        'onEvent': [
          {'type': 'setState', 'patch': {}},
        ],
      },
    });
    final eventsNode = DeepNodeDefinition.fromJson({
      'id': 's3',
      'type': 'ExtensionSlot',
      'props': {'slot': 'custom.demo'},
      'events': {
        'onEvent': [
          {'type': 'navigate', 'page': 'detail'},
        ],
      },
    });

    (buildFor(mapNode) as DslExtensionSlotWidget).onSlotEvent!('ev1', {'id': '1'});
    (buildFor(listNode) as DslExtensionSlotWidget).onSlotEvent!('ev2', {'id': '2'});
    (buildFor(eventsNode) as DslExtensionSlotWidget).onSlotEvent!('ev3', {'id': '3'});
    expect(triggered, ['toast:ev1:1', 'setState:ev2:2', 'navigate:ev3:3']);
  });

  testWidgets('PlayerBottomReservedSlotsBar merges audioPlayer custom slots cleanly', (tester) async {
    UserCustomSlotStore.instance.seedForTest(const [
      CustomSlotDefinition(
        id: 'custom.audio_eq',
        label: '均衡器扩展',
        domain: CustomSlotDomainKey.audioPlayer,
        presentation: SlotPresentation.modal,
      ),
    ]);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlayerBottomReservedSlotsBar(mediaType: 'audio'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bottom_slot_custom.audio_eq')), findsNothing);

    ContributionRegistry.instance.extensions.setUserMounts([
      const ContributedSlotDescriptor(
        id: 'eq_btn',
        providerId: 'eq-ext',
        slot: 'custom.audio_eq',
        label: '均衡器',
        icon: 'tune',
        carrier: 'action',
      ),
    ]);
    ContributionRegistry.instance.notifyContributionChanged();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bottom_slot_eq-ext::eq_btn')), findsOneWidget);
  });

  testWidgets('DomainCustomSlotsHost respects modal presentation and opens Dialog', (tester) async {
    UserCustomSlotStore.instance.seedForTest(const [
      CustomSlotDefinition(
        id: 'custom.home_modal',
        label: '弹窗扩展',
        domain: CustomSlotDomainKey.home,
        presentation: SlotPresentation.modal,
      ),
    ]);
    ContributionRegistry.instance.extensions.setUserMounts([
      const ContributedSlotDescriptor(
        id: 'modal_act',
        providerId: 'modal-ext',
        slot: 'custom.home_modal',
        label: '打开工具弹窗',
        carrier: 'action',
      ),
    ]);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DomainCustomSlotsHost(domain: CustomSlotDomainKey.home),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final btn = find.byKey(const ValueKey('custom_slot_modal_btn_custom.home_modal'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
  });

  test('kCreatableCustomSlotDomains excludes mediaPipeline', () {
    expect(kCreatableCustomSlotDomains, isNot(contains(CustomSlotDomainKey.mediaPipeline)));
    expect(
      slotManageDomainToCustomKey(SlotManageDomain.mediaPipeline),
      CustomSlotDomainKey.home,
    );
  });

  testWidgets('DslSidebarPanelHost cancels and ignores stale in-flight onLoad on rapid context change',
      (tester) async {
    final fakeExec = _StaleRaceExecutor();
    final pkg = DeepAppPackage.fromJson({
      'kind': 'deepcloud-app',
      'schemaVersion': 3,
      'app': {'id': 'race-app', 'name': 'RaceApp', 'entryPage': 'home'},
      'pages': {
        'home': {
          'title': 'Race',
          'onLoad': [
            {
              'type': 'fetchPipeline',
              'pipeline': 'search',
              'assignTo': 'result',
            },
          ],
          'root': {
            'id': 'r',
            'type': 'Page',
            'children': [
              {'id': 't', 'type': 'Text', 'props': {'text': r'OUT=${state.result}'}},
            ],
          },
        },
      },
    });
    DslSidebarPanelHost.testAppResolver = (_) async => pkg;

    const desc = ContributedSlotDescriptor(
      id: 'race',
      providerId: 'race-app',
      slot: 'custom.race',
      label: 'Race',
      carrier: 'dsl',
      target: {'appId': 'race-app', 'entryPage': 'home'},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DslSidebarPanelHost(
            slot: desc,
            initialContext: const {'keyword': 'slow'},
            customExecutor: fakeExec,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(fakeExec.seenKeywords, ['slow']);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DslSidebarPanelHost(
            slot: desc,
            initialContext: const {'keyword': 'fast'},
            customExecutor: fakeExec,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(fakeExec.seenKeywords, ['slow', 'fast']);
    expect(fakeExec.seenTokens.first?.isCancelled, isTrue);

    fakeExec.completers['fast']!.complete(
      const DslPipelineOutcome(data: 'FAST_OK', fromCache: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('OUT=FAST_OK'), findsOneWidget);

    // Late stale response must NOT overwrite FAST_OK
    fakeExec.completers['slow']!.complete(
      const DslPipelineOutcome(data: 'STALE_OLD', fromCache: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('OUT=FAST_OK'), findsOneWidget);
    expect(find.text('OUT=STALE_OLD'), findsNothing);
  });
}
