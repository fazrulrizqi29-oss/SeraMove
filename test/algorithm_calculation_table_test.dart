import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/screens/seramove_screen.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/transport_heuristic.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/algorithm_calculation_trace.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';
import 'package:transit_route_optimizer/transport/widgets/algorithm_calculation_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/alternative_routes_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/transport_map_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository dynamicTraffic;
  late TransportHeuristic heuristic;
  late UcsEngine ucs;
  late GreedyEngine greedy;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    heuristic = TransportHeuristic(graph);
    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
  });

  group('14G.40A - AlgorithmCalculationTrace mathematical accuracy', () {
    test(
      '01 - Pasar Induk Rau (N065) to Mall of Serang (N043) across objectives',
      () {
        for (final objective in OptimizationObjective.values) {
          final plan = dynamicTraffic.createPlan(
            originId: 'N065',
            destinationId: 'N043',
            objective: objective,
            scenarioId: 'S00',
          );

          final ucsRoute = ucs.search(
            originId: 'N065',
            destinationId: 'N043',
            objective: objective,
            trafficPlan: plan,
          );
          final greedyRoute = greedy.search(
            originId: 'N065',
            destinationId: 'N043',
            objective: objective,
            trafficPlan: plan,
          );

          final ucsTrace = CalculationTraceBuilder.build(
            route: ucsRoute,
            repository: graph,
            trafficPlan: plan,
          );
          final greedyTrace = CalculationTraceBuilder.build(
            route: greedyRoute,
            repository: graph,
            trafficPlan: plan,
          );

          // Exact node order & human-readable names (never raw IDs as primary).
          expect(ucsTrace.steps.length, ucsRoute.path.length);
          expect(ucsTrace.steps.first.nodeName, 'Pasar Induk Rau');
          expect(ucsTrace.steps.last.nodeName, 'Mall of Serang');
          expect(ucsTrace.steps.first.activityLabel, 'Titik awal');
          expect(ucsTrace.steps.last.activityLabel, 'Tujuan tercapai');

          for (var i = 0; i < ucsTrace.steps.length; i++) {
            final step = ucsTrace.steps[i];
            expect(step.number, i + 1);
            expect(step.nodeId, ucsRoute.path[i]);
            expect(step.nodeName, isNotEmpty);
            expect(step.nodeName, isNot(step.nodeId));
            // UCS priority F(n) = g(n), no heuristic used.
            expect(step.hValue, isNull);
            expect(step.fValue, closeTo(step.gValue, 1e-12));
            if (i > 0) {
              expect(
                step.gValue,
                closeTo(step.parentCost + step.edgeCost, 1e-12),
              );
              expect(step.gFormulaText, isNotEmpty);
            }
          }

          expect(ucsTrace.steps.last.gValue, closeTo(ucsRoute.totalCost, 1e-9));
          expect(ucsTrace.totalDistanceKm, closeTo(ucsRoute.distanceKm, 1e-9));
          expect(
            ucsTrace.totalTimeMinutes,
            closeTo(ucsRoute.timeMinutes, 1e-9),
          );
          expect(ucsTrace.totalFareGeneralIdr, ucsRoute.fareGeneralIdr);
          expect(ucsTrace.totalFareStudentIdr, ucsRoute.fareStudentIdr);
          expect(ucsTrace.transferCount, ucsRoute.transferCount);
          expect(ucsTrace.expandedNodes, ucsRoute.expandedNodes);

          // Greedy priority F(n) = h(n), verified against production TransportHeuristic.
          final goalId = greedyRoute.path.last;
          for (var i = 0; i < greedyTrace.steps.length; i++) {
            final step = greedyTrace.steps[i];
            final expectedH = heuristic.estimate(
              step.nodeId,
              goalId,
              objective,
            );
            expect(step.hValue, closeTo(expectedH, 1e-12));
            expect(step.fValue, closeTo(expectedH, 1e-12));
            expect(step.heuristicDetail, isNotNull);
            expect(step.heuristicDetail!.value, closeTo(expectedH, 1e-12));
            expect(step.heuristicDetail!.formulaLines(), isNotEmpty);
          }

          // Final step h(n) == 0.
          expect(greedyTrace.steps.last.hValue, 0.0);
          expect(greedyTrace.steps.last.fValue, 0.0);
          expect(
            greedyTrace.steps.last.gValue,
            closeTo(greedyRoute.totalCost, 1e-9),
          );

          // Boarding & alighting under distance objective say "Tidak menambah jarak".
          if (objective == OptimizationObjective.distance) {
            final boardingSteps = ucsTrace.steps.where(
              (s) => s.edgeType == 'boarding' || s.edgeType == 'alighting',
            );
            expect(boardingSteps, isNotEmpty);
            for (final step in boardingSteps) {
              expect(step.hasNoDistanceImpact, isTrue);
              expect(step.gFormulaText, contains('Tidak menambah jarak'));
              expect(step.gFormulaText, isNot(contains('0,0000 km')));
            }
          }

          // Print sample tables for distance and time on N065 -> N043.
          if (objective == OptimizationObjective.distance ||
              objective == OptimizationObjective.time) {
            final label = objective.name.toUpperCase();
            // ignore: avoid_print
            print('\n=== SAMPLE UCS (N065 -> N043, S00, $label) ===');
            for (final s in ucsTrace.steps) {
              // ignore: avoid_print
              print(
                '${s.number} | ${s.nodeName} | ${s.activityLabel} | '
                'g: ${s.gFormulaText} | F: ${formatIndoNumber(s.fValue)}',
              );
            }
            // ignore: avoid_print
            print('\n=== SAMPLE GREEDY (N065 -> N043, S00, $label) ===');
            for (final s in greedyTrace.steps) {
              // ignore: avoid_print
              print(
                '${s.number} | ${s.nodeName} | ${s.activityLabel} | '
                'g: ${s.gFormulaText} | h: ${formatIndoNumber(s.hValue!)} | '
                'F: ${formatIndoNumber(s.fValue)}',
              );
            }
            if (objective == OptimizationObjective.distance) {
              // ignore: avoid_print
              print('\n=== SAMPLE HAVERSINE (N065 -> N043, START) ===');
              for (final line
                  in greedyTrace.steps.first.heuristicDetail!.formulaLines()) {
                // ignore: avoid_print
                print(line);
              }
            }
          }
        }
      },
    );

    test('02 - Transfer route and dynamic traffic S00-S05 consistency', () {
      // Find a deterministic transfer OD that remains reachable across S00-S05.
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      String? transferOrigin;
      String? transferDest;
      for (var i = 0; i < covered.length && transferOrigin == null; i++) {
        for (var j = 0; j < covered.length && transferOrigin == null; j++) {
          if (i == j) continue;
          final o = covered[i];
          final d = covered[j];
          final p05 = dynamicTraffic.createPlan(
            originId: o,
            destinationId: d,
            objective: OptimizationObjective.time,
            scenarioId: 'S05',
          );
          final u05 = ucs.search(
            originId: o,
            destinationId: d,
            objective: OptimizationObjective.time,
            trafficPlan: p05,
          );
          final g05 = greedy.search(
            originId: o,
            destinationId: d,
            objective: OptimizationObjective.time,
            trafficPlan: p05,
          );
          if (u05.found && g05.found && u05.transferCount > 0) {
            transferOrigin = o;
            transferDest = d;
          }
        }
      }
      expect(transferOrigin, isNotNull);
      expect(transferDest, isNotNull);

      for (final scenarioId in ['S00', 'S01', 'S02', 'S03', 'S04', 'S05']) {
        final plan = dynamicTraffic.createPlan(
          originId: transferOrigin!,
          destinationId: transferDest!,
          objective: OptimizationObjective.time,
          scenarioId: scenarioId,
        );
        final ucsRoute = ucs.search(
          originId: transferOrigin,
          destinationId: transferDest,
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );
        final greedyRoute = greedy.search(
          originId: transferOrigin,
          destinationId: transferDest,
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );

        expect(ucsRoute.found, isTrue);
        expect(greedyRoute.found, isTrue);

        final ucsTrace = CalculationTraceBuilder.build(
          route: ucsRoute,
          repository: graph,
          trafficPlan: plan,
        );
        final greedyTrace = CalculationTraceBuilder.build(
          route: greedyRoute,
          repository: graph,
          trafficPlan: plan,
        );

        expect(ucsTrace.scenarioName, plan.scenario.name);
        expect(ucsTrace.transferCount, ucsRoute.transferCount);
        expect(ucsTrace.steps.last.gValue, closeTo(ucsRoute.timeMinutes, 1e-6));
        expect(
          greedyTrace.steps.last.gValue,
          closeTo(greedyRoute.timeMinutes, 1e-6),
        );

        // Verify distinct nodes with same place name are never merged.
        expect(ucsTrace.steps.length, ucsRoute.path.length);
        expect(
          ucsTrace.steps.map((s) => s.nodeId).toList(),
          equals(ucsRoute.path),
        );
      }

      // Unreachable closure produces an empty trace cleanly.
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
      final blockedTrace = CalculationTraceBuilder.build(
        route: blockedRoute,
        repository: graph,
        trafficPlan: blockedPlan,
      );
      expect(blockedTrace.steps, isEmpty);
      expect(blockedTrace.finalPathNodeCount, 0);
    });

    test(
      '03 - UI number formatting uses max 2 decimals with Indonesian comma',
      () {
        expect(formatIndoNumber(5.2458), '5,25');
        expect(formatIndoNumber(40.5663), '40,57');
        expect(formatIndoNumber(1.0791), '1,08');
        expect(formatIndoNumber(9.4010), '9,40');
        expect(formatIndoNumber(-0.0001), '0,00');
        expect(formatIndoNumber(0.3446, decimals: 4), '0,3446');
        expect(formatIndoRupiah(5000), 'Rp5.000');
        expect(formatIndoRupiah(15000), 'Rp15.000');
      },
    );
  });

  group('14G.40A - Widget rendering, interaction, and responsiveness', () {
    testWidgets(
      '04 - UCS/Greedy tables, Haversine detail, comparison, and Yen table',
      (tester) async {
        final controller = RouteSearchController(
          assetDirectory: 'assets/data_v1_2_0',
        );
        addTearDown(controller.dispose);
        await tester.runAsync(() => controller.initialize());

        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setObjective(OptimizationObjective.distance);
        controller.setScenario('S03');
        await tester.runAsync(() => controller.search());

        final ucsTrace = CalculationTraceBuilder.build(
          route: controller.ucsResult!,
          repository: controller.repository!,
          passengerType: controller.passengerType,
          trafficPlan: controller.dynamicTrafficPlan,
        );
        final greedyTrace = CalculationTraceBuilder.build(
          route: controller.greedyResult!,
          repository: controller.repository!,
          passengerType: controller.passengerType,
          trafficPlan: controller.dynamicTrafficPlan,
        );

        for (final size in const [
          Size(1400, 900),
          Size(950, 800),
          Size(390, 844),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      AlgorithmCalculationPanel(trace: ucsTrace),
                      AlgorithmCalculationPanel(trace: greedyTrace),
                      AlgorithmComparisonSummaryCard(
                        ucsTrace: ucsTrace,
                        greedyTrace: greedyTrace,
                      ),
                      AlternativeRoutesPanel(controller: controller),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('calc_table_ucs')), findsOneWidget);
          expect(find.byKey(const Key('calc_table_greedy')), findsOneWidget);
          expect(
            find.byKey(const Key('algorithm_comparison_summary')),
            findsOneWidget,
          );
          // Verify zero horizontal scrolling in calculation and comparison tables.
          final horizontalScrolls = tester
              .widgetList<SingleChildScrollView>(
                find.byType(SingleChildScrollView),
              )
              .where((w) => w.scrollDirection == Axis.horizontal);
          expect(horizontalScrolls, isEmpty);
        }

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Verify Greedy Haversine detail opens on tap without re-running algorithm.
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    AlgorithmCalculationPanel(trace: greedyTrace),
                    AlternativeRoutesPanel(controller: controller),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstGreedyNode = find.text('Pasar Induk Rau').first;
        await tester.ensureVisible(firstGreedyNode);
        await tester.tap(firstGreedyNode);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('calc_detail_greedy_1')), findsOneWidget);
        expect(find.textContaining('6371,0088 km'), findsOneWidget);
        expect(find.textContaining('atan2'), findsOneWidget);

        // Verify Yen table stays separate and works on demand.
        expect(controller.yenAnalysisRunCount, 0);
        final analyzeBtn = find.byKey(const Key('analyze_alternatives_button'));
        await tester.ensureVisible(analyzeBtn);
        await tester.tap(analyzeBtn);
        await tester.pumpAndSettle();

        expect(controller.yenAnalysisRunCount, 1);
        expect(find.byKey(const Key('yen_alternatives_table')), findsOneWidget);
      },
    );

    test('05 - Audit map geometry, RouteResult, ReroutingEvaluation, and calculation table consistency', () async {
      final geometryService = await RouteGeometryService.load(graph);
      final resolver = geometryService.resolver!;
      final traffic = TrafficEngine(graph);

      // Verify dataset-wide edge weight identity: costDistance == distanceKm, costFare == fareGeneralIdr.
      var maxDistDiff = 0.0;
      var maxFareDiff = 0;
      var edgesWithConnectors = 0;
      for (final edge in graph.edges.values) {
        final dDiff = (edge.costDistance - edge.distanceKm).abs();
        if (dDiff > maxDistDiff) maxDistDiff = dDiff;
        final fDiff = (edge.costFare.round() - edge.fareGeneralIdr).abs();
        if (fDiff > maxFareDiff) maxFareDiff = fDiff;
        final geo = resolver.requireGeometryForEdgeId(edge.id);
        if (geo.connectorDistanceM > 0) edgesWithConnectors++;
      }
      // ignore: avoid_print
      print(
        '\n=== EDGE WEIGHT AUDIT (4,634 edges) ===\n'
        'max |costDistance - distanceKm| = $maxDistDiff\n'
        'max |costFare - fareGeneralIdr| = $maxFareDiff\n'
        'edges with connectorDistanceM > 0 = $edgesWithConnectors',
      );
      expect(maxDistDiff, lessThan(1e-9));
      expect(maxFareDiff, 0);

      // Find a transfer OD reachable across S00-S05.
      final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
      String? transferO;
      String? transferD;
      for (var i = 0; i < covered.length && transferO == null; i++) {
        for (var j = 0; j < covered.length && transferO == null; j++) {
          if (i == j) continue;
          final p05 = dynamicTraffic.createPlan(
            originId: covered[i],
            destinationId: covered[j],
            objective: OptimizationObjective.time,
            scenarioId: 'S05',
          );
          final r05 = ucs.search(
            originId: covered[i],
            destinationId: covered[j],
            objective: OptimizationObjective.time,
            trafficPlan: p05,
          );
          if (r05.found && r05.transferCount > 0) {
            transferO = covered[i];
            transferD = covered[j];
          }
        }
      }
      expect(transferO, isNotNull);
      expect(transferD, isNotNull);

      // Test multiple routes: N065->N043 (normal/traffic) and transfer OD (S00-S05).
      final testPairs = <(String, String, List<String>)>[
        ('N065', 'N043', ['S00', 'S01', 'S02', 'S03', 'S04']),
        (transferO!, transferD!, ['S00', 'S01', 'S02', 'S03', 'S04', 'S05']),
      ];

      final controller = RouteSearchController(
        assetDirectory: 'assets/data_v1_2_0',
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // ignore: avoid_print
      print('\n=== MAP VS TABLE AUDIT ===');
      for (final pair in testPairs) {
        final originId = pair.$1;
        final destId = pair.$2;
        for (final objective in OptimizationObjective.values) {
          for (final scenarioId in pair.$3) {
            controller.setOrigin(originId);
            controller.setDestination(destId);
            controller.setObjective(objective);
            controller.setScenario(scenarioId);
            await controller.search();

            final plan = controller.dynamicTrafficPlan!;
            for (final entry in [
              (controller.ucsResult!, controller.ucsRerouting!),
              (controller.greedyResult!, controller.greedyRerouting!),
            ]) {
              final route = entry.$1;
              final eval = entry.$2;
              expect(route.found, isTrue);

              final trace = CalculationTraceBuilder.build(
                route: route,
                repository: graph,
                passengerType: controller.passengerType,
                trafficPlan: plan,
              );

              // Recompute directly from base graph + TrafficEngine.adjustEdge.
              var manualDist = 0.0;
              var manualTime = 0.0;
              var manualNetDist = 0.0;
              var manualConnDist = 0.0;
              var manualGeoDist = 0.0;
              var manualCandDist = 0.0;
              for (final edge in route.edges) {
                final base = graph.getEdge(edge.id)!;
                final adj = traffic.adjustEdge(base, trafficPlan: plan)!;
                manualDist += adj.distanceKm;
                manualTime += adj.costTime;
                final geo = resolver.requireGeometryForEdgeId(edge.id);
                manualNetDist += geo.networkDistanceKm;
                manualConnDist += geo.connectorDistanceM / 1000;
                manualGeoDist += geo.geometryDistanceM / 1000;
                manualCandDist += geo.candidateDistanceM / 1000;
              }

              // Exact agreement between RouteResult, CalculationTrace, ReroutingEvaluation, and manual sum.
              expect(trace.totalDistanceKm, closeTo(route.distanceKm, 1e-9));
              expect(route.distanceKm, closeTo(manualDist, 1e-9));
              expect(route.distanceKm, closeTo(manualCandDist, 1e-6));
              expect(trace.totalTimeMinutes, closeTo(route.timeMinutes, 1e-9));
              expect(route.timeMinutes, closeTo(manualTime, 1e-9));
              expect(
                eval.actualTimeMinutes,
                closeTo(trace.totalTimeMinutes, 1e-9),
              );
              expect(trace.steps.last.gValue, closeTo(route.totalCost, 1e-9));
              expect(
                trace.totalFareGeneralIdr,
                route.boardingCount * graph.config.fareGeneralIdr,
              );
              expect(
                trace.totalFareStudentIdr,
                route.boardingCount * graph.config.fareStudentIdr,
              );

              // Verify routeSegments distance vs RouteResult distance difference is strictly connector distance.
              final segDistSum = geometryService
                  .routeSegments(route)
                  .fold<double>(0, (s, seg) => s + seg.distanceKm);
              final connSegDistSum = geometryService
                  .connectorSegments(route)
                  .fold<double>(0, (s, seg) => s + seg.distanceKm);
              expect(segDistSum, closeTo(manualNetDist, 1e-9));
              expect(
                manualNetDist + manualConnDist,
                closeTo(manualGeoDist, 1e-6),
              );

              if (route.algorithm == 'UCS' &&
                  (scenarioId == 'S00' ||
                      scenarioId == 'S03' ||
                      scenarioId == 'S05')) {
                // ignore: avoid_print
                print(
                  '$originId->$destId | ${objective.name} | $scenarioId | '
                  'Route=${route.distanceKm.toStringAsFixed(6)}km | '
                  'Table=${trace.totalDistanceKm.toStringAsFixed(6)}km | '
                  'NetSeg=${segDistSum.toStringAsFixed(6)}km | '
                  'Conn=${manualConnDist.toStringAsFixed(6)}km | '
                  'ConnHaversine=${connSegDistSum.toStringAsFixed(6)}km | '
                  'Geo=${manualGeoDist.toStringAsFixed(6)}km | '
                  'Cand=${manualCandDist.toStringAsFixed(6)}km | '
                  'Time=${route.timeMinutes.toStringAsFixed(6)}m | '
                  'MapTime=${eval.actualTimeMinutes!.toStringAsFixed(6)}m | '
                  'g(last)=${trace.steps.last.gValue.toStringAsFixed(6)}',
                );
              }
            }
          }
        }
      }
    });

    testWidgets(
      '06 - Desktop keeps calculation tables inside right sidebar, responsive on tablet/mobile',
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

        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SeraMoveScreen())),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 800));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final state = tester.state(find.byType(SeraMoveScreen)) as dynamic;
        final controller = state.controller as RouteSearchController;
        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setObjective(OptimizationObjective.distance);
        controller.setScenario('S03');
        await tester.runAsync(() => controller.search());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        final mapRect = tester.getRect(find.byType(TransportMapView));
        final ucsCalcRect = tester.getRect(
          find.byKey(const Key('calculation_panel_ucs')),
        );
        final greedyCalcRect = tester.getRect(
          find.byKey(const Key('calculation_panel_greedy')),
        );
        final compRect = tester.getRect(
          find.byKey(const Key('algorithm_comparison_summary')),
        );
        final altRect = tester.getRect(find.byType(AlternativeRoutesPanel));

        // All calculation panels & Yen panel MUST sit inside the right sidebar (to the right of the map, narrow width).
        for (final rect in [ucsCalcRect, greedyCalcRect, compRect, altRect]) {
          expect(
            rect.left,
            greaterThanOrEqualTo(mapRect.right),
            reason: 'Panel $rect must be to the right of map $mapRect',
          );
          expect(
            rect.width,
            lessThanOrEqualTo(370),
            reason: 'Panel $rect must stay constrained to right sidebar width',
          );
        }

        // Verify map rerouting card displays the same actual time as the calculation table (Indonesian 2-decimal format).
        expect(
          find.textContaining(
            '${formatIndoNumber(controller.ucsResult!.timeMinutes)} menit',
          ),
          findsWidgets,
        );

        // Verify zero horizontal scrolling in SeraMoveScreen tables on desktop.
        expect(
          tester
              .widgetList<SingleChildScrollView>(
                find.byType(SingleChildScrollView),
              )
              .where((w) => w.scrollDirection == Axis.horizontal),
          isEmpty,
        );

        // Tablet 950x800 and mobile 390x844 render cleanly with no overflow.
        for (final size in const [Size(950, 800), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('calculation_panel_ucs')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('calculation_panel_greedy')),
            findsOneWidget,
          );
          expect(find.byType(AlternativeRoutesPanel), findsOneWidget);
        }
      },
    );
  });
}
