import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository traffic;
  late RouteGeometryService service;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');

    traffic = await DynamicTrafficRepository.load(graphRepository: graph);

    service = await RouteGeometryService.load(graph);
  });

  plan(String scenario) => traffic.createPlan(
    originId: 'N065',
    destinationId: 'N043',
    objective: OptimizationObjective.time,
    scenarioId: scenario,
  );

  test('null plan produces no overlay', () {
    expect(service.dynamicTrafficSegments(null), isEmpty);
  });

  test('normal plan produces no overlay', () {
    expect(service.dynamicTrafficSegments(plan('S00')), isEmpty);
  });

  test('heavy plan contains affected geometry', () {
    final activePlan = plan('S03');
    final segments = service.dynamicTrafficSegments(activePlan);

    expect(segments, isNotEmpty);
    expect(segments.length, activePlan.affectedGeometryCount);
  });

  test('geometry IDs are unique', () {
    final segments = service.dynamicTrafficSegments(plan('S03'));

    expect(segments.map((s) => s.geometryId).toSet().length, segments.length);
  });

  test('overlay uses original network coordinates', () {
    final segments = service.dynamicTrafficSegments(plan('S03'));

    for (final segment in segments) {
      final geometry = service.resolver!.geometryRepository.requireGeometry(
        segment.geometryId,
      );

      expect(segment.points, geometry.coordinates);
      expect(segment.hasGeometry, isTrue);
    }
  });

  test('overlay contains only ride geometry', () {
    final segments = service.dynamicTrafficSegments(plan('S03'));

    for (final segment in segments) {
      final geometry = service.resolver!.geometryRepository.requireGeometry(
        segment.geometryId,
      );

      expect(geometry.isRide, isTrue);
      expect(geometry.isLineString, isTrue);
    }
  });

  test('selected seeds are marked correctly', () {
    final activePlan = plan('S03');
    final segments = service.dynamicTrafficSegments(activePlan);

    final selected = segments
        .where((s) => s.isSelectedSeed)
        .map((s) => s.geometryId)
        .toSet();

    expect(selected, activePlan.selectedGeometryIds.toSet());
  });

  test('effective factor follows overlap formula', () {
    for (final scenario in ['S01', 'S02', 'S03', 'S04']) {
      final activePlan = plan(scenario);

      for (final segment in service.dynamicTrafficSegments(activePlan)) {
        final expected =
            1.0 + segment.affectedRatio * (activePlan.scenario.factor - 1.0);

        expect(segment.effectiveFactor, closeTo(expected, 1e-9));

        expect(segment.closed, isFalse);
      }
    }
  });

  test('closure preserves original geometry', () {
    final activePlan = plan('S05');
    final segments = service.dynamicTrafficSegments(activePlan);

    expect(segments, isNotEmpty);
    expect(segments.length, activePlan.affectedGeometryCount);

    for (final segment in segments) {
      expect(segment.closed, isTrue);
      expect(segment.effectiveFactor, isNull);
      expect(segment.hasGeometry, isTrue);
    }
  });

  test('closure marker belongs to original LineString', () {
    final segments = service.dynamicTrafficSegments(plan('S05'));

    for (final segment in segments) {
      expect(segment.points.contains(segment.markerPoint), isTrue);
    }
  });

  test('different OD produces different traffic overlay', () {
    final reference = plan('S03');
    final referenceIds = reference.selectedGeometryIds.toSet();

    final other = traffic.odReferences.values.firstWhere(
      (r) =>
          r.objective == OptimizationObjective.time &&
          r.selectedGeometryIds.any((id) => !referenceIds.contains(id)),
    );

    final otherPlan = traffic.createPlan(
      originId: other.originId,
      destinationId: other.destinationId,
      objective: other.objective,
      scenarioId: 'S03',
    );

    final firstIds = service
        .dynamicTrafficSegments(reference)
        .map((s) => s.geometryId)
        .toSet();

    final secondIds = service
        .dynamicTrafficSegments(otherPlan)
        .map((s) => s.geometryId)
        .toSet();

    expect(secondIds, isNot(equals(firstIds)));
  });

  test('traffic geometry does not mutate graph weights', () {
    final before = {
      for (final edge in graph.edges.values) edge.id: edge.costTime,
    };

    for (final scenario in ['S00', 'S01', 'S02', 'S03', 'S04', 'S05']) {
      service.dynamicTrafficSegments(plan(scenario));
    }

    final after = {
      for (final edge in graph.edges.values) edge.id: edge.costTime,
    };

    expect(after, before);
  });

  test('legacy geometry service accepts null dynamic plan', () async {
    final legacy = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_1_0',
    );

    final legacyService = await RouteGeometryService.load(legacy);

    expect(legacyService.dynamicTrafficSegments(null), isEmpty);
  });
}
