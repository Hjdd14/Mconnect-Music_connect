import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/components/app_chip.dart';
import 'package:mconnect/core/design/components/app_search_field.dart';
import 'package:mconnect/core/design/components/app_surface.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/theme/app_theme.dart';
import 'package:mconnect/features/album/presentation/pages/album_page.dart';
import 'package:mconnect/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:mconnect/features/search/presentation/screens/search_screen.dart';
import 'package:mconnect/features/toplist/presentation/pages/toplists_page.dart';
import 'package:mconnect/models/album.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/toplist.dart';

import 'support/content_page_fakes.dart';

/// Guards the component-suite migration of the content pages.
///
/// These are the four claims the migration makes that a page's own test cannot
/// see (its tests assert copy and behaviour, not material):
///
/// * a list's first frame is a **skeleton**, never a bare spinner;
/// * the pin card is an [AppSurface] and it **never spends a backdrop**, in
///   either style;
/// * the platform filters are [AppChip], and picking one still switches the
///   search scope;
/// * the search input is the shared [AppSearchField] at its contract height.
void main() {
  // ---- loading: skeleton, not spinner --------------------------------------

  testWidgets('album first frame is the shared skeleton, not a spinner', (
    tester,
  ) async {
    final qq = _PendingAlbumPlatform();
    registerFake(qq);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: const AlbumPage(
            platform: PlatformType.qq,
            albumId: 'a1',
            albumName: '未完成',
          ),
        ),
      ),
    );
    // pump only: the skeleton's Shimmer never settles.
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('async-skeleton-list')), findsOneWidget);
    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: '列表首屏不再出现裸转圈',
    );

    // Release the page's pending future so no timeout Timer survives teardown.
    qq.gate.complete(null);
    await tester.pump();
    await tester.pump();
  });

  // ---- cards: AppSurface, never a backdrop ---------------------------------

  Widget toplistsApp({required DesignStyle style, required PlatformType type}) {
    final tokens = style == DesignStyle.glass
        ? DesignTokens.glass(
            const ColorScheme.light(primary: Color(0xFFE91E63)),
          )
        : DesignTokens.flat(
            const ColorScheme.light(primary: Color(0xFFE91E63)),
          );
    return ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light().copyWith(
          extensions: <ThemeExtension<dynamic>>[tokens],
        ),
        home: const ToplistsPage(),
      ),
    );
  }

  for (final style in DesignStyle.values) {
    testWidgets(
      'the pinned chart card is an AppSurface that never blurs (${style.name})',
      (tester) async {
        final qq = registerFake(
          FakeContentPlatform(
            type: PlatformType.qq,
            toplists: const [Toplist(id: '26', name: '热歌榜', songCount: 300)],
          ),
        );
        await tester.pumpWidget(toplistsApp(style: style, type: qq.type));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final surfaces = find.byType(AppSurface);
        expect(surfaces, findsWidgets);
        // Every card on this page must be the non-blurring form: twenty cards
        // spending two budget slots would render 18 of them in a different
        // material than the first two.
        for (final surface in tester.widgetList<AppSurface>(surfaces)) {
          expect(surface.blur, isFalse);
        }

        // And the card's own subtree contains no BackdropFilter at all.
        final card = surfaces.first;
        expect(
          find.descendant(of: card, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
        if (style == DesignStyle.flat) {
          expect(find.byKey(AppSurface.flatDecorationKey), findsWidgets);
        } else {
          // The glass branch is a GlassSurface, so the flat plate must be absent.
          expect(find.byKey(AppSurface.flatDecorationKey), findsNothing);
        }
        expect(find.text('置顶'), findsOneWidget);
      },
    );
  }

  // ---- chips: AppChip keeps the selection logic ----------------------------

  testWidgets('platform filters are AppChip and still switch the scope', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: Scaffold(body: const SearchScreen())),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SearchScreen)),
    );

    expect(find.byType(AppChip), findsWidgets);
    expect(
      find.byType(ChoiceChip),
      findsNothing,
      reason: '筛选胶囊统一走 AppChip（32 dp 视觉 + 48 dp 命中）',
    );
    expect(find.text('全部平台'), findsOneWidget);

    // Selection logic is untouched: picking 网易云 clears aggregation and sets
    // the platform provider.
    await tester.tap(find.text('网易云音乐'));
    await tester.pump();

    expect(container.read(searchAcrossPlatformsProvider), isFalse);
    expect(container.read(selectedPlatformProvider), PlatformType.netease);
  });

  // ---- shared search field -------------------------------------------------

  testWidgets('the search input is the shared AppSearchField at 48 dp', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: Scaffold(body: const SearchScreen())),
      ),
    );

    expect(find.byType(AppSearchField), findsOneWidget);
    // Still exactly one TextField: the page's tests drive it with enterText.
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppSearchField)).height,
      AppSearchField.height,
    );
  });
}

/// A platform whose album read never answers: the only way to see the first
/// frame, because [FakeContentPlatform] resolves in a microtask.
class _PendingAlbumPlatform extends FakeContentPlatform {
  _PendingAlbumPlatform() : super(type: PlatformType.qq);

  final Completer<Album?> gate = Completer<Album?>();

  @override
  Future<Album?> getAlbumDetail(String albumId) => gate.future;
}
