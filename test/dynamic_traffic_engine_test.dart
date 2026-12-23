import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/models/dynamic_traffic_plan.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository dynamicTraffic;
  late TrafficEngine trafficEngine;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    trafficEngine = TrafficEngine(graph);
  });

  group('DynamicTrafficEngine adjustEdge and outgoingEdges', () {
    test('normal plan does not modify any edge', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );

      for (final edge in graph.edges.values) {
        final adjusted = trafficEngine.adjustEdge(edge, trafficPlan: plan);
        expect(adjusted, isNotNull);
        expect(adjusted!.id, edge.id);
        expect(adjusted.costTime, edge.costTime);
        expect(adjusted.costDistance, edge.costDistance);
        expect(adjusted.costFare, edge.costFare);
        expect(adjusted.congestionFactor, edge.congestionFactor);
      }
    });

    test('normal dynamic plan ignores static traffic scenario', () {
      final normalPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );
      final staticClosure = graph.getScenario('S05')!;
      final staticHeavy = graph.getScenario('S03')!;

      for (final id in ['TR000616', 'FIRST_TR000616', 'TR000617']) {
        final edge = graph.getEdge(id)!;

        final underClosure = trafficEngine.adjustEdge(
          edge,
          scenario: staticClosure,
          trafficPlan: normalPlan,
        );
        expect(underClosure, isNotNull);
        expect(underClosure!.costTime, edge.costTime);
        expect(underClosure.congestionFactor, edge.congestionFactor);

        final underHeavy = trafficEngine.adjustEdge(
          edge,
          scenario: staticHeavy,
          trafficPlan: normalPlan,
        );
        expect(underHeavy, isNotNull);
        expect(underHeavy!.costTime, edge.costTime);
      }
    });

    test('dynamic plan takes priority over static scenario', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      );
      final staticClosure = graph.getScenario('S05')!;
      final edge = graph.getEdge('TR000616')!;

      final adjusted = trafficEngine.adjustEdge(
        edge,
        scenario: staticClosure,
        trafficPlan: plan,
      );

      expect(adjusted, isNotNull);
      expect(adjusted!.costTime, closeTo(edge.normalTimeMinutes * 2.0, 1e-9));
      expect(adjusted.congestionFactor, closeTo(2.0, 1e-9));
    });

    test('partial congestion uses proportional weighting formula', () {
      final reference = dynamicTraffic.odReferences.values.firstWhere(
        (ref) => dynamicTraffic.corridors[ref.corridorKey]!.affectedGeometries
            .any((g) => g.affectedRatio < 1.0),
      );

      final plan = dynamicTraffic.createPlan(
        originId: reference.originId,
        destinationId: reference.destinationId,
        objective: reference.objective,
        scenarioId: 'S03',
      );

      final partial = plan.affectedGeometries.firstWhere(
        (g) => g.affectedRatio < 1.0,
      );
      final edgeA = graph.getEdge(partial.stateEdgeIds[0])!;
      final edgeB = graph.getEdge(partial.stateEdgeIds[1])!;

      final adjustedA = trafficEngine.adjustEdge(edgeA, trafficPlan: plan)!;
      final adjustedB = trafficEngine.adjustEdge(edgeB, trafficPlan: plan)!;

      final expectedFactor =
          1 + partial.affectedRatio * (plan.scenario.factor - 1);
      expect(adjustedA.congestionFactor, closeTo(expectedFactor, 1e-9));
      expect(adjustedB.congestionFactor, closeTo(expectedFactor, 1e-9));
      expect(
        adjustedA.costTime,
        closeTo(edgeA.normalTimeMinutes * expectedFactor, 1e-9),
      );
      expect(
        adjustedB.costTime,
        closeTo(edgeB.normalTimeMinutes * expectedFactor, 1e-9),
      );
    });

    test('heavy traffic doubles time for edges with affectedRatio = 1', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      );

      for (final id in [
        'TR000616',
        'FIRST_TR000616',
        'TR000617',
        'FIRST_TR000617',
      ]) {
        final edge = graph.getEdge(id)!;
        final adjusted = trafficEngine.adjustEdge(edge, trafficPlan: plan)!;
        expect(adjusted.costTime, closeTo(edge.normalTimeMinutes * 2.0, 1e-9));
        expect(adjusted.congestionFactor, closeTo(2.0, 1e-9));
      }
    });

    test('distance, fare, and state-expanded metadata are preserved', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S04',
      );

      final base = graph.getEdge('FIRST_TR000616')!;
      final adjusted = trafficEngine.adjustEdge(base, trafficPlan: plan)!;

      expect(adjusted.id, base.id);
      expect(adjusted.sourceNodeId, base.sourceNodeId);
      expect(adjusted.targetNodeId, base.targetNodeId);
      expect(adjusted.edgeType, base.edgeType);
      expect(adjusted.routeId, base.routeId);
      expect(adjusted.direction, base.direction);
      expect(adjusted.distanceKm, base.distanceKm);
      expect(adjusted.normalTimeMinutes, base.normalTimeMinutes);
      expect(adjusted.fareGeneralIdr, base.fareGeneralIdr);
      expect(adjusted.fareStudentIdr, base.fareStudentIdr);
      expect(adjusted.boardingCount, base.boardingCount);
      expect(adjusted.costDistance, base.costDistance);
      expect(adjusted.costFare, base.costFare);
      expect(adjusted.sourceEdgeId, base.sourceEdgeId);
      expect(adjusted.originalEdgeId, base.originalEdgeId);
      expect(adjusted.geometryEdgeId, base.geometryEdgeId);
      expect(adjusted.originalSourceNodeId, base.originalSourceNodeId);
      expect(adjusted.originalTargetNodeId, base.originalTargetNodeId);
      expect(adjusted.stateTransition, base.stateTransition);
      expect(adjusted.validationStatus, base.validationStatus);
    });

    test('walking edges remain unaffected by dynamic traffic and closure', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      final walkingEdges = graph.edges.values.where((edge) => !edge.isRide);
      expect(walkingEdges, isNotEmpty);

      for (final edge in walkingEdges) {
        final adjusted = trafficEngine.adjustEdge(edge, trafficPlan: plan);
        expect(adjusted, isNotNull);
        expect(adjusted!.costTime, edge.costTime);
        expect(adjusted.costDistance, edge.costDistance);
        expect(adjusted.costFare, edge.costFare);
      }
    });

    test('closure removes all affected state edges from outgoingEdges', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      expect(plan.affectedEdgeIds, containsAll(['TR000616', 'FIRST_TR000616']));
      expect(plan.affectedEdgeIds, containsAll(['TR000617', 'FIRST_TR000617']));

      for (final edgeId in plan.affectedEdgeIds) {
        final edge = graph.getEdge(edgeId)!;
        expect(trafficEngine.adjustEdge(edge, trafficPlan: plan), isNull);

        final outgoing = trafficEngine
            .outgoingEdges(edge.sourceNodeId, trafficPlan: plan)
            .map((item) => item.id)
            .toSet();
        expect(outgoing.contains(edgeId), isFalse);
      }
    });

    test('static scenario compatibility is preserved for v1.1.0', () async {
      final v110 = await GraphRepository.load(
        assetDirectory: 'assets/data_v1_1_0',
      );
      final engine = TrafficEngine(v110);
      final heavy = v110.getScenario('S03')!;
      final edge = v110.getEdge('TR000616')!;

      final adjusted = engine.adjustEdge(edge, scenario: heavy)!;
      expect(adjusted.costTime, closeTo(edge.normalTimeMinutes * 2.0, 1e-9));

      final closed = engine.adjustEdge(edge, scenario: v110.getScenario('S05'));
      expect(closed, isNull);
    });
  });

  group('UCS, Greedy, and Yen dynamic traffic integration', () {
    test('reference OD normal time matches 16.766898 and seeds', () {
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

      expect(heavyPlan.selectedGeometryIds.toSet(), {'TR000616', 'TR000617'});

      final ucs = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: normalPlan,
      );

      expect(ucs.found, isTrue);
      expect(ucs.timeMinutes, closeTo(16.766898, 0.000001));
      expect(ucs.totalCost, closeTo(16.766898, 0.000001));
    });

    test('Reference closure is unreachable according to Python', () {
      final closurePlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      final ucs = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
      );
      final greedy = GreedyEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
      );
      final yen = YenEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
        maxAlternatives: graph.config.maxAlternatives,
        maxCandidates: graph.config.maxYenCandidates,
      );

      expect(closurePlan.isClosure, isTrue);
      expect(closurePlan.affectedEdgeCount, greaterThan(0));
      expect(ucs.found, isFalse);
      expect(greedy.found, isFalse);
      expect(ucs.edges, isEmpty);
      expect(greedy.edges, isEmpty);
      expect(yen, isEmpty);
    });

    test('Reachable closure matches Python and avoids closed edges', () {
      final closurePlan = dynamicTraffic.createPlan(
        originId: 'N002',
        destinationId: 'N004',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );

      final ucs = UcsEngine(graph).search(
        originId: 'N002',
        destinationId: 'N004',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
      );
      final greedy = GreedyEngine(graph).search(
        originId: 'N002',
        destinationId: 'N004',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
      );
      final yen = YenEngine(graph).search(
        originId: 'N002',
        destinationId: 'N004',
        objective: OptimizationObjective.time,
        trafficPlan: closurePlan,
        maxAlternatives: graph.config.maxAlternatives,
        maxCandidates: graph.config.maxYenCandidates,
      );

      expect(ucs.found, isTrue);
      expect(ucs.timeMinutes, closeTo(15.231399, 1e-6));
      expect(greedy.found, isTrue);
      expect(yen, isNotEmpty);

      for (final result in [ucs, greedy, ...yen]) {
        expect(YenEngine.validJourney(result.edges), isTrue);
        for (final edge in result.edges) {
          expect(closurePlan.closesEdge(edge.id), isFalse);
        }
      }

      expect(yen.first.totalCost, closeTo(ucs.totalCost, 1e-6));
      expect(yen.first.timeMinutes, closeTo(ucs.timeMinutes, 1e-6));
    });

    test('Yen rank 1 matches UCS optimal cost under heavy congestion', () {
      final heavyPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      );

      final ucs = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: heavyPlan,
      );
      final yen = YenEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: heavyPlan,
        maxAlternatives: graph.config.maxAlternatives,
        maxCandidates: graph.config.maxYenCandidates,
      );

      expect(ucs.found, isTrue);
      expect(yen, isNotEmpty);
      expect(yen.first.totalCost, closeTo(ucs.totalCost, 1e-6));
      expect(yen.first.timeMinutes, closeTo(ucs.timeMinutes, 1e-6));

      for (final route in yen) {
        expect(YenEngine.validJourney(route.edges), isTrue);
        final recomputed = route.edges.fold<double>(
          0,
          (sum, edge) => sum + heavyPlan.adjustedTime(edge),
        );
        expect(route.totalCost, closeTo(recomputed, 1e-6));
      }
    });

    test('Greedy preserves heuristic behavior and returns valid cost', () {
      final plan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      );

      final ucs = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: plan,
      );
      final greedy = GreedyEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: plan,
      );

      expect(greedy.found, isTrue);
      expect(YenEngine.validJourney(greedy.edges), isTrue);
      expect(greedy.totalCost, greaterThanOrEqualTo(ucs.totalCost - 1e-6));
      final recomputed = greedy.edges.fold<double>(
        0,
        (sum, edge) => sum + plan.adjustedTime(edge),
      );
      expect(greedy.totalCost, closeTo(recomputed, 1e-6));
    });

    test('base graph weights remain unchanged after repeated searches', () {
      final baseline = {
        for (final edge in graph.edges.values)
          edge.id: (
            edge.costTime,
            edge.costDistance,
            edge.costFare,
            edge.congestionFactor,
          ),
      };

      for (final scenarioId in ['S00', 'S01', 'S02', 'S03', 'S04', 'S05']) {
        final plan = dynamicTraffic.createPlan(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          scenarioId: scenarioId,
        );

        UcsEngine(graph).search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );
        GreedyEngine(graph).search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );
        YenEngine(graph).search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );
      }

      for (final edge in graph.edges.values) {
        expect((
          edge.costTime,
          edge.costDistance,
          edge.costFare,
          edge.congestionFactor,
        ), baseline[edge.id]);
      }
    });

    test('closure of every ride edge for an OD yields unavailable route', () {
      final normalPlan = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );
      final origin = graph.getLocation('N065')!;
      final firstRideIds = graph
          .outgoingEdges(origin.originNodeId)
          .expand((access) => graph.outgoingEdges(access.targetNodeId))
          .expand((boarding) => graph.outgoingEdges(boarding.targetNodeId))
          .where((edge) => edge.isRide)
          .toList();

      final affectedGeometries = <TrafficAffectedGeometry>[];
      final seenGeom = <String>{};
      for (final ride in firstRideIds) {
        final geomId = ride.geometryReferenceId;
        if (!seenGeom.add(geomId)) {
          continue;
        }
        final stateIds = dynamicTraffic.geometryStateMapping[geomId]!;
        affectedGeometries.add(
          TrafficAffectedGeometry(
            geometryId: geomId,
            routeId: ride.routeId!,
            direction: ride.direction!,
            affectedRatio: 1.0,
            stateEdgeIds: stateIds,
          ),
        );
      }

      final fullBlockPlan = DynamicTrafficPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: dynamicTraffic.scenarios['S05']!,
        selectedGeometryIds: const [],
        affectedGeometries: affectedGeometries,
      );

      expect(normalPlan.isNormal, isTrue);

      final ucs = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: fullBlockPlan,
      );
      final greedy = GreedyEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: fullBlockPlan,
      );
      final yen = YenEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: fullBlockPlan,
      );

      expect(ucs.found, isFalse);
      expect(ucs.failureReason, 'ROUTE_NOT_FOUND');
      expect(greedy.found, isFalse);
      expect(greedy.failureReason, 'ROUTE_NOT_FOUND');
      expect(yen, isEmpty);
    });
  });
}
