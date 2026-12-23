import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:transit_route_optimizer/app.dart';
import 'package:transit_route_optimizer/screens/seramove_screen.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/widgets/alternative_routes_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/location_selection_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/search_settings_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('14G.38 - Dataset v1.2.0 Integrity & Graph Invariants', () {
    late GraphRepository graph;
    late DynamicTrafficRepository trafficRepo;

    setUpAll(() async {
      graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
      trafficRepo = await DynamicTrafficRepository.load(graphRepository: graph);
    });

    test('01 - Dataset v1.2.0 counts, metadata, and no duplicate edges', () {
      expect(graph.datasetVersion, '1.2.0');
      expect(graph.isStateExpanded, isTrue);
      expect(graph.supportsGeometry, isTrue);
      expect(graph.locations.length, 72);
      expect(graph.coveredLocations.length, 55);
      expect(graph.uncoveredLocations.length, 17);
      expect(graph.nodes.length, 1168);
      expect(graph.edges.length, 4634);
      expect(graph.routeIds.length, 11);

      final pairs = <String>{};
      for (final edge in graph.edges.values) {
        expect(graph.nodes.containsKey(edge.sourceNodeId), isTrue);
        expect(graph.nodes.containsKey(edge.targetNodeId), isTrue);
        expect(pairs.add('${edge.sourceNodeId}|${edge.targetNodeId}'), isTrue);
        expect(edge.distanceKm.isFinite && edge.distanceKm >= 0, isTrue);
        expect(
          edge.normalTimeMinutes.isFinite && edge.normalTimeMinutes >= 0,
          isTrue,
        );
        expect(edge.costDistance.isFinite && edge.costDistance >= 0, isTrue);
        expect(edge.costTime.isFinite && edge.costTime >= 0, isTrue);
        expect(edge.costFare.isFinite && edge.costFare >= 0, isTrue);
        expect(edge.fareGeneralIdr >= 0, isTrue);
        expect(edge.fareStudentIdr >= 0, isTrue);
      }
    });

    test('02 - Covered locations are connected and no unintended orphans', () {
      final originIds = <String>{};
      final destIds = <String>{};

      for (final loc in graph.coveredLocations) {
        expect(graph.outgoingEdges(loc.originNodeId), isNotEmpty);
        expect(graph.incomingEdges(loc.destinationNodeId), isNotEmpty);
        originIds.add(loc.originNodeId);
        destIds.add(loc.destinationNodeId);
      }

      // Every non-origin/non-destination node has at least one incident edge.
      final disconnected = <String>[];
      for (final node in graph.nodes.values) {
        if (node.isOrigin || node.isDestination) continue;
        final degree =
            graph.outgoingEdges(node.id).length +
            graph.incomingEdges(node.id).length;
        if (degree == 0) {
          disconnected.add(node.id);
        }
      }
      expect(disconnected, isEmpty);

      // Every dynamic traffic corridor references valid ride edges.
      expect(trafficRepo.scenarioCount, 6);
      expect(trafficRepo.odReferenceCount, 55 * 54 * 3);
      for (final corridor in trafficRepo.corridors.values) {
        for (final geo in corridor.affectedGeometries) {
          for (final edgeId in geo.stateEdgeIds) {
            final edge = graph.getEdge(edgeId);
            expect(edge, isNotNull);
            expect(edge!.isRide, isTrue);
          }
        }
      }
    });
  });

  group('14G.38 - End-to-End 16 Features via RouteSearchController', () {
    late RouteSearchController controller;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      controller = RouteSearchController(assetDirectory: 'assets/data_v1_2_0');
      await controller.initialize();
    });

    tearDown(() {
      controller.dispose();
    });

    void verifyMetrics(RouteResult route, TrafficEngine traffic) {
      final plan = controller.dynamicTrafficPlan!;
      var dist = 0.0;
      var time = 0.0;
      var fareGen = 0;
      var fareStu = 0;
      var boardings = 0;
      var cost = 0.0;

      for (final edge in route.edges) {
        final base = controller.repository!.getEdge(edge.id)!;
        final adj = traffic.adjustEdge(base, trafficPlan: plan);
        expect(adj, isNotNull);
        dist += adj!.distanceKm;
        time += adj.costTime;
        fareGen += adj.fareGeneralIdr;
        fareStu += adj.fareStudentIdr;
        boardings += adj.boardingCount;
        cost += adj.cost(route.objective);
      }

      expect(route.distanceKm, closeTo(dist, 1e-6));
      expect(route.timeMinutes, closeTo(time, 1e-6));
      expect(route.fareGeneralIdr, fareGen);
      expect(route.fareStudentIdr, fareStu);
      expect(route.boardingCount, boardings);
      expect(route.transferCount, boardings > 0 ? boardings - 1 : 0);
      expect(route.totalCost, closeTo(cost, 1e-6));
      expect(YenEngine.validJourney(route.edges), isTrue);
    }

    test(
      'Features 1-5: origin, destination, swap, UCS, Greedy isolation',
      () async {
        // Invalid empty search
        await controller.search();
        expect(controller.error, 'INVALID_SEARCH_INPUT');

        // 1 & 2. Origin & Destination selection
        controller.setOrigin('N065');
        controller.setDestination('N043');
        expect(controller.originId, 'N065');
        expect(controller.destinationId, 'N043');
        expect(controller.canSearch, isTrue);

        // 3. Swap
        controller.swapLocations();
        expect(controller.originId, 'N043');
        expect(controller.destinationId, 'N065');
        controller.swapLocations();
        expect(controller.originId, 'N065');
        expect(controller.destinationId, 'N043');

        // 4. UCS-only mode
        controller.setMode(SearchMode.ucs);
        await controller.search();
        expect(controller.error, isNull);
        expect(controller.ucsResult?.found, isTrue);
        expect(controller.greedyResult, isNull);
        expect(controller.yenAnalysisRunCount, 0);
        expect(controller.alternatives, isEmpty);

        // 5. Greedy-only mode
        controller.setMode(SearchMode.greedy);
        await controller.search();
        expect(controller.error, isNull);
        expect(controller.greedyResult?.found, isTrue);
        expect(controller.ucsResult, isNull);
        expect(controller.yenAnalysisRunCount, 0);
        expect(controller.alternatives, isEmpty);

        // Compare mode still does NOT auto-run Yen
        controller.setMode(SearchMode.compare);
        await controller.search();
        expect(controller.ucsResult?.found, isTrue);
        expect(controller.greedyResult?.found, isTrue);
        expect(controller.yenAnalysisRunCount, 0);
        expect(controller.alternatives, isEmpty);
      },
    );

    test(
      'Features 6-12: Yen on-demand, metrics, fares, transfers, map geometry',
      () async {
        final traffic = TrafficEngine(controller.repository!);
        final geometry = controller.geometryService!;

        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setObjective(OptimizationObjective.time);
        controller.setScenario('S00');

        await controller.search();
        final ucsBefore = controller.ucsResult!;
        final greedyBefore = controller.greedyResult!;

        // 7-11. Metrics & fares
        verifyMetrics(ucsBefore, traffic);
        verifyMetrics(greedyBefore, traffic);

        controller.setPassengerType(PassengerType.general);
        expect(
          controller.displayedFare(ucsBefore),
          ucsBefore.boardingCount * 5000,
        );
        controller.setPassengerType(PassengerType.student);
        expect(
          controller.displayedFare(ucsBefore),
          ucsBefore.boardingCount * 3500,
        );

        // 6. On-demand Yen
        expect(controller.yenAnalysisRunCount, 0);
        await controller.analyzeAlternatives(maxAlternatives: 4);
        expect(controller.yenAnalysisRunCount, 1);
        expect(controller.alternatives.length, 4);
        expect(identical(controller.ucsResult, ucsBefore), isTrue);
        expect(identical(controller.greedyResult, greedyBefore), isTrue);

        final sigs = <String>{};
        for (var i = 0; i < controller.alternatives.length; i++) {
          final alt = controller.alternatives[i];
          verifyMetrics(alt, traffic);
          expect(sigs.add(YenEngine.routeSignature(alt.edges)), isTrue);
          if (i > 0) {
            expect(
              alt.totalCost,
              greaterThanOrEqualTo(
                controller.alternatives[i - 1].totalCost - 1e-9,
              ),
            );
          }
        }
        expect(
          controller.alternatives.first.totalCost,
          closeTo(ucsBefore.totalCost, 1e-6),
        );

        // 12. Geometry segments for UCS, Greedy, and previewed Yen alternative
        for (final route in [ucsBefore, greedyBefore]) {
          expect(geometry.rideSegments(route), isNotEmpty);
          expect(geometry.routePoints(route), isNotEmpty);
        }

        final chosenAlt = controller.alternatives[1];
        controller.selectAlternativeForPreview(chosenAlt);
        expect(identical(controller.previewedAlternative, chosenAlt), isTrue);
        expect(geometry.rideSegments(chosenAlt), isNotEmpty);
        expect(geometry.routePoints(chosenAlt), isNotEmpty);
      },
    );

    test(
      'Features 13-16: dynamic traffic, rerouting, closure, not found',
      () async {
        final geometry = controller.geometryService!;
        final ucsEngine = UcsEngine(controller.repository!);

        // 13 & 14. Dynamic traffic & rerouting check across S00-S04
        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setObjective(OptimizationObjective.time);

        double? previousTime;
        var sawTrafficDelay = false;
        for (final scenarioId in ['S00', 'S01', 'S02', 'S03', 'S04']) {
          controller.setScenario(scenarioId);
          await controller.search();
          expect(controller.ucsResult?.found, isTrue);
          expect(controller.greedyResult?.found, isTrue);

          final plan = controller.dynamicTrafficPlan!;
          if (scenarioId != 'S00') {
            expect(plan.affectedEdgeCount, greaterThan(0));
            expect(geometry.dynamicTrafficSegments(plan), isNotEmpty);
            if (controller.ucsResult!.timeMinutes > (previousTime ?? 0)) {
              sawTrafficDelay = true;
            }
          }
          previousTime = controller.ucsResult!.timeMinutes;
        }
        expect(sawTrafficDelay, isTrue);

        // Find a real rerouting pair under S04 vs S00 (light scan of 15 pairs)
        var reroutedFound = false;
        final covered = controller.locations.map((l) => l.id).toList();
        for (var i = 0; i < covered.length && !reroutedFound; i += 4) {
          for (var j = 0; j < covered.length && !reroutedFound; j += 4) {
            if (i == j) continue;
            controller.setOrigin(covered[i]);
            controller.setDestination(covered[j]);
            controller.setScenario('S04');
            await controller.search();
            if (controller.ucsRerouting?.rerouted == true) {
              reroutedFound = true;
              expect(controller.ucsRerouting!.status, 'ROUTE_CHANGED');
            }
          }
        }
        expect(reroutedFound, isTrue);

        // 15. Reachable closure (pick one verified reachable OD under S05)
        String? reachableOrigin;
        String? reachableDest;
        for (var i = 0; i < covered.length && reachableOrigin == null; i += 3) {
          for (
            var j = 0;
            j < covered.length && reachableOrigin == null;
            j += 3
          ) {
            if (i == j) continue;
            controller.setOrigin(covered[i]);
            controller.setDestination(covered[j]);
            controller.setScenario('S05');
            await controller.search();
            if (controller.ucsResult?.found == true) {
              reachableOrigin = covered[i];
              reachableDest = covered[j];
            }
          }
        }
        expect(reachableOrigin, isNotNull);
        expect(reachableDest, isNotNull);
        expect(controller.dynamicTrafficPlan!.isClosure, isTrue);
        expect(
          controller.alternativeViolatesClosure(controller.ucsResult!),
          isFalse,
        );
        if (controller.greedyResult?.found == true) {
          expect(
            controller.alternativeViolatesClosure(controller.greedyResult!),
            isFalse,
          );
        }

        await controller.analyzeAlternatives(maxAlternatives: 3);
        expect(controller.alternatives, isNotEmpty);
        for (final alt in controller.alternatives) {
          expect(controller.alternativeViolatesClosure(alt), isFalse);
          expect(controller.isAlternativeValid(alt), isTrue);
        }
        final optimalClosure = ucsEngine.search(
          originId: reachableOrigin!,
          destinationId: reachableDest!,
          objective: OptimizationObjective.time,
          trafficPlan: controller.dynamicTrafficPlan!,
        );
        expect(
          controller.alternatives.first.totalCost,
          closeTo(optimalClosure.totalCost, 1e-6),
        );

        // 16. Unreachable closure -> ROUTE_NOT_FOUND & empty alternatives
        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setScenario('S05');
        await controller.search();
        expect(controller.ucsResult?.found, isFalse);
        expect(controller.greedyResult?.found, isFalse);
        expect(controller.error, 'ROUTE_NOT_FOUND');

        await controller.analyzeAlternatives(maxAlternatives: 3);
        expect(controller.alternatives, isEmpty);
      },
    );
  });

  group('14G.38 - UI/UX, Responsiveness, and Navigation', () {
    testWidgets(
      'SearchSettingsPanel reflects dynamic traffic count accurately',
      (tester) async {
        final controller = RouteSearchController(
          assetDirectory: 'assets/data_v1_2_0',
        );
        await tester.runAsync(() => controller.initialize());
        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setScenario('S03');
        await tester.runAsync(() => controller.search());

        final dynamicCount = controller.affectedTrafficEdgeCount;
        expect(dynamicCount, greaterThan(4));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SearchSettingsPanel(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Segmen terdampak: $dynamicCount'),
          findsOneWidget,
          reason:
              'SearchSettingsPanel should display actual dynamic plan affected '
              'edge count ($dynamicCount), not static scenario count (4)',
        );

        controller.dispose();
      },
    );

    testWidgets(
      'AlternativeRoutesPanel and LocationSelectionPanel states & no duplicate error',
      (tester) async {
        final controller = RouteSearchController(
          assetDirectory: 'assets/data_v1_2_0',
        );
        await tester.runAsync(() => controller.initialize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    LocationSelectionPanel(controller: controller),
                    AlternativeRoutesPanel(controller: controller),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger error with empty origin/destination
        await tester.runAsync(() => controller.search());
        await tester.pumpAndSettle();
        expect(find.text('INVALID_SEARCH_INPUT'), findsOneWidget);

        // Select valid OD, run search -> Yen stays idle
        controller.setOrigin('N065');
        controller.setDestination('N043');
        await tester.runAsync(() => controller.search());
        await tester.pumpAndSettle();
        expect(controller.yenAnalysisRunCount, 0);
        expect(find.byKey(const Key('yen_alternatives_table')), findsNothing);

        // Run Yen analysis -> table appears
        final btn = find.byKey(const Key('analyze_alternatives_button'));
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(controller.yenAnalysisRunCount, 1);
        expect(find.byKey(const Key('yen_alternatives_table')), findsOneWidget);

        controller.dispose();
      },
    );

    testWidgets(
      'MainNavigation responsive layouts (desktop, tablet, mobile) & legacy nav',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        for (final size in const [
          Size(1400, 900),
          Size(950, 800),
          Size(390, 844),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(const TransitRouteOptimizer());
          await tester.pump();
          expect(find.text('SERAMOVE'), findsOneWidget);
          expect(find.byType(SeraMoveScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        // Navigate to legacy MapScreen and pop back
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(const TransitRouteOptimizer());
        await tester.pump();
        await tester.tap(find.byIcon(Icons.history_edu));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Legacy - Dataset Lama'), findsOneWidget);
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('SERAMOVE'), findsOneWidget);

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
      },
    );
  });
}
