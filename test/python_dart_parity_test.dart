import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late UcsEngine ucs;
  late GreedyEngine greedy;

  final reports = <Map<String, dynamic>>[];

  const tolerance = 0.000001;

  final referenceFile = File(
    'test/fixtures/python_reference/multi_test_results.json',
  );

  final reference = (jsonDecode(referenceFile.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();

  setUpAll(() async {
    repository = await GraphRepository.load();
    ucs = UcsEngine(repository);
    greedy = GreedyEngine(repository);
  });

  test('01 - Reference dataset integrity', () {
    expect(reference.length, 120);

    final pairs = reference.map((row) => row['pair_id']).toSet();

    expect(pairs.length, 20);

    final uniqueTests = reference
        .map(
          (row) =>
              '${row['pair_id']}|'
              '${row['algorithm']}|'
              '${row['objective']}',
        )
        .toSet();

    expect(uniqueTests.length, 120);
  });

  for (final row in reference) {
    final pairId = row['pair_id'] as String;
    final originId = row['origin_id'] as String;
    final destinationId = row['destination_id'] as String;

    final algorithm = row['algorithm'] as String;

    final objective = OptimizationObjective.values.byName(
      row['objective'] as String,
    );

    test('$pairId - $algorithm - ${objective.name}', () {
      RouteResult runSearch() {
        if (algorithm == 'UCS') {
          return ucs.search(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
          );
        }

        return greedy.search(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
        );
      }

      final result = runSearch();

      expect(result.found, isTrue);

      expect(result.path.first, 'ORIGIN_$originId');

      expect(result.path.last, 'DEST_$destinationId');

      expect(result.edges.length, result.path.length - 1);

      expect(result.path.toSet().length, result.path.length);

      for (var i = 0; i < result.edges.length; i++) {
        final edge = result.edges[i];

        expect(edge.sourceNodeId, result.path[i]);
        expect(edge.targetNodeId, result.path[i + 1]);

        expect(repository.getEdge(edge.id), isNotNull);
      }

      final calculatedCost = result.edges.fold<double>(
        0,
        (total, edge) => total + edge.cost(objective),
      );

      expect(result.totalCost, closeTo(calculatedCost, tolerance));

      final pythonCost = double.parse(row['objective_cost'].toString());

      final referenceCost = double.parse(row['reference_cost'].toString());

      final costDifference = result.totalCost - pythonCost;

      final costMatch = costDifference.abs() <= tolerance;

      final optimal = (result.totalCost - referenceCost).abs() <= tolerance;

      final gap = referenceCost == 0
          ? null
          : (result.totalCost - referenceCost) / referenceCost * 100;

      // Warm-up and five runtime measurements.

      runSearch();

      final runtimeSamples = <double>[];

      for (var i = 0; i < 5; i++) {
        runtimeSamples.add(runSearch().executionTimeMs);
      }

      runtimeSamples.sort();

      final medianRuntime = runtimeSamples[2];

      final pythonRoutes = row['routes'].toString();

      final dartRoutes = result.routeIds.join(' -> ');

      reports.add({
        'pair_id': pairId,
        'origin_id': originId,
        'destination_id': destinationId,
        'distance_category': row['distance_category'],
        'algorithm': algorithm,
        'objective': objective.name,
        'python_cost': pythonCost,
        'dart_cost': result.totalCost,
        'reference_cost': referenceCost,
        'cost_difference': costDifference,
        'cost_match': costMatch,
        'python_optimal': row['optimal'].toString().toLowerCase() == 'true',
        'dart_optimal': optimal,
        'optimality_gap_percent': gap,
        'python_routes': pythonRoutes,
        'dart_routes': dartRoutes,
        'route_match': pythonRoutes == dartRoutes,
        'python_distance_km': double.parse(row['distance_km'].toString()),
        'dart_distance_km': result.distanceKm,
        'python_time_minutes': double.parse(row['time_minutes'].toString()),
        'dart_time_minutes': result.timeMinutes,
        'python_fare_general_idr': double.parse(
          row['fare_general_idr'].toString(),
        ),
        'dart_fare_general_idr': result.fareGeneralIdr,
        'python_transfer_count': double.parse(row['transfer_count'].toString()),
        'dart_transfer_count': result.transferCount,
        'python_expanded_nodes': int.parse(row['expanded_nodes'].toString()),
        'dart_expanded_nodes': result.expandedNodes,
        'python_runtime_ms': double.parse(row['runtime_ms'].toString()),
        'dart_runtime_ms': medianRuntime,
        'dart_runtime_samples': runtimeSamples,
        'path_valid': true,
        'ride_edge_count': result.rideEdgeCount,
        'dart_path': result.path,
        'dart_edge_ids': result.edges.map((edge) => edge.id).toList(),
      });

      // UCS must match the independent NetworkX
      // shortest-path reference.

      if (algorithm == 'UCS') {
        expect(result.totalCost, closeTo(referenceCost, tolerance));

        expect(costMatch, isTrue);
      }

      // Neither algorithm may return a cost below
      // the independent minimum reference.

      expect(result.totalCost + tolerance, greaterThanOrEqualTo(referenceCost));

      // Greedy differences are reported for audit.
      // They are not silently treated as parity.

      if (!costMatch) {
        debugPrint(
          'PARITY DIFFERENCE | $pairId | '
          '$algorithm | ${objective.name} | '
          'Python: $pythonCost | '
          'Dart: ${result.totalCost}',
        );
      }
    });
  }

  tearDownAll(() {
    final outputDir = Directory('research_output');

    outputDir.createSync(recursive: true);

    final summaries = <Map<String, dynamic>>[];

    debugPrint('\n=== PYTHON VS DART SUMMARY ===');

    for (final algorithm in ['UCS', 'Greedy']) {
      for (final objective in OptimizationObjective.values) {
        final rows = reports
            .where(
              (row) =>
                  row['algorithm'] == algorithm &&
                  row['objective'] == objective.name,
            )
            .toList();

        if (rows.isEmpty) {
          continue;
        }

        final matched = rows.where((row) => row['cost_match'] == true).length;

        final optimal = rows.where((row) => row['dart_optimal'] == true).length;

        final pythonOptimal = rows
            .where((row) => row['python_optimal'] == true)
            .length;

        final routeMatched = rows
            .where((row) => row['route_match'] == true)
            .length;

        final averageExpanded =
            rows.fold<double>(
              0,
              (sum, row) => sum + (row['dart_expanded_nodes'] as num),
            ) /
            rows.length;

        final averageRuntime =
            rows.fold<double>(
              0,
              (sum, row) => sum + (row['dart_runtime_ms'] as num),
            ) /
            rows.length;

        final summary = <String, dynamic>{
          'algorithm': algorithm,
          'objective': objective.name,
          'total_tests': rows.length,
          'cost_matches': matched,
          'route_matches': routeMatched,
          'python_optimal': pythonOptimal,
          'dart_optimal': optimal,
          'dart_optimal_percent': optimal / rows.length * 100,
          'average_expanded_nodes': averageExpanded,
          'average_runtime_ms': averageRuntime,
        };

        summaries.add(summary);

        debugPrint(
          '$algorithm | ${objective.name} | '
          'Cost match: $matched/${rows.length} | '
          'Python optimal: $pythonOptimal | '
          'Dart optimal: $optimal | '
          'Route match: $routeMatched/${rows.length} | '
          'Expanded: ${averageExpanded.toStringAsFixed(2)} | '
          'Runtime: ${averageRuntime.toStringAsFixed(4)} ms',
        );
      }
    }

    final matches = reports.where((row) => row['cost_match'] == true).length;

    final differences = reports.length - matches;

    final complete = reports.length == 120;

    final status = !complete
        ? 'INCOMPLETE'
        : differences == 0
        ? 'FULL_COST_PARITY'
        : 'REQUIRES_PARITY_REVIEW';

    final encoder = const JsonEncoder.withIndent('  ');

    File('research_output/python_dart_parity_results.json')
        .writeAsStringSync(encoder.convert(reports));

    File('research_output/python_dart_parity_summary.json').writeAsStringSync(
      encoder.convert({
        'expected_tests': 120,
        'completed_tests': reports.length,
        'cost_matches': matches,
        'cost_differences': differences,
        'status': status,
        'summary': summaries,
      }),
    );

    debugPrint('\n=== FINAL PARITY RESULT ===');
    debugPrint('Completed tests: ${reports.length}/120');
    debugPrint('Cost matches: $matches/120');
    debugPrint('Cost differences: $differences');
    debugPrint('Parity status: $status');
    debugPrint('Reports saved in research_output/');
  });
}
