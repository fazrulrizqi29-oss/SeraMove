import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository traffic;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');

    traffic = await DynamicTrafficRepository.load(graphRepository: graph);
  });

  test('loads dataset v1.2.0', () {
    expect(traffic.datasetVersion, '1.2.0');
  });

  test('loads all six scenarios', () {
    expect(traffic.scenarioCount, 6);
  });

  test('loads all OD objective references', () {
    expect(traffic.odReferenceCount, 8910);
  });

  test('loads all selectable ride geometries', () {
    expect(traffic.selectableGeometryCount, 234);
  });

  test('loads all state ride edge mappings', () {
    expect(
      traffic.geometryStateMapping.values.expand((ids) => ids).toSet().length,
      468,
    );
  });

  test('all single-segment corridors available', () {
    for (final id in traffic.geometryStateMapping.keys) {
      expect(traffic.corridors.containsKey(id), isTrue);
    }
  });

  test('all covered OD and objective combinations exist', () {
    for (final origin in graph.coveredLocations) {
      for (final destination in graph.coveredLocations) {
        if (origin.id == destination.id) {
          continue;
        }

        for (final objective in OptimizationObjective.values) {
          expect(
            traffic.getReference(
              originId: origin.id,
              destinationId: destination.id,
              objective: objective,
            ),
            isNotNull,
          );
        }
      }
    }
  });

  test('reference Rau to Mall of Serang', () {
    final reference = traffic.getReference(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    )!;

    expect(reference.selectedGeometryIds.toSet(), {'TR000616', 'TR000617'});

    expect(reference.referenceCost, closeTo(16.766898, 0.000001));
  });

  test('normal traffic has no affected edges', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S00',
    );

    expect(plan.isNormal, isTrue);
    expect(plan.affectedEdgeCount, 0);
    expect(plan.affectedGeometryCount, 0);
    expect(plan.selectedGeometryIds, isEmpty);
  });

  test('heavy traffic selects correct seed segments', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S03',
    );

    expect(plan.selectedGeometryIds.toSet(), {'TR000616', 'TR000617'});

    expect(plan.affectedEdgeCount, greaterThanOrEqualTo(4));
  });

  test('both state copies receive identical ratio', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S03',
    );

    expect(plan.ratioForEdge('TR000616'), 1);
    expect(plan.ratioForEdge('FIRST_TR000616'), 1);
  });

  test('fully affected edge time is doubled', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S03',
    );

    final edge = graph.getEdge('TR000616')!;

    expect(plan.adjustedTime(edge), closeTo(edge.normalTimeMinutes * 2, 1e-9));
  });

  test('closure marks affected edges unavailable', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S05',
    );

    expect(plan.isClosure, isTrue);
    expect(plan.closesEdge('TR000616'), isTrue);
    expect(plan.closesEdge('FIRST_TR000616'), isTrue);
    expect(plan.adjustedTime(graph.getEdge('TR000616')!), double.infinity);
  });

  test('walking edges remain unaffected', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S04',
    );

    final edge = graph.getEdge('TR000993')!;

    expect(plan.affectsEdge(edge.id), isFalse);
    expect(plan.adjustedTime(edge), edge.costTime);
  });

  test('all traffic ratios are valid', () {
    for (final corridor in traffic.corridors.values) {
      for (final geometry in corridor.affectedGeometries) {
        expect(geometry.affectedRatio, greaterThan(0));
        expect(geometry.affectedRatio, lessThanOrEqualTo(1));
      }
    }
  });

  test('partial traffic uses proportional weighting', () {
    final reference = traffic.odReferences.values.firstWhere(
      (reference) => traffic
          .corridors[reference.corridorKey]!
          .affectedGeometries
          .any((geometry) => geometry.affectedRatio < 1),
    );

    final plan = traffic.createPlan(
      originId: reference.originId,
      destinationId: reference.destinationId,
      objective: reference.objective,
      scenarioId: 'S03',
    );

    final geometry = plan.affectedGeometries.firstWhere(
      (geometry) => geometry.affectedRatio < 1,
    );

    final edge = graph.getEdge(geometry.stateEdgeIds.first)!;

    expect(
      plan.adjustedTime(edge),
      closeTo(edge.normalTimeMinutes * (1 + geometry.affectedRatio), 1e-9),
    );
  });

  test('all OD references create valid traffic plans', () {
    for (final reference in traffic.odReferences.values) {
      final plan = traffic.createPlan(
        originId: reference.originId,
        destinationId: reference.destinationId,
        objective: reference.objective,
        scenarioId: 'S03',
      );

      expect(plan.selectedGeometryIds, isNotEmpty);

      expect(plan.affectedEdgeCount, plan.affectedGeometryCount * 2);
    }
  });

  test('all eleven routes represented in affected corridors', () {
    final routes = traffic.corridors.values
        .expand((corridor) => corridor.affectedGeometries)
        .map((geometry) => geometry.routeId)
        .toSet();

    expect(routes.length, 11);
  });

  test('different OD references produce different seeds', () {
    final references = traffic.odReferences.values.where(
      (reference) => reference.objective == OptimizationObjective.time,
    );

    expect(references.map((r) => r.corridorKey).toSet().length, greaterThan(1));
  });

  test('invalid scenario is rejected', () {
    expect(
      () => traffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'INVALID',
      ),
      throwsArgumentError,
    );
  });

  test('same origin and destination rejected', () {
    expect(
      () => traffic.createPlan(
        originId: 'N065',
        destinationId: 'N065',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      ),
      throwsArgumentError,
    );
  });

  test('uncovered location rejected', () {
    expect(
      () => traffic.createPlan(
        originId: 'N026',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S03',
      ),
      throwsArgumentError,
    );
  });

  test('traffic plans do not mutate graph weights', () {
    final edge = graph.getEdge('TR000616')!;

    final originalTime = edge.costTime;
    final originalDistance = edge.costDistance;
    final originalFare = edge.costFare;

    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S04',
    );

    expect(plan.adjustedTime(edge), greaterThan(originalTime));

    expect(edge.costTime, originalTime);
    expect(edge.costDistance, originalDistance);
    expect(edge.costFare, originalFare);
  });

  test('traffic plan maps are immutable', () {
    final plan = traffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S03',
    );

    expect(
      () => plan.affectedEdgeRatios['TR000616'] = 0,
      throwsUnsupportedError,
    );
  });

  test('repository summary is consistent', () {
    final summary = traffic.summary();

    expect(summary['od_references'], 8910);
    expect(summary['selectable_geometries'], 234);
    expect(summary['state_ride_edges'], 468);
  });
}
