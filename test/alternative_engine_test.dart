import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/pareto_filter.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late YenEngine yen;
  late UcsEngine ucs;

  const pareto = ParetoFilter();

  final results = <String, List<RouteResult>>{};
  final reports = <Map<String, dynamic>>[];

  const expectedTimes = <String, List<double>>{
    'S00': [11.4894, 15.5792, 16.8747],
    'S03': [15.5792, 15.6588, 16.8747],
    'S04': [15.5792, 16.8747, 19.0737],
    'S05': [15.5792, 16.8747, 19.0737],
  };

  const expectedRoutes = <String, List<String>>{
    'S00': ['03', '04 -> 02', '04 -> 01'],
    'S03': ['04 -> 02', '03', '04 -> 01'],
    'S04': ['04 -> 02', '04 -> 01', '04 -> 02 -> 01'],
    'S05': ['04 -> 02', '04 -> 01', '04 -> 02 -> 01'],
  };

  setUpAll(() async {
    repository = await GraphRepository.load();

    yen = YenEngine(repository);
    ucs = UcsEngine(repository);

    for (final id in expectedTimes.keys) {
      results[id] = yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: repository.getScenario(id),
      );
    }
  });

  for (final id in expectedTimes.keys) {
    test('$id - Three valid unique alternatives', () {
      final routes = results[id]!;

      expect(routes.length, 3);

      final signatures = <String>{};

      for (final route in routes) {
        expect(route.found, isTrue);

        expect(route.path.first, 'ORIGIN_N065');
        expect(route.path.last, 'DEST_N043');

        expect(route.path.toSet().length, route.path.length);

        expect(route.edges.length, route.path.length - 1);

        expect(YenEngine.validJourney(route.edges), isTrue);

        expect(signatures.add(YenEngine.routeSignature(route.edges)), isTrue);

        for (var i = 0; i < route.edges.length; i++) {
          final edge = route.edges[i];

          expect(edge.sourceNodeId, route.path[i]);
          expect(edge.targetNodeId, route.path[i + 1]);

          expect(repository.getEdge(edge.id), isNotNull);
        }

        expect(route.totalCost, closeTo(route.timeMinutes, 0.000001));
      }
    });

    test('$id - Python reference parity', () {
      final routes = results[id]!;

      expect(routes.length, 3);

      for (var i = 0; i < routes.length; i++) {
        final route = routes[i];

        debugPrint(
          '$id | Rank ${i + 1} | '
          '${route.routeIds.join(" -> ")} | '
          '${route.timeMinutes.toStringAsFixed(4)} min',
        );

        expect(route.timeMinutes, closeTo(expectedTimes[id]![i], 0.0001));

        expect(route.routeIds.join(' -> '), expectedRoutes[id]![i]);
      }
    });

    test('$id - First alternative equals UCS optimum', () {
      final reference = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: repository.getScenario(id),
      );

      expect(reference.found, isTrue);

      expect(
        results[id]!.first.totalCost,
        closeTo(reference.totalCost, 0.000001),
      );
    });

    test('$id - Pareto recommendation parity', () {
      final filtered = pareto.filter(results[id]!);

      final expectedCount = id == 'S03' ? 2 : 1;

      expect(filtered.recommended.length, expectedCount);

      expect(filtered.backup.length, 3 - expectedCount);

      for (final route in filtered.recommended) {
        expect(
          results[id]!.any((other) => pareto.dominates(other, route)),
          isFalse,
        );
      }

      for (final decision in filtered.decisions) {
        reports.add({
          'scenario_id': id,
          'recommendation_status': decision.status,
          'dominated': decision.dominated,
          'redundant': decision.redundant,
          ...decision.route.toJson(),
        });
      }
    });
  }

  test('17 - Closed edges are never used', () {
    final scenario = repository.getScenario('S05')!;

    for (final route in results['S05']!) {
      for (final edge in route.edges) {
        expect(scenario.affectsEdge(edge.id), isFalse);
      }
    }
  });

  test('18 - Heavy traffic retains both trade-offs', () {
    final filtered = pareto.filter(results['S03']!);

    expect(filtered.recommended.length, 2);

    expect(
      filtered.recommended.map((route) => route.routeIds.join(' -> ')),
      containsAll(['03', '04 -> 02']),
    );
  });

  test('19 - Redundant transfer detection', () {
    for (final id in ['S04', 'S05']) {
      final filtered = pareto.filter(results[id]!);

      final redundant = filtered.decisions
          .where((decision) => decision.redundant)
          .toList();

      expect(redundant.length, 1);

      expect(redundant.first.route.routeIds, ['04', '02', '01']);
    }
  });

  test('20 - Invalid origin returns no alternatives', () {
    expect(yen.search(originId: 'INVALID', destinationId: 'N043'), isEmpty);
  });

  test('21 - Alternative limit is respected', () {
    final routes = yen.search(
      originId: 'N065',
      destinationId: 'N043',
      maxAlternatives: 1,
    );

    expect(routes.length, 1);
  });

  test('22 - Distance and fare objectives supported', () {
    for (final objective in [
      OptimizationObjective.distance,
      OptimizationObjective.fare,
    ]) {
      final routes = yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
        maxAlternatives: 1,
      );

      final reference = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      expect(routes, isNotEmpty);

      expect(routes.first.totalCost, closeTo(reference.totalCost, 0.000001));
    }
  });

  test('23 - Original graph remains unchanged', () {
    expect(repository.nodes.length, 912);
    expect(repository.edges.length, 4408);

    final normal = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(normal.timeMinutes, closeTo(11.4894, 0.0001));
  });

  tearDownAll(() {
    final directory = Directory('research_output');

    directory.createSync(recursive: true);

    final recommended = reports
        .where((row) => row['recommendation_status'] == 'REKOMENDASI_UTAMA')
        .length;

    final backup = reports
        .where(
          (row) =>
              row['recommendation_status'].toString().startsWith('CADANGAN'),
        )
        .length;

    final redundant = reports.where((row) => row['redundant'] == true).length;

    final dominated = reports.where((row) => row['dominated'] == true).length;

    final summary = {
      'alternatives': reports.length,
      'recommended': recommended,
      'backup': backup,
      'dominated': dominated,
      'redundant': redundant,
    };

    const encoder = JsonEncoder.withIndent('  ');

    File('research_output/alternative_results.json')
        .writeAsStringSync(encoder.convert(reports));

    File('research_output/alternative_summary.json')
        .writeAsStringSync(encoder.convert(summary));

    debugPrint('\n=== ALTERNATIVE SUMMARY ===');
    debugPrint(encoder.convert(summary));
  });
}
