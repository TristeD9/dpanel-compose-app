import 'package:dcompose/core/router/app_router.dart';
import 'package:dcompose/core/theme/app_theme.dart';
import 'package:dcompose/core/widgets/switch_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<BuildContext> mountPage(
  WidgetTester tester, {
  bool dark = false,
  VoidCallback? onTap,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(bottom: 24),
          textScaler: TextScaler.linear(1.3),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: HomeBarLayout.bottomGap),
                child: LiquidGlassTabBar(selectedIndex: 3, onSelected: (_) {}),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return tester.element(find.byType(LiquidGlassTabBar));
}

Future<void> animateIn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  const short = '已切换到 NAS';
  Finder capsule(String text) =>
      find.ancestor(of: find.text(text), matching: find.byType(BackdropFilter));

  testWidgets('短提示按内容收窄，避开底栏，不拦截点击并自动消失', (tester) async {
    var tapped = false;
    final context = await mountPage(tester, onTap: () => tapped = true);
    showSwitchNotice(context, short);
    await animateIn(tester);
    final rect = tester.getRect(capsule(short));
    expect(rect.width, lessThan(280));
    expect(rect.center.dx, closeTo(160, .1));
    expect(
      rect.bottom,
      closeTo(tester.getTopLeft(find.byType(LiquidGlassTabBar)).dy - 14, .1),
    );
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    await tester.tapAt(rect.center);
    expect(tapped, isTrue);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.text(short), findsNothing);
  });

  testWidgets('深色模式连续切换替换旧消息，长错误在窄屏换行并延长展示', (tester) async {
    final context = await mountPage(tester, dark: true);
    showSwitchNotice(context, short);
    await animateIn(tester);
    final height = tester.getSize(capsule(short)).height;
    const error = '切换失败: 无法连接到家庭影音服务器，请检查网络和端口配置';
    showSwitchNotice(context, error, error: true);
    await animateIn(tester);
    expect(find.text(short), findsNothing);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(tester.getSize(capsule(error)).height, greaterThan(height));
    expect(tester.getSize(capsule(error)).width, lessThanOrEqualTo(280));
    expect(
      tester.widget<Text>(find.text(error)).style!.color!.computeLuminance(),
      greaterThan(.6),
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(error), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text(error), findsNothing);
  });
}
