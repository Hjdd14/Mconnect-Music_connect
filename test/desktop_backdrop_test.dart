import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_ambient_background.dart';
import 'package:mconnect/core/desktop/desktop_backdrop.dart';
import 'package:mconnect/core/desktop/desktop_integration_service.dart';
import 'package:mconnect/core/platform/platform_utils.dart';

/// Windows 11 system backdrop (`setBackdrop`).
///
/// The three contracts this file pins are the ones that decide whether a
/// decoration can break the app:
///
/// 1. the arguments the runner reads are exactly `{mode, dark}`;
/// 2. a DWM refusal (Windows 10 answers `E_INVALIDARG`) is a `false`, never an
///    exception;
/// 3. a missing native handler (an older runner binary, a unit-test host) is a
///    silent no-op;
///
/// plus the caching rule the `build` call site depends on: one channel call per
/// real brightness change, no matter how many frames are built.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DesktopIntegrationService.channelName);
  final calls = <MethodCall>[];
  late DesktopIntegrationService service;

  void respondWith(Future<Object?> Function(MethodCall call)? handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  setUp(() {
    calls.clear();
    resetDesktopBackdropForTest();
    // Test seam: the code under test only asks "is this Windows?" through the
    // function pointer, so a Linux CI host can still exercise the success path.
    desktopBackdropPlatformCheck = () => true;
    respondWith((call) async {
      calls.add(call);
      return true;
    });
    service = DesktopIntegrationService();
  });

  tearDown(() {
    service.dispose();
    respondWith(null);
    desktopBackdropPlatformCheck = () => PlatformUtils.isWindows;
    resetDesktopBackdropForTest();
  });

  group('setBackdrop', () {
    test('sends mode and dark, and reports the runner answer', () async {
      final applied = await applyDesktopBackdrop(
        null,
        dark: true,
        service: service,
      );

      expect(applied, isTrue);
      expect(calls.single.method, 'setBackdrop');
      expect(calls.single.arguments, {'mode': 'mica', 'dark': true});
      // A bare bool says nothing about whether the material is visible behind
      // the client area, so the shell must not lower its own opacity.
      expect(desktopBackdropActive.value, isFalse);
    });

    test('passes the alternate modes through unchanged', () async {
      resetDesktopBackdropForTest();
      await applyDesktopBackdrop(
        null,
        dark: false,
        mode: DesktopBackdropMode.acrylic,
        service: service,
      );

      expect(calls.single.arguments, {'mode': 'acrylic', 'dark': false});
    });

    // The only path that may make the shell translucent. The runner stopped
    // reporting `extended: true` on 2026-12-11 (frame extension caused stale
    // frames), but the contract stays so a future, verified implementation
    // does not need a second round of plumbing.
    test(
      'accepted material + visible material turns the shell translucent',
      () async {
        respondWith((call) async {
          calls.add(call);
          return <String, Object?>{'applied': true, 'extended': true};
        });

        final applied = await applyDesktopBackdrop(
          null,
          dark: true,
          service: service,
        );

        expect(applied, isTrue);
        expect(service.lastBackdropExtended, isTrue);
        expect(desktopBackdropActive.value, isTrue);
      },
    );

    test('accepted material without a frame extension keeps the shell opaque', () async {
      // The attribute alone only recolours the frame; a translucent shell over
      // an opaque client area would just look washed out.
      respondWith((call) async {
        calls.add(call);
        return <String, Object?>{'applied': true, 'extended': false};
      });

      final applied = await applyDesktopBackdrop(
        null,
        dark: true,
        service: service,
      );

      expect(applied, isTrue);
      expect(service.lastBackdropExtended, isFalse);
      expect(desktopBackdropActive.value, isFalse);
    });

    test('a bare bool answer cannot claim a visible material', () async {
      // setUp already answers `true` with no map: `extended` is unknown. Since
      // 2026-12-11 the runner no longer extends the DWM frame, so unknown is
      // treated as "not visible" and the shell stays opaque.
      final applied = await applyDesktopBackdrop(
        null,
        dark: false,
        service: service,
      );

      expect(applied, isTrue);
      expect(service.lastBackdropExtended, isNull);
      expect(desktopBackdropActive.value, isFalse);
    });

    test(
      'a DWM refusal (PlatformException) answers false and never throws',
      () async {
        respondWith((call) async {
          calls.add(call);
          throw PlatformException(
            code: 'E_INVALIDARG',
            message: 'Windows 10 has no DWMWA_SYSTEMBACKDROP_TYPE',
          );
        });

        final applied = await applyDesktopBackdrop(
          null,
          dark: true,
          service: service,
        );

        expect(applied, isFalse);
        expect(desktopBackdropActive.value, isFalse);
      },
    );

    test('a missing native handler is a no-op', () async {
      respondWith(null);

      final applied = await applyDesktopBackdrop(
        null,
        dark: false,
        service: service,
      );

      expect(applied, isFalse);
      expect(desktopBackdropActive.value, isFalse);
      expect(calls, isEmpty);
    });

    test('non-Windows hosts do not touch the channel at all', () async {
      desktopBackdropPlatformCheck = () => false;

      final applied = await applyDesktopBackdrop(
        null,
        dark: true,
        service: service,
      );

      expect(applied, isFalse);
      expect(calls, isEmpty);
    });
  });

  group('caching', () {
    test('one channel call per effective brightness', () async {
      await applyDesktopBackdrop(null, dark: true, service: service);
      await applyDesktopBackdrop(null, dark: true, service: service);
      await applyDesktopBackdrop(null, dark: true, service: service);

      expect(calls, hasLength(1));

      await applyDesktopBackdrop(null, dark: false, service: service);

      expect(calls, hasLength(2));
      expect(calls.last.arguments, {'mode': 'mica', 'dark': false});
    });

    test('concurrent frames share one in-flight request', () async {
      final results = await Future.wait([
        applyDesktopBackdrop(null, dark: true, service: service),
        applyDesktopBackdrop(null, dark: true, service: service),
      ]);

      expect(results, [true, true]);
      expect(calls, hasLength(1));
    });
  });

  group('DesktopBackdropMode wire words', () {
    test('match the values the runner maps onto DWMSBT_*', () {
      expect(DesktopBackdropMode.values.map((mode) => mode.wireName).toList(), [
        'mica',
        'acrylic',
        'micaAlt',
        'none',
      ]);
    });
  });

  group('ambient background', () {
    test('without a backdrop every value stays the pre-Mica constant', () {
      expect(desktopAmbientSurfaceAlpha(backdropActive: false), 1.0);
      expect(desktopAmbientCoverOpacity(backdropActive: false), 1.0);
      expect(desktopAmbientScrimAlphas(backdropActive: false), [
        0.62,
        0.86,
        1.0,
      ]);
      expect(desktopAmbientBrandAlpha(0.14, backdropActive: false), 0.14);
    });

    test('with a backdrop the shell lets the window material through', () {
      expect(desktopAmbientSurfaceAlpha(backdropActive: true), lessThan(1.0));
      expect(desktopAmbientCoverOpacity(backdropActive: true), lessThan(1.0));
      expect(
        desktopAmbientScrimAlphas(backdropActive: true)
            .every((alpha) => alpha < 1.0),
        isTrue,
      );
      expect(
        desktopAmbientBrandAlpha(0.14, backdropActive: true),
        lessThan(0.14),
      );
    });
  });
}
