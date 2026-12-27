import 'package:deepcloud_mobile/presentation/pages/sync/app_info_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppInfoDialog 小屏下三个操作按钮横向等宽排布于全宽完成按钮上方，无溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppInfoDialog())),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    final logRect = tester.getRect(find.text('更新日志'));
    final updRect = tester.getRect(find.text('检查更新'));
    final copyRect = tester.getRect(find.text('复制全部'));
    final doneRect = tester.getRect(find.text('完成'));

    expect((logRect.center.dy - updRect.center.dy).abs(), lessThan(4));
    expect((updRect.center.dy - copyRect.center.dy).abs(), lessThan(4));
    expect(logRect.left, lessThan(updRect.left));
    expect(updRect.left, lessThan(copyRect.left));
    expect(doneRect.top, greaterThan(copyRect.bottom));
  });

  testWidgets('AppInfoDialog 宽屏下全部操作按钮单行水平分布，无溢出', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppInfoDialog())),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    final logRect = tester.getRect(find.text('更新日志'));
    final doneRect = tester.getRect(find.text('完成'));
    expect((logRect.center.dy - doneRect.center.dy).abs(), lessThan(8));
    expect(doneRect.left, greaterThan(logRect.right));
  });
}
