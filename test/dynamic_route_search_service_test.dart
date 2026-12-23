import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/rerouting_evaluation.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/dynamic_route_search_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicRouteSearchService service;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    service = await DynamicRouteSearchService.load(graph);
  });

  group('DynamicRouteSearchService and ReroutingEvaluation', () {
    test('normal scenario produces no false rerouting', () {
      final outcome = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );

      expect(outcome.plan.isNormal, isTrue);
      expect(outcome.plan.affectedEdgeCount, 0);

      final ucs = outcome.ucs!;
      final greedy = outcome.greedy!;

      expect(ucs.found, isTrue);
      expect(ucs.normalTimeMinutes, closeTo(16.766898, 0.000001));
      expect(ucs.actualTimeMinutes, closeTo(16.766898, 0.000001));
      expect(ucs.normalPathBlocked, isFalse);
      expect(ucs.rerouted, isFalse);
      expect(ucs.timeSavedMinutes, closeTo(0.0, 1e-9));
      expect(ucs.trafficDelayMinutes, closeTo(0.0, 1e-9));
      expect(ucs.distanceChangeKm, closeTo(0.0, 1e-9));
      expect(ucs.fareChangeGeneral, 0);
      expect(ucs.fareChangeStudent, 0);
      expect(ucs.status, 'ROUTE_UNCHANGED');

      expect(greedy.found, isTrue);
      expect(greedy.normalPathBlocked, isFalse);
      expect(greedy.rerouted, isFalse);
      expect(greedy.timeSavedMinutes, closeTo(0.0, 1e-9));
      expect(greedy.trafficDelayMinutes, closeTo(0.0, 1e-9));
      expect(greedy.status, 'ROUTE_UNCHANGED');

      final json = ucs.toJson();
      expect(json['status'], 'ROUTE_UNCHANGED');
      expect(json['rerouted'], isFalse);
      expect(json['normal_path_blocked'], isFalse);
      expect(json['algorithm'], 'UCS');
    });

    test('algorithm mode does not alter selected congestion segments', () {
      final compareOutcome = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
        runUcs: true,
        runGreedy: true,
      );
      final ucsOnly = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
        runUcs: true,
        runGreedy: false,
      );
      final greedyOnly = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
        runUcs: false,
        runGreedy: true,
      );

      expect(
        ucsOnly.plan.selectedGeometryIds,
        compareOutcome.plan.selectedGeometryIds,
      );
      expect(
        greedyOnly.plan.selectedGeometryIds,
        compareOutcome.plan.selectedGeometryIds,
      );
      expect(
        ucsOnly.plan.affectedEdgeRatios,
        compareOutcome.plan.affectedEdgeRatios,
      );
      expect(
        greedyOnly.plan.affectedEdgeRatios,
        compareOutcome.plan.affectedEdgeRatios,
      );
      expect(ucsOnly.greedy, isNull);
      expect(greedyOnly.ucs, isNull);
    });

    test('different OD pairs select different congestion corridors', () {
      final refA = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
        includeAlternatives: false,
      );

      final otherRef = service.trafficRepository.odReferences.values.firstWhere(
        (ref) =>
            ref.objective == OptimizationObjective.time &&
            ref.corridorKey !=
                service.trafficRepository
                    .getReference(
                      originId: 'N065',
                      destinationId: 'N043',
                      objective: OptimizationObjective.time,
                    )!
                    .corridorKey,
      );

      final refB = service.search(
        originId: otherRef.originId,
        destinationId: otherRef.destinationId,
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
        includeAlternatives: false,
      );

      expect(
        refB.plan.selectedGeometryIds.toSet(),
        isNot(equals(refA.plan.selectedGeometryIds.toSet())),
      );
    });

    test('Greedy uses its own normal baseline instead of UCS baseline', () {
      final differentBaselineOd = service.trafficRepository.odReferences.values
          .firstWhere((ref) {
            if (ref.objective != OptimizationObjective.time) {
              return false;
            }
            final testOutcome = service.search(
              originId: ref.originId,
              destinationId: ref.destinationId,
              objective: OptimizationObjective.time,
              scenarioId: 'S00',
              includeAlternatives: false,
            );
            final ucsIds = testOutcome.ucs!.normalResult.edges
                .map((e) => e.id)
                .toList();
            final greedyIds = testOutcome.greedy!.normalResult.edges
                .map((e) => e.id)
                .toList();
            return ucsIds.join('|') != greedyIds.join('|');
          });

      final outcome = service.search(
        originId: differentBaselineOd.originId,
        destinationId: differentBaselineOd.destinationId,
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
        includeAlternatives: false,
      );

      expect(outcome.greedy!.normalResult.algorithm, 'Greedy');
      expect(outcome.ucs!.normalResult.algorithm, 'UCS');
      expect(outcome.greedy!.rerouted, isFalse);
      expect(outcome.greedy!.status, 'ROUTE_UNCHANGED');
      expect(
        outcome.greedy!.normalResult.edges.map((e) => e.id).toList(),
        isNot(
          equals(outcome.ucs!.normalResult.edges.map((e) => e.id).toList()),
        ),
      );
    });

    test('Unreachable reference closure retains correct evaluation', () {
      final outcome = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      expect(outcome.plan.isClosure, isTrue);
      expect(outcome.plan.selectedGeometryIds.toSet(), {
        'TR000616',
        'TR000617',
      });

      final ucs = outcome.ucs!;
      expect(ucs.normalResult.found, isTrue);
      expect(ucs.found, isFalse);
      expect(ucs.normalPathBlocked, isTrue);
      expect(ucs.normalTimeMinutes, closeTo(16.766898, 1e-6));
      expect(ucs.actualTimeMinutes, isNull);
      expect(ucs.timeWithoutRerouting, isNull);
      expect(ucs.timeSavedMinutes, isNull);
      expect(ucs.timeSavedPercent, isNull);
      expect(ucs.trafficDelayMinutes, isNull);
      expect(ucs.status, 'ROUTE_UNAVAILABLE');
      expect(ucs.rerouted, isNull);
      expect(ucs.actualResult.edges, isEmpty);
      expect(outcome.greedy!.found, isFalse);
      expect(outcome.alternatives, isEmpty);
      expect(outcome.plan.affectedEdgeCount, greaterThan(0));
    });

    test('Reachable closure has valid alternative and undefined savings', () {
      final outcome = service.search(
        originId: 'N002',
        destinationId: 'N004',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      expect(outcome.plan.isClosure, isTrue);
      expect(outcome.plan.selectedGeometryIds, isNotEmpty);

      final ucs = outcome.ucs!;
      expect(ucs.found, isTrue);
      expect(ucs.actualTimeMinutes, closeTo(15.231399, 1e-6));
      expect(ucs.normalPathBlocked, isTrue);
      expect(ucs.timeWithoutRerouting, isNull);
      expect(ucs.timeSavedMinutes, isNull);
      expect(ucs.timeSavedPercent, isNull);
      expect(ucs.status, 'CLOSURE_ALTERNATIVE_FOUND');
      expect(ucs.rerouted, isTrue);

      for (final edge in ucs.actualResult.edges) {
        expect(outcome.plan.closesEdge(edge.id), isFalse);
      }

      expect(outcome.alternatives, isNotEmpty);
      expect(
        outcome.alternatives.first.totalCost,
        closeTo(ucs.actualResult.totalCost, 1e-6),
      );
      for (final route in outcome.alternatives) {
        for (final edge in route.edges) {
          expect(outcome.plan.closesEdge(edge.id), isFalse);
        }
      }
    });

    test('ReroutingEvaluation handles unavailable closure route correctly', () {
      final normalOutcome = service.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
        includeAlternatives: false,
      );

      final unavailable = RouteResult(
        algorithm: 'UCS',
        objective: OptimizationObjective.time,
        originId: 'N065',
        destinationId: 'N043',
        found: false,
        path: const [],
        edges: const [],
        totalCost: double.infinity,
        expandedNodes: 10,
        executionTimeMs: 1.0,
        failureReason: 'ROUTE_NOT_FOUND',
      );

      final eval = ReroutingEvaluation(
        normalResult: normalOutcome.ucs!.normalResult,
        actualResult: unavailable,
        timeWithoutRerouting: 20.0,
        normalPathBlocked: true,
      );

      expect(eval.found, isFalse);
      expect(eval.status, 'ROUTE_UNAVAILABLE');
      expect(eval.rerouted, isNull);
      expect(eval.timeWithoutRerouting, isNull);
      expect(eval.timeSavedMinutes, isNull);
      expect(eval.timeSavedPercent, isNull);
      expect(eval.trafficDelayMinutes, isNull);
      expect(eval.distanceChangeKm, isNull);
      expect(eval.fareChangeGeneral, isNull);
      expect(eval.fareChangeStudent, isNull);

      final json = eval.toJson();
      expect(json['status'], 'ROUTE_UNAVAILABLE');
      expect(json['rerouted'], isNull);
      expect(json['time_saved_minutes'], isNull);
      expect(json['time_without_rerouting'], isNull);
    });
  });

  group('RouteSearchController v1.2.0 and legacy compatibility', () {
    test(
      'controller initializes dynamic traffic and computes Pareto for v1.2.0',
      () async {
        final controller = RouteSearchController(
          assetDirectory: 'assets/data_v1_2_0',
        );
        addTearDown(controller.dispose);

        await controller.initialize();

        expect(controller.isReady, isTrue);
        expect(controller.usesDynamicTraffic, isTrue);
        expect(controller.error, isNull);

        controller.setOrigin('N065');
        controller.setDestination('N043');
        controller.setScenario('S03');

        await controller.search();

        expect(controller.error, isNull);
        expect(controller.dynamicTrafficPlan, isNotNull);
        expect(controller.affectedTrafficGeometryIds, isNotEmpty);
        expect(controller.affectedTrafficRouteIds, isNotEmpty);
        expect(controller.affectedTrafficEdgeCount, greaterThanOrEqualTo(4));
        expect(controller.ucsRerouting, isNotNull);
        expect(controller.greedyRerouting, isNotNull);
        expect(controller.alternatives, isEmpty);
        expect(controller.yenAnalysisRunCount, 0);

        await controller.analyzeAlternatives();

        expect(controller.alternatives, isNotEmpty);
        expect(controller.paretoResult, isNotNull);
        expect(controller.recommendedRoutes, isNotEmpty);
        expect(
          controller.alternatives.first.totalCost,
          closeTo(controller.ucsResult!.totalCost, 1e-6),
        );
      },
    );

    test('controller clears stale traffic plan on input changes', () async {
      final controller = RouteSearchController(
        assetDirectory: 'assets/data_v1_2_0',
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      controller.setOrigin('N065');
      controller.setDestination('N043');
      controller.setScenario('S03');
      await controller.search();

      expect(controller.dynamicTrafficPlan, isNotNull);
      expect(controller.affectedTrafficEdgeCount, greaterThan(0));

      controller.setScenario('S05');
      expect(controller.dynamicTrafficPlan, isNull);
      expect(controller.ucsRerouting, isNull);
      expect(controller.greedyRerouting, isNull);
      expect(controller.affectedTrafficGeometryIds, isEmpty);
      expect(controller.affectedTrafficRouteIds, isEmpty);
      expect(controller.affectedTrafficEdgeCount, 0);

      await controller.search();
      expect(controller.dynamicTrafficPlan, isNotNull);
      controller.setPassengerType(PassengerType.student);
      expect(controller.dynamicTrafficPlan, isNotNull);
      expect(controller.ucsResult, isNotNull);

      controller.setMode(SearchMode.ucs);
      expect(controller.dynamicTrafficPlan, isNull);
      expect(controller.ucsRerouting, isNull);
    });

    test(
      'controller keeps legacy v1.0.0 and v1.1.0 behavior unchanged',
      () async {
        final v100 = RouteSearchController();
        final v110 = RouteSearchController(
          assetDirectory: 'assets/data_v1_1_0',
        );
        addTearDown(v100.dispose);
        addTearDown(v110.dispose);

        await v100.initialize();
        await v110.initialize();

        expect(v100.usesDynamicTraffic, isFalse);
        expect(v100.dynamicTrafficPlan, isNull);
        expect(v110.usesDynamicTraffic, isFalse);
        expect(v110.dynamicTrafficPlan, isNull);

        v100.setOrigin('N065');
        v100.setDestination('N043');
        await v100.search();
        expect(v100.ucsResult!.timeMinutes, closeTo(11.4894, 0.0001));
        expect(v100.alternatives, isEmpty);
        await v100.analyzeAlternatives();
        expect(v100.recommendedRoutes.first.routeIds, ['03']);

        v110.setOrigin('N065');
        v110.setDestination('N043');
        await v110.search();
        expect(v110.ucsResult!.timeMinutes, closeTo(16.766898, 0.000001));
        expect(v110.alternatives, isEmpty);
        await v110.analyzeAlternatives();
        expect(v110.recommendedRoutes, isNotEmpty);
      },
    );
  });
}
