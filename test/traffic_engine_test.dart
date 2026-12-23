import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late TrafficEngine traffic;
  late UcsEngine ucs;
  late GreedyEngine greedy;

  final reports = <Map<String, dynamic>>[];

  const expectedUcs = <String, double>{
    'S00': 11.4894,
    'S01': 12.7403,
    'S02': 13.5741,
    'S03': 15.5792,
    'S04': 15.5792,
    'S05': 15.5792,
  };

  const expectedGreedy = <String, double>{
    'S00': 11.4894,
    'S01': 12.7403,
    'S02': 13.5741,
    'S03': 15.6588,
    'S04': 19.8282,
    'S05': 19.1363,
  };

  setUpAll(() async {
    repository = await GraphRepository.load();

    traffic = TrafficEngine(repository);
    ucs = UcsEngine(repository);
    greedy = GreedyEngine(repository);
  });

  test('01 - Normal scenario preserves edge costs', () {
    final scenario = repository.getScenario('S00')!;

    for (final nodeId in repository.nodes.keys) {
      final original = repository.outgoingEdges(nodeId);

      final simulated = traffic
          .outgoingEdges(nodeId, scenario: scenario)
          .toList();

      expect(simulated.length, original.length);

      for (var i = 0; i < original.length; i++) {
        expect(simulated[i].id, original[i].id);

        expect(simulated[i].costTime, original[i].costTime);
      }
    }
  });

  test('02 - Traffic factor modifies affected edges', () {
    final scenario = repository.getScenario('S03')!;

    for (final id in scenario.affectedEdgeIds) {
      final original = repository.getEdge(id)!;

      final modified = traffic
          .outgoingEdges(original.sourceNodeId, scenario: scenario)
          .firstWhere((edge) => edge.id == id);

      expect(
        modified.costTime,
        closeTo(original.normalTimeMinutes * 2, 0.000001),
      );

      expect(modified.costDistance, original.costDistance);

      expect(modified.costFare, original.costFare);
      expect(modified.congestionFactor, 2.0);
    }
  });

  test('03 - Unaffected edges remain unchanged', () {
    final scenario = repository.getScenario('S04')!;

    for (final nodeId in repository.nodes.keys) {
      for (final edge in traffic.outgoingEdges(nodeId, scenario: scenario)) {
        if (!scenario.affectsEdge(edge.id)) {
          expect(edge.costTime, repository.getEdge(edge.id)!.costTime);
        }
      }
    }
  });

  test('04 - Closed segments are excluded', () {
    final scenario = repository.getScenario('S05')!;

    final activeEdges = repository.nodes.keys
        .expand((id) => traffic.outgoingEdges(id, scenario: scenario))
        .toList();

    expect(activeEdges.length, 4406);

    for (final id in scenario.affectedEdgeIds) {
      expect(activeEdges.any((edge) => edge.id == id), isFalse);
    }
  });

  for (final scenarioId in expectedUcs.keys) {
    for (final algorithm in ['UCS', 'Greedy']) {
      test('$scenarioId - $algorithm', () {
        final scenario = repository.getScenario(scenarioId)!;

        final result = algorithm == 'UCS'
            ? ucs.search(
                originId: 'N065',
                destinationId: 'N043',
                objective: OptimizationObjective.time,
                scenario: scenario,
              )
            : greedy.search(
                originId: 'N065',
                destinationId: 'N043',
                objective: OptimizationObjective.time,
                scenario: scenario,
              );

        expect(result.found, isTrue);

        expect(result.path.first, 'ORIGIN_N065');
        expect(result.path.last, 'DEST_N043');

        expect(result.edges.length, result.path.length - 1);

        expect(result.path.toSet().length, result.path.length);

        for (var i = 0; i < result.edges.length; i++) {
          final edge = result.edges[i];

          expect(edge.sourceNodeId, result.path[i]);

          expect(edge.targetNodeId, result.path[i + 1]);

          final original = repository.getEdge(edge.id)!;

          final affected = scenario.affectsEdge(edge.id) && original.isRide;

          if (scenario.closed) {
            expect(affected, isFalse);
          }

          final expectedTime = affected && !scenario.closed
              ? original.normalTimeMinutes * scenario.factor
              : original.costTime;

          expect(edge.costTime, closeTo(expectedTime, 0.000001));
        }

        final expected = algorithm == 'UCS'
            ? expectedUcs[scenarioId]!
            : expectedGreedy[scenarioId]!;

        final difference = result.timeMinutes - expected;

        reports.add({
          'scenario_id': scenarioId,
          'scenario_name': scenario.name,
          'algorithm': algorithm,
          'python_time_minutes': expected,
          'dart_time_minutes': result.timeMinutes,
          'difference_minutes': difference,
          'cost_match': difference.abs() <= 0.0001,
          ...result.toJson(),
        });

        debugPrint(
          '$scenarioId | $algorithm | '
          'Routes: ${result.routeIds.join(" -> ")} | '
          'Time: ${result.timeMinutes.toStringAsFixed(4)} | '
          'Distance: ${result.distanceKm.toStringAsFixed(4)} | '
          'Fare: ${result.fareGeneralIdr} | '
          'Transfers: ${result.transferCount}',
        );

        expect(result.timeMinutes, closeTo(expected, 0.0001));

        expect(result.totalCost, closeTo(result.timeMinutes, 0.000001));
      });
    }
  }

  test('17 - UCS performs dynamic rerouting', () {
    final normal = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S00'),
    );

    final heavy = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S03'),
    );

    expect(normal.routeIds, ['03']);
    expect(heavy.routeIds, ['04', '02']);

    expect(heavy.transferCount, 1);
    expect(heavy.fareGeneralIdr, 10000);

    expect(heavy.distanceKm, closeTo(3.3707, 0.0001));

    expect(heavy.timeMinutes, lessThan(15.6588));
  });

  test('18 - Original graph remains unchanged', () {
    final before = repository.edges.values
        .map((edge) => edge.costTime)
        .toList();

    for (final scenario in repository.trafficScenarios.values) {
      ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: scenario,
      );

      greedy.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: scenario,
      );
    }

    final after = repository.edges.values.map((edge) => edge.costTime).toList();

    expect(after, before);
    expect(repository.edges.length, 4408);
    expect(repository.nodes.length, 912);
  });

  test('19 - Normal search after traffic simulation', () {
    ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S05'),
    );

    final result = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(result.routeIds, ['03']);

    expect(result.timeMinutes, closeTo(11.4894, 0.0001));
  });

  tearDownAll(() {
    final directory = Directory('research_output');

    directory.createSync(recursive: true);

    final matches = reports.where((row) => row['cost_match'] == true).length;

    final encoder = const JsonEncoder.withIndent('  ');

    File('research_output/traffic_parity_results.json')
        .writeAsStringSync(encoder.convert(reports));

    File('research_output/traffic_parity_summary.json').writeAsStringSync(
      encoder.convert({
        'expected_tests': 12,
        'completed_tests': reports.length,
        'cost_matches': matches,
        'cost_differences': reports.length - matches,
        'status': reports.length == 12 && matches == 12
            ? 'FULL_TRAFFIC_PARITY'
            : 'REQUIRES_REVIEW',
      }),
    );

    debugPrint('\n=== TRAFFIC PARITY SUMMARY ===');
    debugPrint('Completed: ${reports.length}/12');
    debugPrint('Cost matches: $matches/12');

    debugPrint('Cost differences: ${reports.length - matches}');

    debugPrint(
      reports.length == 12 && matches == 12
          ? 'FULL_TRAFFIC_PARITY'
          : 'REQUIRES_REVIEW',
    );
  });
}
