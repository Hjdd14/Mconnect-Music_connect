import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../search/presentation/screens/search_screen.dart';
import '../../../library/presentation/screens/library_screen.dart';
import '../../../discovery/presentation/screens/discovery_screen.dart';
import '../../../download/presentation/screens/download_page.dart';
import '../../../player/presentation/widgets/mini_player_bar.dart';
import '../../../../core/platform/haptics.dart';
import '../../../../core/router/app_router.dart' show TabHostScope;
import '../../../../core/widgets/tab_scroll_to_top.dart';
import '../../../../core/design/animation_preference.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/design/motion_scheme.dart';
import '../../../../core/theme/ui_style_provider.dart';
import '../../../../core/widgets/app_bottom_nav_bar.dart';
import '../../../../core/widgets/miuix_bottom_stack.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final Widget? child;
  final Map<int, Widget Function()>? screenFactories;

  const HomeScreen({super.key, this.child, this.screenFactories});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final PageController _pageController;
  int _currentIndex = 0;
  Timer? _tabDebounce;

  static const _screenFactories = <int, Widget Function()>{
    0: SearchScreen.new,
    1: DiscoveryScreen.new,
    2: LibraryScreen.new,
    3: DownloadPage.new,
  };
  late final Map<int, Widget Function()> _activeScreenFactories;
  final Map<int, Widget> _screenCache = {};

  int get _tabCount => _activeScreenFactories.length;

  /// Tabs whose page takes part in "tap the current tab again to go back to the
  /// top" (R5).
  ///
  /// Search and 发现 are wired in this batch: both are long, vertical lists where
  /// the gesture saves a real amount of dragging. 资料库 and 下载 are **not**
  /// wired: 资料库 is a short fixed menu (its list fits one screen), and 下载's
  /// list is owned by an [AppScrollbar] inside a page that also has no
  /// page-level scroll position worth restoring — a tick there would be a no-op
  /// pretending to be a feature. Adding either later is one entry here plus the
  /// mixin on the page.
  static const Set<int> tabsWithScrollToTop = {0, 1};

  /// Bumped on every re-tap; pages listen through [TabScrollToTopScope].
  final ValueNotifier<int> _scrollToTopTick = ValueNotifier<int>(0);

  /// One controller per scroll-to-top tab, so two tabs can never fight over a
  /// single [PrimaryScrollController] (that would attach one controller to two
  /// scroll views and assert).
  final Map<int, ScrollController> _tabScrollControllers = {};

  ScrollController _scrollControllerFor(int i) =>
      _tabScrollControllers.putIfAbsent(i, ScrollController.new);

  @override
  void initState() {
    super.initState();
    _activeScreenFactories = widget.screenFactories ?? _screenFactories;
    _pageController = PageController();
  }

  @override
  void dispose() {
    _tabDebounce?.cancel();
    _pageController.dispose();
    for (final controller in _tabScrollControllers.values) {
      controller.dispose();
    }
    _scrollToTopTick.dispose();
    super.dispose();
  }

  /// Whether the first location sync has happened.
  ///
  /// The first sync is a jump (a deep link or a cold start must not animate from
  /// tab 0). Every later sync animates: `_setTab` changes the location *before*
  /// it animates, and when that rebuild replaces this State the incoming one
  /// used to `jumpToPage` and swallow the whole tab animation — the page simply
  /// appeared. With a flag per state, a replaced state still animates because
  /// nothing has been synced yet in its lifetime.
  bool _didSyncLocation = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabParam = GoRouterState.of(context).uri.queryParameters['tab'];
    final tab = int.tryParse(tabParam ?? '') ?? 0;
    if (tab < 0 || tab >= _tabCount) return;
    if (!_didSyncLocation) {
      _didSyncLocation = true;
      if (tab != _currentIndex) {
        _currentIndex = tab;
        if (_pageController.hasClients) _pageController.jumpToPage(tab);
      }
      return;
    }
    if (tab == _currentIndex) return;
    _currentIndex = tab;
    if (!_pageController.hasClients) return;
    if (prefersReducedMotion(context)) {
      _pageController.jumpToPage(tab);
      return;
    }
    final motion = MotionScheme.of(context);
    _pageController.animateToPage(
      tab,
      duration: motion.tabSwitch,
      curve: motion.curve,
    );
  }

  void _setTab(int i, {bool animate = true}) {
    if (i == _currentIndex || i < 0 || i >= _tabCount) return;
    setState(() => _currentIndex = i);
    final location = i == 0 ? '/' : '/?tab=$i';
    context.go(location);
    if (!_pageController.hasClients) return;
    if (animate && !prefersReducedMotion(context)) {
      // Style-driven: glass takes slightly longer and uses the emphasized
      // curve, flat is shorter. The page change itself is unchanged.
      final motion = MotionScheme.of(context);
      _pageController.animateToPage(
        i,
        duration: motion.tabSwitch,
        curve: motion.curve,
      );
    } else {
      _pageController.jumpToPage(i);
    }
  }

  void _onTabSelected(int i) {
    _tabDebounce?.cancel();
    _tabDebounce = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      // Selection feedback for both branches: switching tabs and re-tapping the
      // current one are both "a choice was made".
      AppHaptics.select(context);
      if (i == _currentIndex) {
        // A second tap on the tab you are already on means "take me back to the
        // top". No navigation happens: this is an event, not a route change.
        _scrollToTopTick.value += 1;
        return;
      }
      _setTab(i);
    });
  }

  void _onPageChanged(int i) {
    if (i == _currentIndex) return;
    setState(() => _currentIndex = i);
    // Inside the shell the bottom capsule is drawn by AppRouteShell from its
    // own index; a swipe must push the new tab there or the pill stays on the
    // tab we came from. Standalone (tests / no shell) keeps the local nav bar
    // and just updates the location.
    final host = TabHostScope.maybeOf(context);
    final onTabChanged = host?.onTabChanged;
    if (onTabChanged != null) {
      onTabChanged(i);
    } else {
      context.go(i == 0 ? '/' : '/?tab=$i');
    }
  }

  Widget _screenFor(int i) {
    return _screenCache.putIfAbsent(i, () {
      final page = KeyedSubtree(
        key: PageStorageKey('tab_$i'),
        child: _activeScreenFactories[i]!(),
      );
      // The scope is above every tab so a future page can opt in without
      // touching this file; only the listed tabs get the primary controller.
      final scoped = TabScrollToTopScope(tick: _scrollToTopTick, child: page);
      if (!tabsWithScrollToTop.contains(i)) return scoped;
      return PrimaryScrollController(
        controller: _scrollControllerFor(i),
        child: scoped,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final uiStyle = ref.watch(uiStyleProvider).style;

    // When a `ShellRoute` is above us it owns the whole bottom layer: it paints the
    // mini player once at the navigator level (so a push cannot stack two capsules)
    // *and* the nav capsule. Several routers mount this screen directly with no
    // shell at all, so it must also be able to stand alone.
    //
    // In both shapes exactly ONE nav bar and ONE player exist. Rendering the nav bar
    // unconditionally here was the mistake that doubled it (caught by a widget-tree
    // probe), because the shell was already supplying one.
    final host = TabHostScope.maybeOf(context);
    final ownsBottomLayer = host == null;

    final pageView = _buildPageView();

    if (!ownsBottomLayer) {
      // The shell draws everything below us.
      return Scaffold(extendBody: true, body: pageView);
    }

    final navBar = AppBottomNavBar(
      selectedIndex: _currentIndex,
      onDestinationSelected: _onTabSelected,
    );

    if (uiStyle == UiStyle.material) {
      return Scaffold(
        body: Column(
          children: [
            Expanded(child: pageView),
            const MiniPlayerBar(floating: true),
          ],
        ),
        bottomNavigationBar: navBar,
      );
    }

    return Scaffold(
      extendBody: true,
      body: MiuixBottomStack(
        style: UiStyle.miuix,
        navBar: navBar,
        // Nobody else is painting a player, so this stack must.
        showPlayer: true,
        child: pageView,
      ),
    );
  }

  Widget _buildPageView() {
    return PageView.builder(
      controller: _pageController,
      itemCount: _tabCount,
      onPageChanged: _onPageChanged,
      itemBuilder: (context, i) {
        return AnimatedBuilder(
          animation: _pageController,
          builder: (context, child) {
            var page = _currentIndex.toDouble();
            if (_pageController.hasClients &&
                _pageController.position.haveDimensions) {
              page = _pageController.page ?? page;
            }
            final delta = (page - i).abs().clamp(0.0, 1.0);
            // Glass settles a little deeper so the page reads as a sheet of
            // material; flat keeps the original 3.5 % depth.
            final depth =
                Theme.of(context).extension<DesignTokens>()?.glass == true
                ? 0.06
                : 0.035;
            final scale = 1.0 - (delta * depth);
            final translate = 18.0 * delta;
            return Transform.translate(
              offset: Offset(0, translate),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.center,
                child: child,
              ),
            );
          },
          child: TickerMode(
            enabled: i == _currentIndex,
            child: RepaintBoundary(child: _screenFor(i)),
          ),
        );
      },
    );
  }
}
