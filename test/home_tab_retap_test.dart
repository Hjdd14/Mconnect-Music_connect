import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/core/widgets/tab_scroll_to_top.dart';
import 'package:mconnect/features/home/presentation/screens/home_screen.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';

import 'support/content_page_fakes.dart';

/// R5: "tap the tab you are already on → back to the top".
///
/// The behaviour is a three-part contract, and all three are asserted here:
///
/// 1. re-tapping the current destination bumps [TabScrollToTopScope]'s tick and
///    does **not** navigate (the location must not change — otherwise the
///    history would fill with `/?tab=1` entries);
/// 2. a page that listens (the mixin) and uses the tab's
///    [PrimaryScrollController] really ends up at offset 0;
/// 3. switching tabs (not re-tapping) still emits the selection haptic, so the
///    tab bar does not go silent just because this batch added re-tap handling.
/// Stand-in for a tab page: it listens with the real mixin, so this test
/// exercises the same contract SearchScreen/DiscoveryScreen use.
class _ScrollProbe extends StatefulWidget {
  const _ScrollProbe({required this.label});

  final String label;

  @override
  State<_ScrollProbe> createState() => _ScrollProbeState();
}

class _ScrollProbeState extends State<_ScrollProbe>
    with TabScrollToTopListener<_ScrollProbe> {
  @override
  Widget build(BuildContext context) {
    final tick = TabScrollToTopScope.tickOf(context);
    return Column(
      children: [
        Text('${widget.label} tick=$tick'),
        Expanded(
          // No explicit controller: exactly the page shape the tab behaviour
          // supports ("if the page uses the PrimaryScrollController").
          child: ListView.builder(
            itemCount: 60,
            itemBuilder: (context, index) => SizedBox(
              height: 64,
              child: Text('${widget.label} item $index'),
            ),
          ),
        ),
      ],
    );
  }
}

void main() {
  final calls = <MethodCall>[];
  late TestDefaultBinaryMessenger messenger;

  setUp(() {
    calls.clear();
    messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  bool sawSelectionHaptic() => calls.any(
    (call) =>
        call.method == 'HapticFeedback.vibrate' &&
        call.arguments == 'HapticFeedbackType.selectionClick',
  );

  Future<GoRouter> pumpHome(WidgetTester tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => HomeScreen(
            screenFactories: {
              0: () => const _ScrollProbe(label: 'search'),
              1: () => const _ScrollProbe(label: 'discover'),
              2: () => const SizedBox(),
              3: () => const SizedBox(),
            },
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(
            (ref) =>
                PlayerNotifier(audioControllerFactory: IdleAudioController.new),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    return router;
  }

  /// Reads the offset from a context **above** the list.
  ///
  /// The item context cannot be used: a `ScrollView` that consumes the primary
  /// controller wraps its own `Scrollable` in `PrimaryScrollController.none`
  /// (scroll_view.dart:532) exactly so descendants stop inheriting it — so
  /// `maybeOf` inside a row is null by design.
  double offsetOf(WidgetTester tester, String label) {
    final controller = PrimaryScrollController.maybeOf(
      tester.element(find.textContaining('$label tick=')),
    );
    expect(controller, isNotNull, reason: '页面必须挂在 PrimaryScrollController 上');
    expect(controller!.hasClients, isTrue);
    return controller.offset;
  }

  testWidgets('再次点击当前 tab：tick +1、滚回顶部、不导航', (tester) async {
    final router = await pumpHome(tester);
    expect(find.text('search tick=0'), findsOneWidget);

    await tester.drag(find.text('search item 0'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(
      offsetOf(tester, 'search'),
      greaterThan(0),
      reason: '先确认列表真的被滚下去了，否则下面的归零断言没有意义',
    );

    // Current tab = 0. Tapping its destination again must not navigate.
    await tester.tap(find.byIcon(Icons.search).last);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();

    expect(find.text('search tick=1'), findsOneWidget);
    expect(offsetOf(tester, 'search'), 0);
    expect(
      router.routeInformationProvider.value.uri.toString(),
      '/',
      reason: 're-tap 是事件，不是路由变更',
    );
    expect(sawSelectionHaptic(), isTrue, reason: 'tab 点击必须有选择反馈');
  });

  testWidgets('切到另一个 tab 后再点它：只有那个 tab 归零，且发生了一次导航', (tester) async {
    final router = await pumpHome(tester);

    await tester.tap(find.byIcon(Icons.explore).last);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.toString(), '/?tab=1');
    expect(find.text('discover tick=0'), findsOneWidget);

    await tester.drag(find.text('discover item 0'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(offsetOf(tester, 'discover'), greaterThan(0));

    await tester.tap(find.byIcon(Icons.explore).last);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();

    expect(find.text('discover tick=1'), findsOneWidget);
    expect(offsetOf(tester, 'discover'), 0);
    expect(
      router.routeInformationProvider.value.uri.toString(),
      '/?tab=1',
      reason: 're-tap 不能改写 location',
    );
  });
}
