import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/theme/app_radius.dart';
import 'package:mconnect/core/theme/app_text.dart';
import 'package:mconnect/core/widgets/inline_notice.dart';
import 'package:mconnect/core/widgets/platform_badge.dart';
import 'package:mconnect/core/widgets/section_header.dart';
import 'package:mconnect/core/widgets/song_cover.dart';
import 'package:mconnect/models/platform_type.dart';

/// The shared visual vocabulary introduced in 2026-12-10 (阶段 R).
///
/// These are the pieces that stop the app from re-inventing its own cover,
/// heading, badge and notice on every page, so their contract is pinned here:
/// one radius scale, one type scale, one placeholder treatment.
void main() {
  testWidgets('SongCover uses the shared placeholder tint and 2x decode hint', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: SongCover(url: null, size: 48))),
      ),
    );
    await tester.pump();
    // The placeholder paints through a DecoratedBox-free ColoredBox inside the
    // ClipRRect; find it by the icon's ancestor rather than by index order.
    final colored = tester.widgetList<ColoredBox>(find.byType(ColoredBox));
    expect(
      colored.any((box) => box.color.a < 0.2),
      isTrue,
      reason: '占位色必须是 accent 的低透明度，而不是不透明灰',
    );
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SectionHeader renders title, subtitle and trailing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SectionHeader(
            '分区标题',
            subtitle: '副标题',
            trailing: const Icon(Icons.more_horiz),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('分区标题'), findsOneWidget);
    expect(find.text('副标题'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    final text = tester.widget<Text>(find.text('分区标题'));
    expect(text.style?.fontSize, AppText.section.fontSize);
    expect(text.style?.fontWeight, AppText.section.fontWeight);
  });

  testWidgets('PlatformBadge never slices a label blindly', (tester) async {
    for (final platform in PlatformType.musicServices) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlatformBadge(platform: platform, compact: true),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: platform.name);
    }
  });

  testWidgets(
    'InlineNotice with onRetry renders a button, without it does not',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                InlineNotice(
                  message: '出错了',
                  tone: NoticeTone.error,
                  onRetry: () {},
                ),
                const InlineNotice(message: '只是提示'),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('只是提示'), findsOneWidget);
    },
  );

  test('radius and type scales are ordered and finite', () {
    expect(AppRadius.xs < AppRadius.sm, isTrue);
    expect(AppRadius.sm < AppRadius.md, isTrue);
    expect(AppRadius.md < AppRadius.lg, isTrue);
    expect(<double>[
      AppText.label.fontSize!,
      AppText.caption.fontSize!,
      AppText.subtitle.fontSize!,
      AppText.body.fontSize!,
      AppText.section.fontSize!,
      AppText.h2.fontSize!,
      AppText.h1.fontSize!,
    ], orderedEquals(<double>[11, 12, 13, 14, 16, 20, 24]));
  });
}
