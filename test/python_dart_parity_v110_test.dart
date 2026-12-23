import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/pareto_filter.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

const tolerance = 1e-6;

const fixtureDirectory = 'test/fixtures/python_reference_v110';

List<Map<String, dynamic>> readReference(String name) {
  final file = File('$fixtureDirectory/${name}_v110.json');

  return (jsonDecode(file.readAsStringSync()) as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
}

bool boolean(dynamic value) {
  return value.toString().trim().toLowerCase() == 'true';
}

double number(dynamic value) {
  return double.parse(value.toString());
}

bool equalNumber(double actual, dynamic expected) {
  return (actual - number(expected)).abs() <= tolerance;
}

OptimizationObjective objectiveOf(dynamic value) {
  return OptimizationObjective.values.firstWhere(
    (objective) => objective.name == value.toString(),
  );
}

String routeSignature(RouteResult route) {
  return route.edges
      .where((edge) => edge.isBoarding)
      .map((edge) => '${edge.routeId}:${edge.direction}')
      .join('|');
}

String normalizeRouteSignature(String value) {
  final pattern = RegExp(
    r'(\d+)\s*:\s*(inbound|outbound)',
    caseSensitive: false,
  );

  final matches = pattern.allMatches(value).toList();

  if (matches.isEmpty) {
    throw FormatException('Invalid route signature: $value');
  }

  final remainder = value.replaceAll(pattern, '');

  if (!RegExp(r'^[\s|,;>\-→]*$').hasMatch(remainder)) {
    throw FormatException('Unsupported signature format: $value');
  }

  return matches
      .map((match) => '${match.group(1)}:${match.group(2)!.toLowerCase()}')
      .join('|');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late UcsEngine ucs;
  late GreedyEngine greedy;
  late YenEngine yen;
  late ParetoFilter pareto;

  final multiRows = readReference('state_multi_od_results');

  final trafficRows = readReference('state_traffic_results');

  final alternativeRows = readReference('state_alternative_results');

  final filteredRows = readReference('state_alternative_filtered');

  final alternativeCache = <String, List<RouteResult>>{};
  final audit = <Map<String, dynamic>>[];

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
    yen = YenEngine(graph);
    pareto = ParetoFilter();
  });

  bool validJourney(RouteResult route) {
    if (!route.found || route.edges.isEmpty) {
      return false;
    }

    final origin = graph.locations[route.originId]!;
    final destination = graph.locations[route.destinationId]!;

    if (route.edges.first.sourceNodeId != origin.originNodeId ||
        route.edges.last.targetNodeId != destination.destinationNodeId) {
      return false;
    }

    var onboard = false;
    var rides = 0;
    var boardings = 0;
    var alightings = 0;

    String? activeRoute;
    String? activeDirection;

    for (var i = 0; i < route.edges.length; i++) {
      final edge = route.edges[i];

      if (!graph.edges.containsKey(edge.id)) {
        return false;
      }

      if (!edge.hasGeometryReference) {
        return false;
      }

      if (i > 0 && route.edges[i - 1].targetNodeId != edge.sourceNodeId) {
        return false;
      }

      if (edge.isBoarding) {
        if (onboard || !edge.isBoardNew) {
          return false;
        }

        onboard = true;
        rides = 0;
        boardings++;

        activeRoute = edge.routeId;
        activeDirection = edge.direction;
      } else if (edge.isRide) {
        if (!onboard ||
            edge.routeId != activeRoute ||
            edge.direction != activeDirection) {
          return false;
        }

        if (rides == 0 && !edge.isFirstRide) {
          return false;
        }

        if (rides > 0 && !edge.isContinueRide) {
          return false;
        }

        rides++;
      } else if (edge.isAlighting) {
        if (!onboard ||
            rides == 0 ||
            !edge.isAlightAfterRide ||
            edge.routeId != activeRoute ||
            edge.direction != activeDirection) {
          return false;
        }

        onboard = false;
        alightings++;
      } else if (onboard) {
        return false;
      }
    }

    return !onboard &&
        boardings > 0 &&
        boardings == alightings &&
        route.rideEdgeCount > 0 &&
        route.boardingCount == boardings &&
        route.transferCount == boardings - 1;
  }

  RouteResult runAlgorithm(Map<String, dynamic> row, {bool traffic = false}) {
    final origin = traffic ? 'N065' : row['origin_id'].toString();

    final destination = traffic ? 'N043' : row['destination_id'].toString();

    final objective = objectiveOf(row['objective']);

    final scenario = traffic
        ? graph.trafficScenarios[row['scenario_id']]
        : null;

    final algorithm = row['algorithm'].toString().toLowerCase();

    if (algorithm == 'ucs') {
      return ucs.search(
        originId: origin,
        destinationId: destination,
        objective: objective,
        scenario: scenario,
      );
    }

    if (algorithm != 'greedy') {
      throw StateError('Unknown algorithm: $algorithm');
    }

    return greedy.search(
      originId: origin,
      destinationId: destination,
      objective: objective,
      scenario: scenario,
    );
  }

  Map<String, dynamic> compareResult(
    Map<String, dynamic> row,
    RouteResult actual,
    String category,
  ) {
    final expectedFound = row.containsKey('found')
        ? boolean(row['found'])
        : true;

    final foundMatch = actual.found == expectedFound;

    final entry = <String, dynamic>{
      'id': row['test_id'] ?? row['alternative_id'],
      'category': category,
      'algorithm': row['algorithm'] ?? 'Yen',
      'objective': row['objective'],
      'python_found': expectedFound,
      'dart_found': actual.found,
      'found_match': foundMatch,
      'valid_journey': null,
      'cost_match': null,
      'optimality_match': null,
      'route_match': null,
      'metric_match': null,
    };

    if (actual.found && expectedFound) {
      final valid = validJourney(actual);

      final costMatch = equalNumber(actual.totalCost, row['total_cost']);

      final routeMatch =
          actual.routeIds.join(' -> ') == row['route'].toString();

      final metricChecks = <String, bool>{
        'distance': equalNumber(actual.distanceKm, row['distance_km']),
        'time': equalNumber(actual.timeMinutes, row['time_minutes']),
        'fare_general': equalNumber(
          actual.fareGeneralIdr.toDouble(),
          row['fare_general_idr'],
        ),
        'fare_student': equalNumber(
          actual.fareStudentIdr.toDouble(),
          row['fare_student_idr'],
        ),
        'walking_distance': equalNumber(
          actual.walkingDistanceKm,
          row['walking_distance_km'],
        ),
        'boardings': equalNumber(
          actual.boardingCount.toDouble(),
          row['boarding_count'],
        ),
        'transfers': equalNumber(
          actual.transferCount.toDouble(),
          row['transfer_count'],
        ),
        'ride_edges': equalNumber(
          actual.rideEdgeCount.toDouble(),
          row['ride_edge_count'],
        ),
      };

      entry.addAll({
        'valid_journey': valid,
        'cost_match': costMatch,
        'route_match': routeMatch,
        'metric_match': metricChecks.values.every((value) => value),
        'metric_checks': metricChecks,
        'python_cost': number(row['total_cost']),
        'dart_cost': actual.totalCost,
        'cost_difference': actual.totalCost - number(row['total_cost']),
        'python_route': row['route'],
        'dart_route': actual.routeIds.join(' -> '),
        'dart_distance_km': actual.distanceKm,
        'dart_time_minutes': actual.timeMinutes,
        'dart_fare_general_idr': actual.fareGeneralIdr,
        'dart_fare_student_idr': actual.fareStudentIdr,
        'dart_transfer_count': actual.transferCount,
        'dart_expanded_nodes': actual.expandedNodes,
        'dart_execution_time_ms': actual.executionTimeMs,
        'dart_edge_ids': actual.edges.map((edge) => edge.id).toList(),
      });

      if (row.containsKey('optimal_cost')) {
        final optimal = equalNumber(actual.totalCost, row['optimal_cost']);

        entry['dart_optimal'] = optimal;
        entry['python_optimal'] = boolean(row['is_optimal']);

        entry['optimality_match'] = optimal == boolean(row['is_optimal']);
      }

      if (row.containsKey('route_signature')) {
        entry['python_signature'] = row['route_signature'];
        entry['dart_signature'] = routeSignature(actual);
        entry['signature_match'] =
            normalizeRouteSignature(routeSignature(actual)) ==
            normalizeRouteSignature(row['route_signature'].toString());
      }
    }

    entry['core_pass'] =
        foundMatch &&
        (!expectedFound
            ? actual.edges.isEmpty
            : entry['valid_journey'] == true &&
                  entry['cost_match'] == true &&
                  entry['optimality_match'] != false);

    audit.add(entry);

    return entry;
  }

  List<RouteResult> alternativesFor(Map<String, dynamic> row) {
    final scenarioId = row['scenario_id'].toString();

    return alternativeCache.putIfAbsent(
      scenarioId,
      () => yen.search(
        originId: row['origin_id'].toString(),
        destinationId: row['destination_id'].toString(),
        objective: objectiveOf(row['objective']),
        scenario: graph.trafficScenarios[scenarioId],
        maxAlternatives: 3,
        maxCandidates: 300,
      ),
    );
  }

  // A - Multi-OD: 120 tests.

  for (final row in multiRows) {
    test('Multi OD ${row['test_id']}', () {
      final actual = runAlgorithm(row);

      final result = compareResult(row, actual, 'multi_od');

      expect(result['core_pass'], isTrue, reason: jsonEncode(result));
    });
  }

  // B - Traffic: 12 tests.

  for (final row in trafficRows) {
    test('Traffic ${row['test_id']}', () {
      final actual = runAlgorithm(row, traffic: true);

      final result = compareResult(row, actual, 'traffic');

      final scenario = graph.trafficScenarios[row['scenario_id']]!;

      final closureValid =
          !scenario.closed ||
          actual.edges.every(
            (edge) => !scenario.effectiveAffectedEdgeIds.contains(edge.id),
          );

      result['closure_valid'] = closureValid;

      result['core_pass'] = result['core_pass'] == true && closureValid;

      expect(result['core_pass'], isTrue, reason: jsonEncode(result));

      expect(result['route_match'], isTrue);
      expect(result['metric_match'], isTrue);
    });
  }

  // C - Yen alternatives: 12 tests.

  for (final row in alternativeRows) {
    test('Yen ${row['alternative_id']}', () {
      final routes = alternativesFor(row);

      expect(routes.length, 3);

      final rank = number(row['alternative_rank']).toInt();

      final actual = routes[rank - 1];

      final result = compareResult(row, actual, 'yen');

      final scenario = graph.trafficScenarios[row['scenario_id']]!;

      final closureValid =
          !scenario.closed ||
          actual.edges.every(
            (edge) => !scenario.effectiveAffectedEdgeIds.contains(edge.id),
          );

      result['closure_valid'] = closureValid;

      result['core_pass'] =
          result['core_pass'] == true &&
          closureValid &&
          result['signature_match'] == true &&
          result['metric_match'] == true;

      expect(result['core_pass'], isTrue, reason: jsonEncode(result));
    });
  }

  // D - Pareto recommendations: 12 tests.

  for (final row in filteredRows) {
    test('Pareto ${row['alternative_id']}', () {
      final routes = alternativesFor(row);

      final rank = number(row['alternative_rank']).toInt();

      final actual = routes[rank - 1];

      final filtered = pareto.filter(routes, maxRecommendations: 3);

      final expectedRecommended =
          row['recommendation_status'] == 'REKOMENDASI_UTAMA';

      final actualRecommended = filtered.recommended.contains(actual);

      final actualBackup = filtered.backup.contains(actual);

      final recommendationMatch =
          expectedRecommended == actualRecommended &&
          actualRecommended != actualBackup;

      final decision = filtered.decisions.firstWhere(
        (item) => identical(item.route, actual),
      );

      final dominanceMatch = decision.dominated == boolean(row['dominated']);

      final redundancyMatch = decision.redundant == boolean(row['redundant']);

      final pass = recommendationMatch && dominanceMatch && redundancyMatch;

      final entry = <String, dynamic>{
        'id': row['alternative_id'],
        'category': 'pareto',
        'python_status': row['recommendation_status'],
        'dart_recommended': actualRecommended,
        'recommendation_match': recommendationMatch,
        'dominance_match': dominanceMatch,
        'redundancy_match': redundancyMatch,
        'core_pass': pass,
      };

      audit.add(entry);

      expect(pass, isTrue, reason: jsonEncode(entry));
    });
  }

  // E - Export actual parity report.

  tearDownAll(() {
    final algorithmRows = audit
        .where((row) => row['category'] == 'multi_od')
        .toList();

    final reachable = algorithmRows
        .where((row) => row['dart_found'] == true)
        .toList();

    final ucsRows = reachable
        .where((row) => row['algorithm'].toString().toUpperCase() == 'UCS')
        .toList();

    final greedyRows = reachable
        .where((row) => row['algorithm'].toString().toLowerCase() == 'greedy')
        .toList();

    final corePassed = audit.where((row) => row['core_pass'] == true).length;

    final summary = {
      'dataset_version': '1.1.0',
      'graph_structure': 'state_expanded',
      'expected_cases': 156,
      'executed_cases': audit.length,
      'core_passed': corePassed,
      'core_failed': audit.length - corePassed,
      'multi_od_cases': algorithmRows.length,
      'multi_od_reachable': reachable.length,
      'multi_od_unreachable': algorithmRows.length - reachable.length,
      'multi_od_valid_journeys': reachable
          .where((row) => row['valid_journey'] == true)
          .length,
      'multi_od_cost_matches': reachable
          .where((row) => row['cost_match'] == true)
          .length,
      'multi_od_route_matches': reachable
          .where((row) => row['route_match'] == true)
          .length,
      'multi_od_metric_matches': reachable
          .where((row) => row['metric_match'] == true)
          .length,
      'ucs_reachable': ucsRows.length,
      'ucs_optimal': ucsRows.where((row) => row['dart_optimal'] == true).length,
      'greedy_reachable': greedyRows.length,
      'greedy_optimal': greedyRows
          .where((row) => row['dart_optimal'] == true)
          .length,
      'traffic_cases': audit
          .where((row) => row['category'] == 'traffic')
          .length,
      'yen_cases': audit.where((row) => row['category'] == 'yen').length,
      'pareto_cases': audit.where((row) => row['category'] == 'pareto').length,
      'cost_tolerance': tolerance,
      'results': audit,
    };

    final directory = Directory('research_output/python_dart_parity_v1_1_0');

    directory.createSync(recursive: true);

    File('${directory.path}/parity_summary.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));

    final differences = audit
        .where(
          (row) =>
              row['core_pass'] != true ||
              row['route_match'] == false ||
              row['metric_match'] == false,
        )
        .toList();

    File('${directory.path}/parity_differences.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(differences),
    );
  });
}
