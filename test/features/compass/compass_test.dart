import 'dart:async';
import 'dart:math' as math;

import 'package:bar_app/app.dart';
import 'package:bar_app/app_dependencies.dart';
import 'package:bar_app/core/utils/geo.dart';
import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/bars/presentation/bars_controller.dart';
import 'package:bar_app/features/compass/compass_math.dart';
import 'package:bar_app/features/compass/compass_service.dart';
import 'package:bar_app/features/compass/presentation/bar_compass_view.dart';
import 'package:bar_app/features/compass/presentation/compass_dial_painter.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class _TestTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeBarSource implements BarDataSource {
  _FakeBarSource(this.bars);

  final List<Bar> bars;
  int calls = 0;

  @override
  String get name => 'Fake';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async {
    calls++;
    return bars;
  }
}

class _StreamLocationService implements LocationService {
  _StreamLocationService(this.initialResult, this._positions);

  final LocationResult initialResult;
  final StreamController<LatLng> _positions;

  @override
  Future<LocationResult> currentPosition() async => initialResult;

  @override
  Stream<LatLng> positionStream() => _positions.stream;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _StreamCompassService implements CompassService {
  _StreamCompassService(this._headings);

  final StreamController<double?> _headings;
  int listenCount = 0;
  int cancelCount = 0;

  @override
  Stream<double?> headingStream() {
    late StreamController<double?> proxy;
    StreamSubscription<double?>? sub;
    proxy = StreamController<double?>(
      onListen: () {
        listenCount++;
        sub = _headings.stream.listen(
          proxy.add,
          onError: proxy.addError,
          onDone: proxy.close,
        );
      },
      onCancel: () async {
        cancelCount++;
        await sub?.cancel();
      },
    );
    return proxy.stream;
  }
}

CompassDialPainter _dialPainter(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byKey(BarCompassView.dialPaintKey),
  );
  return paint.painter! as CompassDialPainter;
}

