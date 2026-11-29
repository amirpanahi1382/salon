import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:salon_mobile/features/guide/feature_guide_screen.dart';
import 'package:salon_mobile/features/vip/salon_vip_section.dart';

class _TestVipSectionOpen extends VipSectionOpen {
  @override
  bool build() => false;
}

Future<(GoRouter, ProviderContainer)> _pumpGuide(
  WidgetTester tester,
  String path,
) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  final container = ProviderContainer(
    overrides: [vipSectionOpenProvider.overrideWith(_TestVipSectionOpen.new)],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: path,
    routes: [
      GoRoute(
        path: '/guide/vip',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.vip),
      ),
      GoRoute(
        path: '/guide/ordinary',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.ordinary),
      ),
      GoRoute(
        path: '/guide/vip-followups',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.vipFollowups),
      ),
      GoRoute(
        path: '/opportunities',
        builder: (context, state) =>
            const Scaffold(body: Text('VIP destination')),
      ),
      GoRoute(
        path: '/customers',
        builder: (context, state) =>
            const Scaffold(body: Text('customers destination')),
      ),
      GoRoute(
        path: '/follow-ups',
        builder: (context, state) =>
            const Scaffold(body: Text('follow-ups destination')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (router, container);
}

Future<void> _finishGuide(WidgetTester tester) async {
  for (var page = 0; page < 3; page++) {
    await tester.tap(find.byKey(const Key('feature-guide-next')));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('VIP guide teaches the steps and opens the VIP form entry', (
    tester,
  ) async {
    final (router, container) = await _pumpGuide(tester, '/guide/vip');
    expect(find.text('محدوده و فهرست را انتخاب کنید'), findsOneWidget);
    await tester.tap(find.byKey(const Key('feature-guide-next')));
    await tester.pumpAndSettle();
    expect(find.text('تعداد و تخفیف را ببینید'), findsOneWidget);
    await tester.tap(find.byKey(const Key('feature-guide-next')));
    await tester.pumpAndSettle();
    expect(find.text('نمونه‌کار را بفرستید'), findsOneWidget);
    await tester.tap(find.byKey(const Key('feature-guide-next')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/opportunities');
    expect(container.read(vipSectionOpenProvider), isTrue);
  });

  testWidgets('ordinary guide opens the customer selection entry', (
    tester,
  ) async {
    final (router, container) = await _pumpGuide(tester, '/guide/ordinary');
    expect(find.text('مشتری‌ها را انتخاب کنید'), findsOneWidget);
    await _finishGuide(tester);
    expect(router.routeInformationProvider.value.uri.path, '/customers');
    expect(container.read(vipSectionOpenProvider), isFalse);
  });

  testWidgets('VIP follow-up guide opens the VIP tab directly', (tester) async {
    final (router, container) = await _pumpGuide(
      tester,
      '/guide/vip-followups',
    );
    expect(find.text('مراجعه‌های VIP را باز کنید'), findsOneWidget);
    await _finishGuide(tester);
    expect(
      router.routeInformationProvider.value.uri.toString(),
      '/follow-ups?tab=vip',
    );
    expect(container.read(vipSectionOpenProvider), isFalse);
  });
}
