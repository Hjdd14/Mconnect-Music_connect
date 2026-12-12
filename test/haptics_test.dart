import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/platform/haptics.dart';

/// R5: the haptic vocabulary.
///
/// Two things are being pinned here, and they are different failure modes:
///
/// 1. **The wiring** — that [AppHaptics.tap] actually emits
///    `HapticFeedbackType.lightImpact` over the platform channel (a refactor that
///    quietly swapped light for heavy, or one that only calls `SystemSound`,
///    would otherwise pass every widget test in the app).
/// 2. **The guards** — a user with `MediaQuery.disableAnimations` gets no buzz,
///    and a platform that rejects the channel call never breaks the gesture that
///    fired it.
void main() {
  final calls = <MethodCall>[];
  late TestDefaultBinaryMessenger messenger;

  List<Object?> hapticArgs() => calls
      .where((call) => call.method == 'HapticFeedback.vibrate')
      .map((call) => call.arguments)
      .toList();

  setUp(() {
    calls.clear();
    AppHaptics.resetForTest();
    messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    AppHaptics.resetForTest();
  });

  Widget host({
    required bool disableAnimations,
    required void Function(BuildContext context) fire,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => fire(context),
                child: const Text('fire'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('tap / select / warning map onto the platform haptic types', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        disableAnimations: false,
        fire: (context) {
          AppHaptics.tap(context);
          AppHaptics.select(context);
          AppHaptics.warning(context);
        },
      ),
    );
    await tester.tap(find.text('fire'));
    await tester.pump();

    expect(hapticArgs(), [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  testWidgets('reduce-motion (disableAnimations) suppresses every haptic', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        disableAnimations: true,
        fire: (context) {
          AppHaptics.tap(context);
          AppHaptics.select(context);
          AppHaptics.warning(context);
        },
      ),
    );
    await tester.tap(find.text('fire'));
    await tester.pump();

    expect(hapticArgs(), isEmpty);
  });

  testWidgets('a rejected platform call is silent (no exception, action runs)', (
    tester,
  ) async {
    // A device without a vibrator rejects the channel call; the button must
    // still complete and nothing may surface as a Flutter error.
    var actionRan = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  AppHaptics.tap(context);
                  actionRan = true;
                },
                child: const Text('fire'),
              ),
            ),
          ),
        ),
      ),
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      // Only the haptic call rejects. Throwing for *every* platform call would
      // also break Material's own tap feedback (`Feedback.forTap` plays a system
      // click sound on the same channel and does not guard it), which would make
      // this test measure the framework instead of `AppHaptics`.
      if (call.method == 'HapticFeedback.vibrate') {
        throw PlatformException(code: 'no-vibrator');
      }
      return null;
    });

    await tester.tap(find.text('fire'));
    await tester.pump();

    expect(actionRan, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a synchronously throwing effect is swallowed too', (
    tester,
  ) async {
    AppHaptics.tapEffect = () => throw StateError('sync channel failure');
    await tester.pumpWidget(
      host(disableAnimations: false, fire: AppHaptics.tap),
    );

    await tester.tap(find.text('fire'));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
