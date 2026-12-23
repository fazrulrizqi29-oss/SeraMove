import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/journey_simulation.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/osrm_routing_service.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';
import 'package:transit_route_optimizer/transport/widgets/journey_simulation_marker.dart';
import 'package:transit_route_optimizer/transport/widgets/journey_simulation_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/transport_map_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository dynamicTraffic;
  late RouteGeometryService geometry;
  late UcsEngine ucs;
  late GreedyEngine greedy;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    geometry = await RouteGeometryService.load(graph);
    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
  });

  group('JourneySimulationBuilder - Core Simulation Logic', () {
    test('01 - Single angkot route (N065 -> N043) has walking, boarding, ride, alighting, egress, and arrival', () {
      final planTraffic = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );
      final route = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: planTraffic,
      );
      expect(route.found, isTrue);

      final simPlan = JourneySimulationBuilder.build(
        route: route,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
      );

      expect(simPlan.isValid, isTrue);
      expect(simPlan.originName, 'Pasar Induk Rau');
      expect(simPlan.destinationName, 'Mall of Serang');
      expect(simPlan.totalDistanceKm, closeTo(route.distanceKm, 1e-6));
      expect(simPlan.totalTimeMinutes, closeTo(route.timeMinutes, 1e-6));
      expect(simPlan.totalFareIdr, route.fareGeneralIdr);
      expect(simPlan.totalTransfers, 0);

      final kinds = simPlan.segments.map((s) => s.stepKind).toList();
      expect(kinds, contains(SimulationStepKind.walkToBoard));
      expect(kinds, contains(SimulationStepKind.board));
      expect(kinds, contains(SimulationStepKind.ride));
      expect(kinds, contains(SimulationStepKind.alight));
      expect(kinds, contains(SimulationStepKind.walkToDestination));

      // Snapshot at 0% = walking toward boarding location.
      final startSnap = simPlan.snapshotAt(0.0);
      expect(startSnap.markerMode, SimulationMarkerMode.walking);
      expect(startSnap.statusText, 'Berjalan kaki menuju lokasi naik angkot.');
      expect(startSnap.distanceTraveledKm, closeTo(0.0, 1e-9));

      // Snapshot during ride = angkot with route 03 color.
      final rideSeg = simPlan.segments.firstWhere(
        (s) => s.stepKind == SimulationStepKind.ride,
      );
      final midRideT = (rideSeg.startFraction + rideSeg.endFraction) / 2;
      final rideSnap = simPlan.snapshotAt(midRideT);
      expect(rideSnap.markerMode, SimulationMarkerMode.angkot);
      expect(rideSnap.activeRouteId, '03');
      expect(rideSnap.activeColor, TransitRoutePalette.colorForRoute('03'));
      expect(
        rideSnap.statusText,
        'Dalam perjalanan menggunakan angkot trayek 03.',
      );
      expect(rideSnap.bearingRadians.isFinite, isTrue);

      // Snapshot at 100% = arrived.
      final endSnap = simPlan.snapshotAt(1.0);
      expect(endSnap.isArrived, isTrue);
      expect(endSnap.markerMode, SimulationMarkerMode.completed);
      expect(endSnap.statusText, 'Telah sampai di tujuan.');
      expect(endSnap.remainingDistanceKm, 0.0);
      expect(endSnap.remainingTimeMinutes, 0.0);
      expect(endSnap.progressPercent, 100.0);

      // Ensure zero raw codes or Lampu Lalu Lintas in simulation labels.
      final rawCode = RegExp(r'\b(TR\d{4,}|FIRST_|CONT_|WAIT_|EXIT_|BUS_)\w*');
      for (final seg in simPlan.segments) {
        expect(seg.currentLocation.contains('Lampu Lalu Lintas'), isFalse);
        expect(seg.nextLocation.contains('Lampu Lalu Lintas'), isFalse);
        expect(seg.statusText.contains('Lampu Lalu Lintas'), isFalse);
        expect(rawCode.hasMatch(seg.currentLocation), isFalse);
        expect(rawCode.hasMatch(seg.nextLocation), isFalse);
        expect(rawCode.hasMatch(seg.statusText), isFalse);
      }
    });

    test('02 - Multi-transfer route handles direct color transition without switching to walking icon', () {
      // Find a route with >= 1 direct transfer (alighting -> [zero-dist transfer] -> boarding).
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      JourneySimulationPlan? directTransferPlan;
      JourneySimulationPlan? multiTransferPlan;

      for (var i = 0; i < covered.length; i += 2) {
        for (var j = 0; j < covered.length; j += 2) {
          if (i == j) continue;
          final route = ucs.search(
            originId: covered[i],
            destinationId: covered[j],
            objective: OptimizationObjective.time,
          );
          if (!route.found || route.transferCount < 1) continue;

          final candidate = JourneySimulationBuilder.build(
            route: route,
            repository: graph,
            geometryService: geometry,
            passengerType: PassengerType.general,
          );

          if (directTransferPlan == null &&
              candidate.segments.any((s) => s.isDirectTransfer)) {
            directTransferPlan = candidate;
          }
          if (multiTransferPlan == null && route.transferCount >= 2) {
            multiTransferPlan = candidate;
          }
          if (directTransferPlan != null && multiTransferPlan != null) {
            break;
          }
        }
        if (directTransferPlan != null && multiTransferPlan != null) break;
      }

      expect(directTransferPlan, isNotNull);
      final transferSeg = directTransferPlan!.segments.firstWhere(
        (s) => s.isDirectTransfer,
      );

      // Must stay in angkot mode during direct transfer (never walking!).
      expect(transferSeg.markerMode, SimulationMarkerMode.angkot);
      expect(transferSeg.fromColor, isNot(transferSeg.toColor));

      final earlyT =
          transferSeg.startFraction +
          (transferSeg.endFraction - transferSeg.startFraction) * 0.1;
      final midT =
          transferSeg.startFraction +
          (transferSeg.endFraction - transferSeg.startFraction) * 0.5;
      final lateT =
          transferSeg.startFraction +
          (transferSeg.endFraction - transferSeg.startFraction) * 0.9;

      final earlySnap = directTransferPlan.snapshotAt(earlyT);
      final midSnap = directTransferPlan.snapshotAt(midT);
      final lateSnap = directTransferPlan.snapshotAt(lateT);

      expect(earlySnap.markerMode, SimulationMarkerMode.angkot);
      expect(midSnap.markerMode, SimulationMarkerMode.angkot);
      expect(lateSnap.markerMode, SimulationMarkerMode.angkot);
      expect(earlySnap.activeRouteId, transferSeg.routeId);
      expect(lateSnap.activeRouteId, transferSeg.nextRouteId);
      // Direct transfer keeps exact stationary position & preserves previous ride bearing.
      expect(midSnap.position, equals(earlySnap.position));
      expect(lateSnap.position, equals(earlySnap.position));
      expect(
        midSnap.bearingRadians,
        closeTo(transferSeg.stationaryBearingRadians, 1e-9),
      );
      expect(
        lateSnap.bearingRadians,
        closeTo(transferSeg.stationaryBearingRadians, 1e-9),
      );
      final expectedMid = Color.lerp(
        transferSeg.fromColor,
        transferSeg.toColor,
        0.5,
      )!;
      expect(midSnap.activeColor.r, closeTo(expectedMid.r, 1e-3));
      expect(midSnap.activeColor.g, closeTo(expectedMid.g, 1e-3));
      expect(midSnap.activeColor.b, closeTo(expectedMid.b, 1e-3));
      expect(lateSnap.completedTransfers, transferSeg.completedTransfersAtEnd);

      // Also check multi-transfer route (>=2 transfers) if available.
      if (multiTransferPlan != null) {
        expect(multiTransferPlan.totalTransfers, greaterThanOrEqualTo(2));
        expect(
          multiTransferPlan.snapshotAt(1.0).completedTransfers,
          multiTransferPlan.totalTransfers,
        );
      }
    });

    test('03 - Traffic congestion updates simulation segment durations proportionally and supports Greedy', () {
      final normalPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );
      final heavyPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      );

      final ucsNormal = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: normalPlan,
      );
      final ucsHeavy = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: heavyPlan,
      );
      final greedyHeavy = greedy.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: heavyPlan,
      );

      final simNormal = JourneySimulationBuilder.build(
        route: ucsNormal,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.student,
      );
      final simHeavy = JourneySimulationBuilder.build(
        route: ucsHeavy,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.student,
      );
      final simGreedy = JourneySimulationBuilder.build(
        route: greedyHeavy,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.student,
      );

      expect(
        simHeavy.totalTimeMinutes,
        greaterThan(simNormal.totalTimeMinutes),
      );
      expect(simHeavy.totalFareIdr, ucsHeavy.fareStudentIdr);
      expect(simGreedy.algorithm, 'Greedy');
      expect(
        simGreedy.totalTimeMinutes,
        closeTo(greedyHeavy.timeMinutes, 1e-6),
      );
    });

    test('04 - Default osmNetwork mode locks exactly onto OSM road geometry; osrmRoute mode uses OSRM geometry with OSM fallback', () {
      final route = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
      );
      final accessEdge = route.edges.firstWhere((e) => e.isAccess);
      final osrmPoints = const [
        LatLng(-6.1098, 106.1610),
        LatLng(-6.1105, 106.1615),
        LatLng(-6.1112, 106.1620),
      ];

      final osrmEstimate = OsrmRouteEstimate(
        algorithm: route.algorithm,
        objective: route.objective,
        distanceKm: route.distanceKm,
        walkingDistanceKm: route.walkingDistanceKm,
        timeMinutes: route.timeMinutes,
        graphDistanceKm: route.distanceKm,
        graphWalkingDistanceKm: route.walkingDistanceKm,
        graphTimeMinutes: route.timeMinutes,
        fareGeneralIdr: route.fareGeneralIdr,
        fareStudentIdr: route.fareStudentIdr,
        boardingCount: route.boardingCount,
        transferCount: route.transferCount,
        objectiveCost: route.totalCost,
        source: OsrmRouteSource.osrmLive,
        fallbackReason: null,
        liveSegmentCount: 1,
        totalSegmentCount: 1,
        segments: [
          OsrmSegmentEstimate(
            edgeId: accessEdge.id,
            edgeType: accessEdge.edgeType,
            distanceKm: accessEdge.distanceKm,
            durationMinutes: accessEdge.costTime,
            trafficFactor: 1.0,
            source: OsrmRouteSource.osrmLive,
            geometryPoints: osrmPoints,
          ),
        ],
      );

      // 1. Default mode (osmNetwork) guarantees moving marker stays on the drawn OSM route.
      final osmMode = JourneySimulationBuilder.build(
        route: route,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
        osrmEstimate: osrmEstimate,
      );
      expect(osmMode.geometryMode, SimulationGeometryMode.osmNetwork);
      expect(osmMode.usesAnyOsrmGeometry, isFalse);
      expect(osmMode.osrmPathSegments, isEmpty);
      final expectedOsmFirstEdge = geometry.resolver!.requireGeometryForEdgeId(
        accessEdge.id,
      );
      expect(
        osmMode.segments.first.points.first.latitude,
        closeTo(expectedOsmFirstEdge.sourceCoordinate.latitude, 1e-5),
      );
      expect(
        osmMode.segments.first.points.first.longitude,
        closeTo(expectedOsmFirstEdge.sourceCoordinate.longitude, 1e-5),
      );

      // Every moving vertex in OSM mode matches geometry.routePoints(route) within 1e-6 deg.
      final drawnOsmPoints = geometry.routePoints(route);
      for (final seg in osmMode.segments) {
        if (seg.points.length < 2) continue;
        for (final pt in seg.points) {
          final matchesDrawn = drawnOsmPoints.any(
            (d) =>
                (d.latitude - pt.latitude).abs() < 1e-6 &&
                (d.longitude - pt.longitude).abs() < 1e-6,
          );
          expect(
            matchesDrawn,
            isTrue,
            reason: 'Simulation point $pt diverged from drawn OSM polyline',
          );
        }
      }

      // 2. Explicit osrmRoute mode follows OSRM geometry (oriented source->target)
      // and exposes osrmPathSegments so the map can draw the matching road line.
      final osrmMode = JourneySimulationBuilder.build(
        route: route,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
        osrmEstimate: osrmEstimate,
        geometryMode: SimulationGeometryMode.osrmRoute,
      );
      expect(osrmMode.geometryMode, SimulationGeometryMode.osrmRoute);
      expect(osrmMode.usesAnyOsrmGeometry, isTrue);
      expect(osrmMode.segments.first.usesOsrmGeometry, isTrue);
      expect(osrmMode.osrmPathSegments.length, 1);
      expect(osrmMode.segments.first.points.length, osrmPoints.length);
      // Non-OSRM ride segment falls back cleanly to OSM dataset geometry.
      final rideSeg = osrmMode.segments.firstWhere(
        (s) => s.stepKind == SimulationStepKind.ride,
      );
      expect(rideSeg.usesOsrmGeometry, isFalse);
      expect(rideSeg.points.length, greaterThanOrEqualTo(2));

      // 3. Reversed OSRM geometry is auto-oriented to match source->target direction.
      final reversedEstimate = OsrmRouteEstimate(
        algorithm: route.algorithm,
        objective: route.objective,
        distanceKm: route.distanceKm,
        walkingDistanceKm: route.walkingDistanceKm,
        timeMinutes: route.timeMinutes,
        graphDistanceKm: route.distanceKm,
        graphWalkingDistanceKm: route.walkingDistanceKm,
        graphTimeMinutes: route.timeMinutes,
        fareGeneralIdr: route.fareGeneralIdr,
        fareStudentIdr: route.fareStudentIdr,
        boardingCount: route.boardingCount,
        transferCount: route.transferCount,
        objectiveCost: route.totalCost,
        source: OsrmRouteSource.osrmLive,
        fallbackReason: null,
        liveSegmentCount: 1,
        totalSegmentCount: 1,
        segments: [
          OsrmSegmentEstimate(
            edgeId: accessEdge.id,
            edgeType: accessEdge.edgeType,
            distanceKm: accessEdge.distanceKm,
            durationMinutes: accessEdge.costTime,
            trafficFactor: 1.0,
            source: OsrmRouteSource.osrmLive,
            geometryPoints: [
              expectedOsmFirstEdge.targetCoordinate,
              expectedOsmFirstEdge.sourceCoordinate,
            ],
          ),
        ],
      );
      final orientedMode = JourneySimulationBuilder.build(
        route: route,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
        osrmEstimate: reversedEstimate,
        geometryMode: SimulationGeometryMode.osrmRoute,
      );
      expect(
        orientedMode.segments.first.points.first.latitude,
        closeTo(expectedOsmFirstEdge.sourceCoordinate.latitude, 1e-5),
      );
      expect(
        orientedMode.segments.first.points.last.latitude,
        closeTo(expectedOsmFirstEdge.targetCoordinate.latitude, 1e-5),
      );
    });
  });

  group('JourneySimulationPanel & Marker Widgets', () {
    testWidgets(
      '05 - Controls, speed chips, progress bar, follow toggle, and arrival banner work cleanly',
      (tester) async {
        final route = ucs.search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
        );
        final simPlan = JourneySimulationBuilder.build(
          route: route,
          repository: graph,
          geometryService: geometry,
          passengerType: PassengerType.general,
        );
        final notifier = ValueNotifier<SimulationSnapshot?>(null);
        addTearDown(notifier.dispose);

        var started = false;
        var speed = 1.0;
        var follow = true;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: JourneySimulationPanel(
                  plan: simPlan,
                  snapshotListenable: notifier,
                  playbackState: SimulationPlaybackState.idle,
                  speedMultiplier: speed,
                  followCamera: follow,
                  selectedAlgorithm: 'UCS',
                  hasUcs: true,
                  hasGreedy: true,
                  onAlgorithmChanged: (_) {},
                  onStart: () => started = true,
                  onPause: () {},
                  onResume: () {},
                  onRestart: () {},
                  onStop: () {},
                  onSpeedChanged: (v) => speed = v,
                  onFollowCameraChanged: (v) => follow = v,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sim_start_button')), findsOneWidget);
        expect(find.byKey(const Key('sim_progress_bar')), findsOneWidget);
        expect(find.text('0,00%'), findsOneWidget);
        expect(find.text('Pasar Induk Rau'), findsWidgets);
        expect(find.byKey(const Key('sim_speed_0.5')), findsOneWidget);
        expect(find.byKey(const Key('sim_speed_1.0')), findsOneWidget);
        expect(find.byKey(const Key('sim_speed_2.0')), findsOneWidget);
        expect(find.byKey(const Key('sim_speed_4.0')), findsOneWidget);

        await tester.tap(find.byKey(const Key('sim_start_button')));
        await tester.tap(find.byKey(const Key('sim_speed_2.0')));
        await tester.tap(find.byKey(const Key('sim_follow_camera_toggle')));
        expect(started, isTrue);
        expect(speed, 2.0);
        expect(follow, isFalse);

        // Verify arrival state renders checkmark banner & summary.
        notifier.value = simPlan.snapshotAt(1.0);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: JourneySimulationPanel(
                  plan: simPlan,
                  snapshotListenable: notifier,
                  playbackState: SimulationPlaybackState.completed,
                  speedMultiplier: 1.0,
                  followCamera: true,
                  selectedAlgorithm: 'UCS',
                  hasUcs: true,
                  hasGreedy: false,
                  onAlgorithmChanged: (_) {},
                  onStart: () {},
                  onPause: () {},
                  onResume: () {},
                  onRestart: () {},
                  onStop: () {},
                  onSpeedChanged: (_) {},
                  onFollowCameraChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sim_arrival_banner')), findsOneWidget);
        expect(find.text('Anda telah sampai di tujuan'), findsOneWidget);
        expect(find.text('100,00%'), findsOneWidget);

        // No horizontal scroll views in simulation panel.
        expect(
          tester
              .widgetList<SingleChildScrollView>(
                find.byType(SingleChildScrollView),
              )
              .where((w) => w.scrollDirection == Axis.horizontal),
          isEmpty,
        );
      },
    );

    testWidgets(
      '06 - Direct transfer keeps identical angkot marker dimensions while swapping color and badge',
      (tester) async {
        final route = ucs.search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
        );
        final simPlan = JourneySimulationBuilder.build(
          route: route,
          repository: graph,
          geometryService: geometry,
          passengerType: PassengerType.general,
        );
        final baseSnap = simPlan.snapshotAt(0.5);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: JourneySimulationMarker(
                snapshot: SimulationSnapshot(
                  position: baseSnap.position,
                  bearingRadians: 0.4,
                  markerMode: SimulationMarkerMode.angkot,
                  stepKind: SimulationStepKind.directTransfer,
                  activeColor: TransitRoutePalette.colorForRoute('01'),
                  activeRouteId: '01',
                  statusText: 'Berpindah ke angkot trayek 01.',
                  currentLocation: 'Simpang Ciceri',
                  nextLocation: 'Simpang Alun-Alun',
                  distanceTraveledKm: 1.0,
                  remainingDistanceKm: 2.0,
                  remainingTimeMinutes: 10.0,
                  completedTransfers: 0,
                  totalTransfers: 1,
                  progress: 0.4,
                  walkProgress: 0.0,
                  isArrived: false,
                  isDirectTransferPause: true,
                  usesOsrmGeometry: false,
                  animationElapsedSeconds: 5.0,
                  totalAnimationSeconds: 15.0,
                ),
              ),
            ),
          ),
        );
        final sizeBefore = tester.getSize(
          find.byKey(const Key('sim_marker_angkot')),
        );
        expect(find.byKey(const Key('sim_angkot_badge_01')), findsOneWidget);
        expect(find.byKey(const Key('sim_marker_walking')), findsNothing);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: JourneySimulationMarker(
                snapshot: SimulationSnapshot(
                  position: baseSnap.position,
                  bearingRadians: 0.4,
                  markerMode: SimulationMarkerMode.angkot,
                  stepKind: SimulationStepKind.directTransfer,
                  activeColor: TransitRoutePalette.colorForRoute('03'),
                  activeRouteId: '03',
                  statusText: 'Berpindah ke angkot trayek 03.',
                  currentLocation: 'Simpang Ciceri',
                  nextLocation: 'Simpang Alun-Alun',
                  distanceTraveledKm: 1.0,
                  remainingDistanceKm: 2.0,
                  remainingTimeMinutes: 10.0,
                  completedTransfers: 1,
                  totalTransfers: 1,
                  progress: 0.45,
                  walkProgress: 0.0,
                  isArrived: false,
                  isDirectTransferPause: true,
                  usesOsrmGeometry: false,
                  animationElapsedSeconds: 5.5,
                  totalAnimationSeconds: 15.0,
                ),
              ),
            ),
          ),
        );
        final sizeAfter = tester.getSize(
          find.byKey(const Key('sim_marker_angkot')),
        );
        expect(sizeAfter, equals(sizeBefore));
        expect(find.byKey(const Key('sim_angkot_badge_03')), findsOneWidget);
        expect(find.byKey(const Key('sim_marker_walking')), findsNothing);

        // Verify walking marker & arrival marker render properly.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: JourneySimulationMarker(snapshot: simPlan.snapshotAt(0.0)),
            ),
          ),
        );
        expect(find.byKey(const Key('sim_marker_walking')), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: JourneySimulationMarker(snapshot: simPlan.snapshotAt(1.0)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sim_marker_arrived')), findsOneWidget);
      },
    );

    test('07 - Closure scenario (S05) supports reachable reroute and safely disables unreachable route', () {
      final blockedPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );
      final blockedRoute = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: blockedPlan,
      );
      expect(blockedRoute.found, isFalse);

      final emptySim = JourneySimulationBuilder.build(
        route: blockedRoute,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
      );
      expect(emptySim.isValid, isFalse);
      expect(emptySim.segments, isEmpty);

      // Find a reachable route under S05 closure.
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      RouteResult? reachableClosure;
      for (var i = 0; i < covered.length && reachableClosure == null; i += 3) {
        for (
          var j = 0;
          j < covered.length && reachableClosure == null;
          j += 3
        ) {
          if (i == j) continue;
          final plan05 = dynamicTraffic.createPlan(
            originId: covered[i],
            destinationId: covered[j],
            objective: OptimizationObjective.time,
            scenarioId: 'S05',
          );
          final candidate = ucs.search(
            originId: covered[i],
            destinationId: covered[j],
            objective: OptimizationObjective.time,
            trafficPlan: plan05,
          );
          if (candidate.found) {
            // Ensure no closed ride edge is present.
            final violates = candidate.edges.any(
              (e) => plan05.closesEdge(e.id),
            );
            expect(violates, isFalse);
            reachableClosure = candidate;
          }
        }
      }
      expect(reachableClosure, isNotNull);
      final closureSim = JourneySimulationBuilder.build(
        route: reachableClosure!,
        repository: graph,
        geometryService: geometry,
        passengerType: PassengerType.general,
      );
      expect(closureSim.isValid, isTrue);
      expect(
        closureSim.totalTimeMinutes,
        closeTo(reachableClosure.timeMinutes, 1e-6),
      );
    });

    testWidgets(
      '08 - TransportMapView full playback lifecycle (start, pause, resume, speed, restart, stop) preserves polylines',
      (tester) async {
        const pathProviderChannel = MethodChannel(
          'plugins.flutter.io/path_provider',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathProviderChannel, (call) async {
              return Directory.systemTemp.path;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(pathProviderChannel, null);
        });

        final controller = RouteSearchController(
          assetDirectory: 'assets/data_v1_2_0',
          osrmService: OsrmRoutingService(enabled: false),
        );
        addTearDown(controller.dispose);
        await tester.runAsync(() => controller.initialize());
        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setObjective(OptimizationObjective.time);
        controller.setScenario('S00');
        await tester.runAsync(() => controller.search());

        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: TransportMapView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Capture polyline colors before simulation starts.
        final polylineLayerBefore = tester.widget<PolylineLayer>(
          find.byType(PolylineLayer),
        );
        final colorsBefore = polylineLayerBefore.polylines
            .map((p) => p.color)
            .toList();

        // Start simulation.
        final startBtn = find.byKey(const Key('sim_start_button'));
        await tester.ensureVisible(startBtn);
        await tester.tap(startBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Walking marker is active at start and moves/advances.
        expect(find.byKey(const Key('sim_marker_walking')), findsOneWidget);
        expect(find.byKey(const Key('sim_pause_button')), findsOneWidget);
        final percentText1 = tester
            .widget<Text>(find.byKey(const Key('sim_progress_percent')))
            .data!;
        expect(percentText1, isNot('0,00%'));

        // Pause and verify progress stops advancing.
        await tester.tap(find.byKey(const Key('sim_pause_button')));
        await tester.pump();
        final pausedPercent = tester
            .widget<Text>(find.byKey(const Key('sim_progress_percent')))
            .data!;
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester
              .widget<Text>(find.byKey(const Key('sim_progress_percent')))
              .data,
          pausedPercent,
        );

        // Resume & change speed to 4x.
        await tester.tap(find.byKey(const Key('sim_resume_button')));
        await tester.tap(find.byKey(const Key('sim_speed_4.0')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1200));
        final afterResumePercent = tester
            .widget<Text>(find.byKey(const Key('sim_progress_percent')))
            .data!;
        expect(afterResumePercent, isNot(pausedPercent));

        // Only at most one vehicle marker exists and polyline colors stay unchanged.
        expect(
          find.byKey(const Key('sim_marker_angkot')).evaluate().length,
          lessThanOrEqualTo(1),
        );
        final polylineLayerDuring = tester.widget<PolylineLayer>(
          find.byType(PolylineLayer),
        );
        expect(
          polylineLayerDuring.polylines.map((p) => p.color).toList(),
          equals(colorsBefore),
        );

        // Switch algorithm to Greedy -> resets simulation cleanly.
        final greedyChip = find.descendant(
          of: find.byKey(const Key('sim_algorithm_selector')),
          matching: find.text('Greedy'),
        );
        await tester.ensureVisible(greedyChip);
        await tester.tap(greedyChip);
        await tester.pump();
        expect(find.byKey(const Key('sim_start_button')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('sim_progress_percent')))
              .data,
          '0,00%',
        );

        // Start, restart, and stop cleanly.
        await tester.tap(find.byKey(const Key('sim_start_button')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('sim_restart_button')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('sim_stop_button')));
        await tester.pump();
        expect(find.byKey(const Key('sim_start_button')), findsOneWidget);
        expect(find.byKey(const Key('sim_marker_walking')), findsNothing);
        expect(find.byKey(const Key('sim_marker_angkot')), findsNothing);

        // Verify on-map floating HUD can start, pause, resume, and stop without scrolling.
        expect(find.byKey(const Key('sim_map_hud')), findsOneWidget);
        final mapStartBtn = find.byKey(const Key('sim_map_start_button'));
        await tester.ensureVisible(mapStartBtn);
        await tester.pumpAndSettle();
        await tester.tap(mapStartBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('sim_map_pause_button')), findsOneWidget);
        expect(find.byKey(const Key('sim_marker_walking')), findsOneWidget);
        await tester.tap(find.byKey(const Key('sim_map_pause_button')));
        await tester.pump();
        expect(find.byKey(const Key('sim_map_resume_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('sim_map_stop_button')));
        await tester.pump();
        expect(find.byKey(const Key('sim_map_start_button')), findsOneWidget);
      },
    );

    test('09 - All 2,970 OD pairs across Kota Serang build valid walking/angkot/transfer animations', () {
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      expect(covered.length, 55);

      var totalPairs = 0;
      var singleRoutePairs = 0;
      var directTransferPairs = 0;
      var walkTransferPairs = 0;
      var walkingPairs = 0;
      var angkotPairs = 0;

      for (final originId in covered) {
        for (final destId in covered) {
          if (originId == destId) continue;
          totalPairs++;

          final route = ucs.search(
            originId: originId,
            destinationId: destId,
            objective: OptimizationObjective.time,
          );
          expect(route.found, isTrue, reason: '$originId->$destId not found');

          final plan = JourneySimulationBuilder.build(
            route: route,
            repository: graph,
            geometryService: geometry,
            passengerType: PassengerType.general,
          );
          expect(plan.isValid, isTrue, reason: '$originId->$destId invalid');
          expect(plan.segments, isNotEmpty);

          if (plan.totalTransfers == 0) singleRoutePairs++;
          if (plan.segments.any((s) => s.isDirectTransfer)) {
            directTransferPairs++;
          }
          if (plan.segments.any(
            (s) => s.stepKind == SimulationStepKind.walkTransfer,
          )) {
            walkTransferPairs++;
          }
          if (plan.segments.any((s) => s.isWalking)) walkingPairs++;
          if (plan.segments.any((s) => s.isAngkot)) angkotPairs++;

          // Sample start, mid, and end snapshots for NaN/infinity/bound safety.
          for (final t in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
            final snap = plan.snapshotAt(t);
            expect(snap.position.latitude.isFinite, isTrue);
            expect(snap.position.longitude.isFinite, isTrue);
            expect(snap.bearingRadians.isFinite, isTrue);
            expect(snap.distanceTraveledKm.isFinite, isTrue);
            expect(snap.remainingDistanceKm.isFinite, isTrue);
            expect(snap.remainingTimeMinutes.isFinite, isTrue);
            expect(snap.currentLocation.contains('Lampu Lalu Lintas'), isFalse);
            expect(snap.nextLocation.contains('Lampu Lalu Lintas'), isFalse);
          }
        }
      }

      expect(totalPairs, 2970);
      expect(walkingPairs, 2970);
      expect(angkotPairs, 2970);
      expect(singleRoutePairs, greaterThan(0));
      expect(directTransferPairs, greaterThan(0));
      expect(walkTransferPairs, greaterThan(0));
      // ignore: avoid_print
      print(
        'Kota Serang simulation coverage: $totalPairs/2970 OD pairs PASS | '
        'singleRoute=$singleRoutePairs | directTransfer=$directTransferPairs | '
        'walkTransfer=$walkTransferPairs | withWalking=$walkingPairs | '
        'withAngkot=$angkotPairs',
      );
    });

    test('09 - All 2,970 OD pairs across Kota Serang build valid walking/angkot/transfer animations', () {
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      expect(covered.length, 55);

      var totalPairs = 0;
      var singleRoutePairs = 0;
      var directTransferPairs = 0;
      var walkTransferPairs = 0;
      var walkingPairs = 0;
      var angkotPairs = 0;

      for (final originId in covered) {
        for (final destId in covered) {
          if (originId == destId) continue;
          totalPairs++;

          final route = ucs.search(
            originId: originId,
            destinationId: destId,
            objective: OptimizationObjective.time,
          );
          expect(route.found, isTrue, reason: '$originId->$destId not found');

          final plan = JourneySimulationBuilder.build(
            route: route,
            repository: graph,
            geometryService: geometry,
            passengerType: PassengerType.general,
          );
          expect(plan.isValid, isTrue, reason: '$originId->$destId invalid');
          expect(plan.segments, isNotEmpty);

          if (plan.totalTransfers == 0) singleRoutePairs++;
          if (plan.segments.any((s) => s.isDirectTransfer)) {
            directTransferPairs++;
          }
          if (plan.segments.any(
            (s) => s.stepKind == SimulationStepKind.walkTransfer,
          )) {
            walkTransferPairs++;
          }
          if (plan.segments.any((s) => s.isWalking)) walkingPairs++;
          if (plan.segments.any((s) => s.isAngkot)) angkotPairs++;

          // Sample start, mid, and end snapshots for NaN/infinity/bound safety.
          for (final t in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
            final snap = plan.snapshotAt(t);
            expect(snap.position.latitude.isFinite, isTrue);
            expect(snap.position.longitude.isFinite, isTrue);
            expect(snap.bearingRadians.isFinite, isTrue);
            expect(snap.distanceTraveledKm.isFinite, isTrue);
            expect(snap.remainingDistanceKm.isFinite, isTrue);
            expect(snap.remainingTimeMinutes.isFinite, isTrue);
            expect(snap.currentLocation.contains('Lampu Lalu Lintas'), isFalse);
            expect(snap.nextLocation.contains('Lampu Lalu Lintas'), isFalse);
          }
        }
      }

      expect(totalPairs, 2970);
      expect(walkingPairs, 2970);
      expect(angkotPairs, 2970);
      expect(singleRoutePairs, greaterThan(0));
      expect(directTransferPairs, greaterThan(0));
      expect(walkTransferPairs, greaterThan(0));
      // ignore: avoid_print
      print(
        'Kota Serang simulation coverage: $totalPairs/2970 OD pairs PASS | '
        'singleRoute=$singleRoutePairs | directTransfer=$directTransferPairs | '
        'walkTransfer=$walkTransferPairs | withWalking=$walkingPairs | '
        'withAngkot=$angkotPairs',
      );
    });
  });
}
