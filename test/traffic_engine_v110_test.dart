import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late TrafficEngine traffic;
  late RouteGeometryService geometry;

  final results = <Map<String, dynamic>>[];

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    traffic = TrafficEngine(graph);
    geometry = await RouteGeometryService.load(graph);
  });

  const scenarioIds = ['S00', 'S01', 'S02', 'S03', 'S04', 'S05'];

  const affectedIds = {
    'TR000616',
    'FIRST_TR000616',
    'TR000617',
    'FIRST_TR000617',
  };

  const expectedUcs = [
    16.766898,
    18.017716,
    18.851596,
    20.936293,
    25.105689,
    25.450301,
  ];

  const expectedGreedy = [
    16.766898,
    18.017716,
    18.851596,
    20.936293,
    25.105689,
    30.304816,
  ];

  // Independent shortest-path reference using
  // base graph weights and scenario edge mapping.

  double referenceCost(String scenarioId) {
    final scenario = graph.trafficScenarios[scenarioId]!;

    final start = graph.locations['N065']!.originNodeId;
    final goal = graph.locations['N043']!.destinationNodeId;

    final distances = <String, double>{start: 0};
    final settled = <String>{};

    while (true) {
      String? current;
      var best = double.infinity;

      for (final entry in distances.entries) {
        if (!settled.contains(entry.key) && entry.value < best) {
          current = entry.key;
          best = entry.value;
        }
      }

      if (current == null) {
        return double.infinity;
      }

      if (current == goal) return best;

      settled.add(current);

      for (final edge in graph.outgoingEdges(current)) {
        final affected =
            edge.isRide && scenario.effectiveAffectedEdgeIds.contains(edge.id);

        if (affected && scenario.closed) continue;

        final weight = affected
            ? edge.normalTimeMinutes * scenario.factor
            : edge.costTime;

        final candidate = best + weight;

        if (candidate < (distances[edge.targetNodeId] ?? double.infinity)) {
          distances[edge.targetNodeId] = candidate;
        }
      }
    }
  }

  void validateRoute(
    RouteResult route,
    String scenarioId,
    double expectedTime,
  ) {
    expect(route.found, isTrue);
    expect(route.timeMinutes, closeTo(expectedTime, 1e-6));
    expect(route.totalCost, closeTo(expectedTime, 1e-6));

    final scenario = graph.trafficScenarios[scenarioId]!;

    var onboard = false;
    var rideCount = 0;

    for (final edge in route.edges) {
      final base = graph.edges[edge.id]!;

      expect(edge.originalEdgeId, base.originalEdgeId);
      expect(edge.geometryEdgeId, base.geometryEdgeId);
      expect(edge.stateTransition, base.stateTransition);

      expect(edge.originalSourceNodeId, base.originalSourceNodeId);

      expect(edge.originalTargetNodeId, base.originalTargetNodeId);

      if (scenario.closed) {
        expect(scenario.effectiveAffectedEdgeIds.contains(edge.id), isFalse);
      }

      if (edge.isBoarding) {
        expect(onboard, isFalse);
        onboard = true;
        rideCount = 0;
      } else if (edge.isRide) {
        expect(onboard, isTrue);
        rideCount++;
      } else if (edge.isAlighting) {
        expect(onboard, isTrue);
        expect(rideCount, greaterThan(0));
        onboard = false;
      } else {
        expect(onboard, isFalse);
      }

      final resolved = geometry.resolver!.geometryForEdge(edge);

      expect(resolved.edgeId, base.geometryReferenceId);
    }

    expect(onboard, isFalse);

    final segments = geometry.routeSegments(route);

    expect(segments, isNotEmpty);

    for (final segment in segments) {
      expect(segment.isNetworkGeometry, isTrue);
      expect(segment.isLegacyGeometry, isFalse);
    }

    expect(route.routeIds, scenario.closed ? ['04', '02'] : ['03']);

    expect(route.fareGeneralIdr, scenario.closed ? 10000 : 5000);

    expect(route.transferCount, scenario.closed ? 1 : 0);
  }

  // ========================================================
  // A - TRAFFIC EDGE VALIDATION
  // ========================================================

  for (final id in scenarioIds) {
    test('Traffic edge audit $id', () {
      final scenario = graph.trafficScenarios[id]!;

      var edgeCount = 0;
      var modifiedCount = 0;

      for (final node in graph.nodes.values) {
        final effective = {
          for (final edge in traffic.outgoingEdges(node.id, scenario: scenario))
            edge.id: edge,
        };

        edgeCount += effective.length;

        for (final base in graph.outgoingEdges(node.id)) {
          final affected =
              base.isRide &&
              scenario.effectiveAffectedEdgeIds.contains(base.id);

          final edge = effective[base.id];

          if (affected && scenario.closed) {
            expect(edge, isNull);
            continue;
          }

          expect(edge, isNotNull);

          final actual = edge!;

          expect(actual.geometryEdgeId, base.geometryEdgeId);
          expect(actual.originalEdgeId, base.originalEdgeId);
          expect(actual.stateTransition, base.stateTransition);

          expect(actual.originalSourceNodeId, base.originalSourceNodeId);

          expect(actual.originalTargetNodeId, base.originalTargetNodeId);

          expect(actual.costDistance, base.costDistance);
          expect(actual.costFare, base.costFare);
          expect(actual.distanceKm, base.distanceKm);
          expect(actual.fareGeneralIdr, base.fareGeneralIdr);
          expect(actual.fareStudentIdr, base.fareStudentIdr);

          final expectedTime = affected
              ? base.normalTimeMinutes * scenario.factor
              : base.costTime;

          expect(actual.costTime, closeTo(expectedTime, 1e-9));

          if ((actual.costTime - base.costTime).abs() > 1e-9) {
            modifiedCount++;
          }
        }
      }

      expect(edgeCount, scenario.closed ? 4630 : 4634);

      expect(modifiedCount, id == 'S00' || scenario.closed ? 0 : 4);
    });
  }

  // ========================================================
  // B - UCS AND GREEDY TRAFFIC PARITY
  // ========================================================

  for (var i = 0; i < scenarioIds.length; i++) {
    final id = scenarioIds[i];

    test('UCS traffic parity $id', () {
      final result = UcsEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: graph.trafficScenarios[id],
      );

      validateRoute(result, id, expectedUcs[i]);

      final optimal = referenceCost(id);

      expect(result.totalCost, closeTo(optimal, 1e-6));

      results.add({
        'scenario_id': id,
        'algorithm': 'UCS',
        'time_minutes': result.timeMinutes,
        'distance_km': result.distanceKm,
        'fare_general_idr': result.fareGeneralIdr,
        'routes': result.routeIds,
        'transfers': result.transferCount,
        'optimal': true,
        'valid_journey': true,
        'edge_ids': result.edges.map((edge) => edge.id).toList(),
      });
    });

    test('Greedy traffic parity $id', () {
      final result = GreedyEngine(graph).search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: graph.trafficScenarios[id],
      );

      validateRoute(result, id, expectedGreedy[i]);

      final optimal = referenceCost(id);

      expect(result.totalCost, greaterThanOrEqualTo(optimal - 1e-6));

      results.add({
        'scenario_id': id,
        'algorithm': 'Greedy',
        'time_minutes': result.timeMinutes,
        'distance_km': result.distanceKm,
        'fare_general_idr': result.fareGeneralIdr,
        'routes': result.routeIds,
        'transfers': result.transferCount,
        'optimal': (result.totalCost - optimal).abs() < 1e-6,
        'valid_journey': true,
        'edge_ids': result.edges.map((edge) => edge.id).toList(),
      });
    });
  }

  // ========================================================
  // C - ADDITIONAL ACCEPTANCE
  // ========================================================

  test('Four state edges mapped to two physical edges', () {
    final scenario = graph.trafficScenarios['S05']!;

    expect(scenario.effectiveAffectedEdgeIds, affectedIds);

    expect(geometry.trafficSegments(scenario).length, 2);
  });

  test('All congestion overlays preserve geometry', () {
    for (final id in scenarioIds.skip(1)) {
      final segments = geometry.trafficSegments(graph.trafficScenarios[id]);

      expect(segments.length, 2);

      expect(segments.map((segment) => segment.geometryId).toSet(), {
        'TR000616',
        'TR000617',
      });
    }
  });

  test('Closure reroutes UCS', () {
    final engine = UcsEngine(graph);

    final normal = engine.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    final closed = engine.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: graph.trafficScenarios['S05'],
    );

    expect(normal.routeIds, ['03']);
    expect(closed.routeIds, ['04', '02']);
    expect(closed.distanceKm, closeTo(4.028724, 1e-6));
  });

  test('Base graph remains unchanged after congestion', () {
    expect(graph.edges.length, 4634);

    for (final id in affectedIds) {
      final edge = graph.edges[id]!;

      expect(edge.congestionFactor, 1.0);

      expect(edge.costTime, closeTo(edge.normalTimeMinutes, 1e-9));
    }
  });

  test('Legacy traffic compatibility', () async {
    final legacy = await GraphRepository.load();

    final result = UcsEngine(legacy).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: legacy.trafficScenarios['S03'],
    );

    expect(result.found, isTrue);
    expect(result.routeIds, ['04', '02']);
    expect(result.timeMinutes, closeTo(15.579237, 1e-6));
  });

  test('Null scenario preserves base edges', () {
    for (final node in graph.nodes.values) {
      final base = graph.outgoingEdges(node.id).toList();

      final actual = traffic.outgoingEdges(node.id).toList();

      expect(actual, base);
    }
  });

  tearDownAll(() {
    final summary = {
      'stage': 'Flutter 13F',
      'dataset_version': graph.datasetVersion,
      'cases': results.length,
      'valid_journeys': results
          .where((row) => row['valid_journey'] == true)
          .length,
      'ucs_optimal': results
          .where((row) => row['algorithm'] == 'UCS' && row['optimal'] == true)
          .length,
      'greedy_optimal': results
          .where(
            (row) => row['algorithm'] == 'Greedy' && row['optimal'] == true,
          )
          .length,
      'traffic_mode': 'simulation',
      'results': results,
    };

    final directory = Directory('research_output/traffic_v1_1_0');

    directory.createSync(recursive: true);

    File('${directory.path}/traffic_validation.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));
  });
}
