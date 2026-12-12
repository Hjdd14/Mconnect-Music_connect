import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_command_bar.dart';
import 'package:mconnect/core/desktop/desktop_now_playing_panel.dart';
import 'package:mconnect/core/desktop/desktop_page_surface.dart';
import 'package:mconnect/core/desktop/desktop_sidebar.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
import 'package:mconnect/core/desktop/desktop_theme.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/design/glass_surface.dart' show DefaultShadow;
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'support/content_page_fakes.dart';

/// The desktop shell after the 2026-12 redesign: the same chrome, but every
/// material, radius and state colour comes from [DesignTokens] instead of the
/// pre-redesign literals.
///
/// These tests are deliberately about **wiring** (is the token actually the one
/// on screen?) rather than about pixels — the pixel contract is the six existing
/// desktop test files, which must keep passing untouched.
const _song = Song(
  id: 'tokens-1',
  platform: PlatformType.qq,
  name: '令牌测试曲',
  artists: [Artist(id: 'a1', name: '歌手')],
);

class _Player extends PlayerNotifier {
  _Player({Song? current})
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      ) {
    if (current != null) {
      state = state.copyWith(
        currentSong: current,
        playlist: [current],
        currentIndex: 0,
        duration: const Duration(seconds: 200),
      );
    }
  }
}

ThemeData _theme(DesignStyle style) => withDesignTokens(
  desktopTheme(
    brightness: Brightness.light,
    seedColor: const Color(0xFFE91E63),
  ),
  style,
);