void main() {
  group('geo & compass math', () {
    test('bearingDegrees computes cardinal bearings accurately', () {
      const origin = LatLng(48.8566, 2.3522);
      expect(
        bearingDegrees(origin, const LatLng(48.8666, 2.3522)),
        closeTo(0, 0.5),
      );
      expect(
        bearingDegrees(origin, const LatLng(48.8566, 2.3722)),
        closeTo(90, 0.5),
      );
      expect(
        bearingDegrees(origin, const LatLng(48.8466, 2.3522)),
        closeTo(180, 0.5),
      );
      expect(
        bearingDegrees(origin, const LatLng(48.8566, 2.3322)),
        closeTo(270, 0.5),
      );
      expect(bearingDegrees(origin, origin), 0);
    });

    test('shortestAngleDeltaDegrees wraps cleanly across 0/360 boundary', () {
      expect(shortestAngleDeltaDegrees(350, 10), closeTo(20, 1e-6));
      expect(shortestAngleDeltaDegrees(10, 350), closeTo(-20, 1e-6));
      expect(shortestAngleDeltaDegrees(90, 90), 0);
      expect(shortestAngleDeltaDegrees(0, 180), 180);
    });

    test('isWithinCompassArrival triggers strictly under 10 meters', () {
      expect(isWithinCompassArrival(0), isTrue);
      expect(isWithinCompassArrival(9.9), isTrue);
      expect(isWithinCompassArrival(10.0), isFalse);
      expect(isWithinCompassArrival(25.0), isFalse);
    });

    test(
      'compassAgitationStage and intensity step up every 10 m from 50 m down to < 10 m',
      () {
        expect(compassMaxAgitationStage, 5);

        // Beyond 50 m (and invalid distances): calm.
        for (final d in [150.0, 50.1, double.infinity, double.nan]) {
          expect(compassAgitationStage(d), 0, reason: 'distance $d');
          expect(compassAgitationIntensity(d), 0.0, reason: 'distance $d');
        }

        // Stage 1: ]40 m, 50 m]
        for (final d in [50.0, 45.0, 40.1]) {
          expect(compassAgitationStage(d), 1, reason: 'distance $d');
          expect(compassAgitationIntensity(d), closeTo(0.2, 1e-9));
        }

        // Stage 2: ]30 m, 40 m]
        for (final d in [40.0, 35.0, 30.1]) {
          expect(compassAgitationStage(d), 2, reason: 'distance $d');
          expect(compassAgitationIntensity(d), closeTo(0.4, 1e-9));
        }

        // Stage 3: ]20 m, 30 m]
        for (final d in [30.0, 25.0, 20.1]) {
          expect(compassAgitationStage(d), 3, reason: 'distance $d');
          expect(compassAgitationIntensity(d), closeTo(0.6, 1e-9));
        }

        // Stage 4: [10 m, 20 m]
        for (final d in [20.0, 15.0, 10.0]) {
          expect(compassAgitationStage(d), 4, reason: 'distance $d');
          expect(compassAgitationIntensity(d), closeTo(0.8, 1e-9));
        }

        // Stage 5: < 10 m (full frenzy).
        for (final d in [9.9, 5.0, 0.0]) {
          expect(compassAgitationStage(d), 5, reason: 'distance $d');
          expect(compassAgitationIntensity(d), closeTo(1.0, 1e-9));
        }
      },
    );

    test(
      'progressive approach wobble, jitter and pulse scale per 10 m step and loop seamlessly',
      () {
        // Calm beyond 50 m: exact base bearing, zero jitter, zero pulse.
        expect(
          compassNeedleAngleRadians(
            baseAngleRadians: 1.23,
            cycleProgress: 0.37,
            distanceMeters: 60.0,
          ),
          1.23,
        );
        expect(compassJitterOffset(0.37, 0.0), Offset.zero);
        expect(compassAgitationPulse(0.37, 0), 0.0);

        final maxWobbles = <double>[];
        final maxJitters = <double>[];
        for (var stage = 1; stage <= 4; stage++) {
          final intensity = stage / compassMaxAgitationStage;

          // Seamless 0.0 -> 1.0 periodic boundary.
          expect(
            (approachNeedleWobbleRadians(1.0, intensity) -
                    approachNeedleWobbleRadians(0.0, intensity))
                .abs(),
            lessThan(1e-6),
          );
          expect(
            (compassJitterOffset(1.0, intensity) -
                    compassJitterOffset(0.0, intensity))
                .distance,
            lessThan(1e-6),
          );
          expect(
            (compassAgitationPulse(1.0, stage) -
                    compassAgitationPulse(0.0, stage))
                .abs(),
            lessThan(1e-6),
          );

          var peakWobble = 0.0;
          var peakJitter = 0.0;
          for (var i = 0; i < 240; i++) {
            final c = i / 240;
            peakWobble = math.max(
              peakWobble,
              approachNeedleWobbleRadians(c, intensity).abs(),
            );
            peakJitter = math.max(
              peakJitter,
              compassJitterOffset(c, intensity).distance,
            );
          }
          maxWobbles.add(peakWobble);
          maxJitters.add(peakJitter);
        }

        // Strictly increasing amplitude across stages 1 -> 2 -> 3 -> 4.
        for (var i = 1; i < maxWobbles.length; i++) {
          expect(maxWobbles[i], greaterThan(maxWobbles[i - 1]));
          expect(maxJitters[i], greaterThan(maxJitters[i - 1]));
        }

        // Stage 1 (50 m) is gentle, stage 4 (20 m) is strong yet keeps general heading.
        expect(maxWobbles.first, greaterThan(0.05));
        expect(maxWobbles.first, lessThan(0.18));
        expect(maxWobbles.last, greaterThan(0.5));
        expect(maxWobbles.last, lessThan(math.pi / 2));

        // Under 10 m matches full Sea of Thieves frenzy functions identically.
        expect(
          compassNeedleAngleRadians(
            baseAngleRadians: 1.23,
            cycleProgress: 0.42,
            distanceMeters: 5.0,
          ),
          agitatedNeedleAngleRadians(0.42),
        );
        expect(compassJitterOffset(0.42, 1.0), agitatedJitterOffset(0.42));
        expect(compassAgitationPulse(0.42, 5), agitatedPulse(0.42));
      },
    );

    test('formatCompassDistance shows exact meters under 100 m', () {
      expect(formatCompassDistance(0.4), '< 1 m');
      expect(formatCompassDistance(7.2), '7 m');
      expect(formatCompassDistance(42.6), '43 m');
      expect(formatCompassDistance(240), '240 m');
      expect(formatCompassDistance(1350), '1,4 km');
    });

    test('cardinal and relative direction labels describe bearings in French', () {
      expect(cardinalDirectionLabel(0), 'Nord');
      expect(cardinalDirectionLabel(45), 'Nord-Est');
      expect(cardinalDirectionLabel(90), 'Est');
      expect(cardinalDirectionLabel(270), 'Ouest');

      expect(relativeDirectionHint(5), 'Tout droit');
      expect(relativeDirectionHint(350), 'Tout droit');
      expect(relativeDirectionHint(40), 'Légèrement à droite');
      expect(relativeDirectionHint(90), 'À droite');
      expect(relativeDirectionHint(270), 'À gauche');
      expect(relativeDirectionHint(180), 'Derrière vous');
    });

    test('Sea of Thieves agitation loops seamlessly and oscillates wildly', () {
      // Seamless boundary between cycle end (1.0) and cycle start (0.0).
      final startAngle = agitatedNeedleAngleRadians(0.0);
      final endAngle = agitatedNeedleAngleRadians(1.0);
      final angleModDiff = ((endAngle - startAngle) % (2 * math.pi)).abs();
      expect(
        math.min(angleModDiff, (2 * math.pi - angleModDiff).abs()),
        lessThan(1e-6),
      );
      expect(
        (agitatedJitterOffset(1.0) - agitatedJitterOffset(0.0)).distance,
        lessThan(1e-6),
      );
      expect(
        (agitatedPulse(1.0) - agitatedPulse(0.0)).abs(),
        lessThan(1e-6),
      );

      // Verify erratic back-and-forth reversals (both positive & negative steps).
      var positiveSteps = 0;
      var negativeSteps = 0;
      var prev = agitatedNeedleAngleRadians(0.0);
      for (var i = 1; i <= 120; i++) {
        final next = agitatedNeedleAngleRadians(i / 120);
        if (next > prev) {
          positiveSteps++;
        } else if (next < prev) {
          negativeSteps++;
        }
        prev = next;
      }
      expect(positiveSteps, greaterThan(20));
      expect(negativeSteps, greaterThan(20));
    });
  });

  group('BarsController live compass target', () {
    test('updates live distance and switches closest bar without extra network calls', () async {
      const origin = LatLng(48.8566, 2.3522);
      const barNorth = Bar(
        id: 'node/north',
        name: 'Le Nord',
        category: BarCategory.bar,
        position: LatLng(48.8576, 2.3522), // ~111 m north
      );
      const barSouth = Bar(
        id: 'node/south',
        name: 'Le Sud',
        category: BarCategory.pub,
        position: LatLng(48.8546, 2.3522), // ~222 m south
      );

      final positions = StreamController<LatLng>.broadcast();
      addTearDown(positions.close);

      final barSource = _FakeBarSource(const [barNorth, barSouth]);
      final priceStore = UserPriceStore(InMemoryStorage());
      await priceStore.load();

      final controller = BarsController(
        repository: BarRepository(primary: barSource),
        locationService: _StreamLocationService(
          const LocationFound(origin),
          positions,
        ),
        priceStore: priceStore,
      );
      addTearDown(controller.dispose);

      await controller.start();
      expect(barSource.calls, 1);
      expect(controller.compassTarget?.bar.id, 'node/north');
      expect(controller.compassTarget!.distanceMeters, closeTo(111, 5));

      // Walk within 5 meters of barSouth: compass switches target with 0 extra fetches.
      controller.updateUserPosition(const LatLng(48.85464, 2.3522));
      expect(barSource.calls, 1);
      expect(controller.compassTarget?.bar.id, 'node/south');
      expect(controller.compassTarget!.distanceMeters, lessThan(10));
    });
  });

  group('BarCompassView widget', () {
    testWidgets(
      'points toward closest bar with heading and agitates wildly under 10 m',
      (tester) async {
        const startPos = LatLng(48.8566, 2.3522);
        // Bar ~150 m due East of startPos.
        const eastBar = Bar(
          id: 'node/east',
          name: 'La Taverne des Pirates',
          category: BarCategory.pub,
          position: LatLng(48.8566, 2.35425),
          address: 'Quai du Trésor, Paris',
        );

        final positions = StreamController<LatLng>.broadcast();
        final headings = StreamController<double?>.broadcast();
        addTearDown(() async {
          await positions.close();
          await headings.close();
        });

        final compassService = _StreamCompassService(headings);
        final priceStore = UserPriceStore(InMemoryStorage());
        await priceStore.load();

        final dependencies = AppDependencies(
          barRepository: BarRepository(primary: _FakeBarSource(const [eastBar])),
          locationService: _StreamLocationService(
            const LocationFound(startPos),
            positions,
          ),
          priceStore: priceStore,
          compassService: compassService,
          tileProvider: _TestTileProvider(),
        );

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        // Sensors stay inactive while on Liste tab.
        expect(compassService.listenCount, 0);

        // Open Boussole via the quick "Guider" action on the closest bar card.
        await tester.tap(find.text('Guider'));
        await tester.pumpAndSettle();

        expect(compassService.listenCount, 1);
        expect(find.text('La Taverne des Pirates'), findsWidgets);

        // Phone faces North (heading = 0°): bar due East -> needle points ~90° (π/2).
        headings.add(0);
        await tester.pumpAndSettle();
        var painter = _dialPainter(tester);
        expect(painter.isAgitated, isFalse);
        expect(painter.needleAngleRadians, closeTo(math.pi / 2, 0.08));
        expect(find.text('À droite'), findsOneWidget);

        // User turns to face East (heading = 90°): needle points straight ahead (~0°).
        headings.add(90);
        await tester.pumpAndSettle();
        painter = _dialPainter(tester);
        expect(painter.isAgitated, isFalse);
        expect(
          shortestAngleDeltaDegrees(
            0,
            painter.needleAngleRadians * 180 / math.pi,
          ).abs(),
          lessThan(5),
        );
        expect(find.text('Tout droit'), findsOneWidget);

        // User walks within ~5 m of the bar -> Sea of Thieves agitation mode!
        positions.add(const LatLng(48.8566, 2.35418));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Vous y êtes ! (< 10 m)'), findsOneWidget);
        expect(
          find.text('La boussole s\'affole : le bar est juste là !'),
          findsOneWidget,
        );

        final firstAgitated = _dialPainter(tester);
        expect(firstAgitated.isAgitated, isTrue);

        await tester.pump(const Duration(milliseconds: 220));
        final secondAgitated = _dialPainter(tester);
        expect(secondAgitated.isAgitated, isTrue);
        expect(
          (secondAgitated.needleAngleRadians - firstAgitated.needleAngleRadians)
              .abs(),
          greaterThan(0.5),
        );

        // Switching back to Liste stops the infinite agitation and cancels sensors.
        await tester.tap(find.text('Liste'));
        await tester.pumpAndSettle();
        expect(compassService.cancelCount, 1);
      },
    );

    testWidgets(
      'progressively increases compass agitation every 10 m from 50 m to < 10 m and calms down beyond 50 m',
      (tester) async {
        const startPos = LatLng(48.8566, 2.3522);
        // Bar ~150 m due East of startPos.
        const eastBar = Bar(
          id: 'node/east',
          name: 'La Taverne des Pirates',
          category: BarCategory.pub,
          position: LatLng(48.8566, 2.35425),
        );

        final positions = StreamController<LatLng>.broadcast();
        final headings = StreamController<double?>.broadcast();
        addTearDown(() async {
          await positions.close();
          await headings.close();
        });

        final priceStore = UserPriceStore(InMemoryStorage());
        await priceStore.load();

        final dependencies = AppDependencies(
          barRepository: BarRepository(primary: _FakeBarSource(const [eastBar])),
          locationService: _StreamLocationService(
            const LocationFound(startPos),
            positions,
          ),
          priceStore: priceStore,
          compassService: _StreamCompassService(headings),
          tileProvider: _TestTileProvider(),
        );

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Guider'));
        await tester.pumpAndSettle();

        // Face East (towards the bar): calm at ~150 m.
        headings.add(90);
        await tester.pumpAndSettle();
        expect(_dialPainter(tester).agitationIntensity, 0.0);
        expect(_dialPainter(tester).isAgitated, isFalse);
        expect(_dialPainter(tester).isFullyAgitated, isFalse);

        Future<double> measureMaxNeedleDeviation(LatLng pos) async {
          positions.add(pos);
          await tester.pump();
          var maxAbs = 0.0;
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 80));
            final angleDeg = shortestAngleDeltaDegrees(
              0,
              _dialPainter(tester).needleAngleRadians * 180 / math.pi,
            ).abs();
            maxAbs = math.max(maxAbs, angleDeg);
          }
          return maxAbs;
        }

        // Step 1 (~45 m): slight agitation starts, directional hint remains visible.
        final dev45 = await measureMaxNeedleDeviation(
          const LatLng(48.8566, 2.35364),
        );
        expect(_dialPainter(tester).agitationIntensity, closeTo(0.2, 1e-9));
        expect(_dialPainter(tester).isAgitated, isTrue);
        expect(_dialPainter(tester).isFullyAgitated, isFalse);
        expect(find.text('Tout droit'), findsOneWidget);
        expect(find.text('Vous y êtes ! (< 10 m)'), findsNothing);
        expect(dev45, greaterThan(1.0));
        expect(dev45, lessThan(10.0));

        // Step 2 (~35 m): agitation intensity rises to 0.4.
        positions.add(const LatLng(48.8566, 2.35377));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(_dialPainter(tester).agitationIntensity, closeTo(0.4, 1e-9));
        expect(_dialPainter(tester).isFullyAgitated, isFalse);

        // Step 3 (~25 m): agitation intensity rises to 0.6.
        positions.add(const LatLng(48.8566, 2.35391));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(_dialPainter(tester).agitationIntensity, closeTo(0.6, 1e-9));
        expect(_dialPainter(tester).isFullyAgitated, isFalse);

        // Step 4 (~15 m): strong pre-arrival agitation (0.8), noticeably wider wobble.
        final dev15 = await measureMaxNeedleDeviation(
          const LatLng(48.8566, 2.35405),
        );
        expect(_dialPainter(tester).agitationIntensity, closeTo(0.8, 1e-9));
        expect(_dialPainter(tester).isAgitated, isTrue);
        expect(_dialPainter(tester).isFullyAgitated, isFalse);
        expect(find.text('Vous y êtes ! (< 10 m)'), findsNothing);
        expect(dev15, greaterThan(dev45 * 2));

        // Step 5 (~5 m): full Sea of Thieves frenzy (< 10 m).
        positions.add(const LatLng(48.8566, 2.35418));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(_dialPainter(tester).agitationIntensity, closeTo(1.0, 1e-9));
        expect(_dialPainter(tester).isAgitated, isTrue);
        expect(_dialPainter(tester).isFullyAgitated, isTrue);
        expect(find.text('Vous y êtes ! (< 10 m)'), findsOneWidget);

        // Walking back beyond 50 m calms the compass and stops the repeating loop.
        positions.add(startPos);
        await tester.pumpAndSettle();
        expect(_dialPainter(tester).agitationIntensity, 0.0);
        expect(_dialPainter(tester).isAgitated, isFalse);
      },
    );

    testWidgets(
      'falls back cleanly to North-up on narrow screen when compass sensor is unavailable',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const paris = LatLng(48.8566, 2.3522);
        const bar = Bar(
          id: 'node/north',
          name: 'Le Comptoir du Nord',
          category: BarCategory.bar,
          position: LatLng(48.8580, 2.3522),
        );

        final positions = StreamController<LatLng>.broadcast();
        final headings = StreamController<double?>.broadcast();
        addTearDown(() async {
          await positions.close();
          await headings.close();
        });

        final priceStore = UserPriceStore(InMemoryStorage());
        await priceStore.load();

        final dependencies = AppDependencies(
          barRepository: BarRepository(primary: _FakeBarSource(const [bar])),
          locationService: _StreamLocationService(
            const LocationFound(paris),
            positions,
          ),
          priceStore: priceStore,
          compassService: _StreamCompassService(headings),
          tileProvider: _TestTileProvider(),
        );

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Boussole'));
        await tester.pumpAndSettle();

        headings.add(null);
        await tester.pumpAndSettle();

        expect(
          find.text('Capteur boussole indisponible · Nord en haut'),
          findsOneWidget,
        );
        final painter = _dialPainter(tester);
        expect(painter.isAgitated, isFalse);
        expect(painter.roseAngleRadians, closeTo(0, 0.01));
      },
    );
  });
}