void main() {
  testWidgets('command bar renders in both styles with the token pill', (
    tester,
  ) async {
    for (final style in DesignStyle.values) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _theme(style),
            home: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 46,
                child: DesktopCommandBar(path: '/library'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Everything the bar promised before the restyle is still there.
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.text('音乐库'), findsOneWidget);
      expect(find.text('搜索歌曲、歌手、歌单'), findsOneWidget);
      expect(find.text('Ctrl K'), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);

      // The search affordance is the read-only twin of `AppSearchField`: a
      // token-radius pill, not the old 12 dp box.
      final tokens = DesignTokens.of(
        tester.element(find.byType(DesktopCommandBar)),
      );
      final pill = tester.widget<Material>(
        find
            .ancestor(of: find.text('Ctrl K'), matching: find.byType(Material))
            .first,
      );
      final shape = pill.shape! as RoundedRectangleBorder;
      expect(
        (shape.borderRadius as BorderRadius).topLeft.x,
        tokens.pillRadius,
        reason: 'the pill must take the token radius in $style',
      );
      expect(pill.color, tokens.glass ? tokens.glassTint : tokens.raised);
    }
  });

  testWidgets('the transport bar still exposes every control', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _Player(current: _song)),
        ],
        child: MaterialApp(
          theme: _theme(DesignStyle.glass),
          home: const Scaffold(
            body: SizedBox.shrink(),
            bottomNavigationBar: DesktopPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pump();

    // The nine controls the bar is not allowed to lose.
    for (final icon in const [
      Icons.shuffle,
      Icons.skip_previous,
      Icons.skip_next,
      Icons.repeat,
      Icons.favorite_border,
      Icons.lyrics_outlined,
      Icons.queue_music,
      Icons.album_outlined,
      Icons.more_horiz,
    ]) {
      expect(find.byIcon(icon), findsAtLeastNWidgets(1), reason: '$icon');
    }
    // Icon-only controls keep a tooltip (it is the screen-reader label).
    for (final tooltip in const ['歌词', '播放队列', '更多']) {
      expect(find.byTooltip(tooltip), findsAtLeastNWidgets(1), reason: tooltip);
    }
    // The seek control is still a real `Slider` (AppSlider hosts one).
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Compact shape keeps the same transport + the action cluster.
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _Player(current: _song)),
        ],
        child: MaterialApp(
          theme: _theme(DesignStyle.flat),
          home: const Scaffold(
            body: SizedBox.shrink(),
            bottomNavigationBar: DesktopPlayerBar(compact: true),
          ),
        ),
      ),
    );
    await tester.pump();
    for (final icon in const [
      Icons.skip_previous,
      Icons.skip_next,
      Icons.shuffle,
      Icons.repeat,
      Icons.lyrics_outlined,
      Icons.queue_music,
      Icons.more_horiz,
    ]) {
      expect(
        find.byIcon(icon),
        findsAtLeastNWidgets(1),
        reason: '$icon compact',
      );
    }
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('panel tabs still switch, and keep the segmented token look', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _Player(current: _song)),
          // No network in a widget test; the tab itself is what is under test.
          lyricsProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: _theme(DesignStyle.glass),
          home: const Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: DesktopNowPlayingPanel(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The panel is the shared `panel` surface: translucent in glass, no blur.
    expect(find.text('正在播放'), findsWidgets);

    // The tab rows are the InkWell siblings; the "正在播放" header title is not
    // tappable, so scoping by InkWell keeps the finder unambiguous.
    await tester.tap(find.widgetWithText(InkWell, '歌词'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-lyrics')), findsOneWidget);

    await tester.tap(find.widgetWithText(InkWell, '队列'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-queue')), findsOneWidget);

    await tester.tap(find.widgetWithText(InkWell, '正在播放'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-now-tokens-1')), findsOneWidget);

    // Segmented look = a pill track with a pill thumb, from the token radius.
    final tokens = DesignTokens.of(
      tester.element(find.byType(DesktopNowPlayingPanel)),
    );
    // The track is the ancestor whose fill is the token overlay (the panel
    // itself is the glass tint, the tab cell is the raised thumb).
    final track = tester
        .widgetList<Container>(
          find.ancestor(of: find.text('队列'), matching: find.byType(Container)),
        )
        .firstWhere(
          (box) =>
              box.decoration is BoxDecoration &&
              (box.decoration! as BoxDecoration).color == tokens.overlay,
        );
    expect(
      ((track.decoration! as BoxDecoration).borderRadius! as BorderRadius)
          .topLeft
          .x,
      tokens.pillRadius,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sidebar selected row takes the token fill and radius', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final style in DesignStyle.values) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _theme(style),
            home: Scaffold(
              body: SizedBox(
                width: 1024,
                height: 600,
                child: DesktopSidebar(
                  collapsed: false,
                  currentPath: '/settings',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(DesktopSidebar));
      final tokens = DesignTokens.of(context);
      final scheme = Theme.of(context).colorScheme;
      final row = tester.widget<Container>(
        find
            .ancestor(of: find.text('设置'), matching: find.byType(Container))
            .first,
      );
      final decoration = row.decoration! as BoxDecoration;
      expect(
        decoration.color,
        tokens.glass
            ? scheme.primaryContainer.withValues(alpha: 0.78)
            : scheme.primaryContainer,
        reason: 'the selected fill is the chip treatment, not a 12 % wash',
      );
      expect(
        (decoration.borderRadius! as BorderRadius).topLeft.x,
        tokens.tileRadius,
      );
      expect(
        tester.widget<Text>(find.text('设置')).style?.color,
        scheme.onPrimaryContainer,
        reason: 'the fill and its foreground must stay the M3 pair',
      );
    }
  });

  testWidgets('the page plate takes radius/fill/shadow from the tokens', (
    tester,
  ) async {
    for (final style in DesignStyle.values) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _theme(style),
            home: const Scaffold(
              body: DesktopPageSurface(child: SizedBox.expand()),
            ),
          ),
        ),
      );
      // `pumpAndSettle` is required: `MaterialApp` animates between themes, and
      // `ThemeData.lerp` reports the *old* extension while t < 0.5 — a single
      // pump would assert against the previous style's tokens.
      await tester.pumpAndSettle();

      final tokens = DesignTokens.of(
        tester.element(find.byType(DesktopPageSurface)),
      );
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(DesktopPageSurface),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as BoxDecoration;
      expect(
        (decoration.borderRadius! as BorderRadius).topLeft.x,
        tokens.sheetRadius,
      );
      expect(
        decoration.color,
        tokens.glass ? tokens.glassTint : tokens.surface,
      );
      expect(
        decoration.boxShadow,
        DefaultShadow.forStyle(tokens),
        reason: 'the plate shadow is the style preset, not a desktop literal',
      );
      // Content layer: translucent is allowed in glass, blur is not.
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: 'the content plate must never spend a backdrop',
      );
    }
  });
}
