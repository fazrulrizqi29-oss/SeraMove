import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

const fixtureDirectory = 'test/fixtures/python_reference_v120';
const tolerance = 1e-5;
const optimalTolerance = 1e-6;
const percentTolerance = 1e-4;
const expectedGreedyRows = 17820;

const scenarioIds = <String, String>{
  'NORMAL': 'S00',
  'LIGHT': 'S01',
  'MEDIUM': 'S02',
  'HEAVY': 'S03',
  'SEVERE': 'S04',
  'CLOSURE': 'S05',
};

List<Map<String, dynamic>> readRows(String filename) {
  final file = File('$fixtureDirectory/$filename');
  if (!file.existsSync()) {
    throw FileSystemException('Fixture not found', file.path);
  }

  var content = file.readAsStringSync(encoding: utf8);
  if (content.startsWith('\uFEFF')) {
    content = content.substring(1);
  }

  final decoded = jsonDecode(content);
  if (decoded is! List) {
    throw FormatException('Fixture root must be a JSON array');
  }

  return decoded.map((row) => Map<String, dynamic>.from(row as Map)).toList();
}

bool parseBool(dynamic value) {
  final normalized = value.toString().trim().toLowerCase();
  if (normalized == 'true') return true;
  if (normalized == 'false') return false;
  throw FormatException('Invalid boolean: $value');
}

bool? parseOptionalBool(dynamic value) {
  if (value == null || value.toString().trim().isEmpty) return null;
  return parseBool(value);
}

double? parseOptionalDouble(dynamic value) {
  if (value == null || value.toString().trim().isEmpty) return null;
  final parsed = double.tryParse(value.toString());
  if (parsed == null || !parsed.isFinite) {
    throw FormatException('Invalid number: $value');
  }
  return parsed;
}

String routeLabel(RouteResult result) => result.routeIds.join(' -> ');

bool sameNumber(double? actual, dynamic expected, {double tol = tolerance}) {
  final reference = parseOptionalDouble(expected);
  if (actual == null || reference == null) return actual == reference;
  return (actual - reference).abs() <= tol;
}

bool sameNullableBool(bool? actual, dynamic expected) {
  return actual == parseOptionalBool(expected);
}

bool validJourney(GraphRepository graph, RouteResult route) {
  if (!route.found || route.edges.isEmpty) return false;

  final origin = graph.getLocation(route.originId);
  final destination = graph.getLocation(route.destinationId);
  if (origin == null || destination == null) return false;

  if (route.edges.first.sourceNodeId != origin.originNodeId ||
      route.edges.last.targetNodeId != destination.destinationNodeId) {
    return false;
  }

  for (var i = 0; i < route.edges.length; i++) {
    final edge = route.edges[i];
    if (graph.getEdge(edge.id) == null) return false;
    if (i > 0 && route.edges[i - 1].targetNodeId != edge.sourceNodeId) {
      return false;
    }
  }

  return YenEngine.validJourney(route.edges);
}

class _MismatchTracker {
  final List<String> examples = [];
  final Map<String, int> byScenario = {};
  final Map<String, int> byField = {};
  final Set<String> distinctOds = {};
  int totalFieldMismatches = 0;

  void add(
    Map<String, dynamic> row,
    String field,
    Object? expected,
    Object? actual,
  ) {
    totalFieldMismatches++;
    final scenario = row['scenario'].toString();
    final od = '${row['origin_id']}->${row['destination_id']}';
    byScenario[scenario] = (byScenario[scenario] ?? 0) + 1;
    byField[field] = (byField[field] ?? 0) + 1;
    distinctOds.add(od);

    if (examples.length < 20) {
      examples.add(
        '$od [$scenario/${row['objective']}] $field: '
        'expected=$expected actual=$actual',
      );
    }
  }

  String formatSummary(String label, int totalRows, int matchedRows) {
    final mismatchedRows = totalRows - matchedRows;
    final pct = totalRows == 0 ? 0.0 : (matchedRows / totalRows) * 100;
    return '$label: total=$totalRows, matched=$matchedRows, '
        'mismatched=$mismatchedRows, parity=${pct.toStringAsFixed(4)}%, '
        'fieldMismatches=$totalFieldMismatches, '
        'distinctODs=${distinctOds.length}, '
        'byScenario=$byScenario, byField=$byField\n'
        'First ${examples.length} examples:\n${examples.join('\n')}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository trafficRepository;
  late List<Map<String, dynamic>> timeRows;
  late List<Map<String, dynamic>> regressionRows;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    trafficRepository = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    timeRows = readRows('dynamic_traffic_time_results_v120.json')
        .where((row) => row['algorithm'].toString() == 'Greedy')
        .toList();
    regressionRows = readRows('distance_fare_regression_results_v120.json')
        .where((row) => row['algorithm'].toString() == 'Greedy')
        .toList();
  });

  test('Greedy v1.2.0 matches all Python dynamic-traffic time references', () {
    expect(timeRows.length, expectedGreedyRows);

    final greedy = GreedyEngine(graph);
    final ucs = UcsEngine(graph);
    final traffic = TrafficEngine(graph);
    final normalCache = <String, RouteResult>{};
    final ucsCostCache = <String, double?>{};
    final scenarioCounts = <String, int>{};
    final tracker = _MismatchTracker();
    var matchedRows = 0;

    for (final row in timeRows) {
      final originId = row['origin_id'].toString();
      final destinationId = row['destination_id'].toString();
      final scenarioName = row['scenario'].toString();
      final scenarioId = scenarioIds[scenarioName];
      scenarioCounts[scenarioName] = (scenarioCounts[scenarioName] ?? 0) + 1;

      final beforeCount = tracker.totalFieldMismatches;

      if (scenarioId == null) {
        tracker.add(row, 'scenario_mapping', 'known scenario', scenarioName);
        continue;
      }

      const objective = OptimizationObjective.time;
      final normalKey = '$originId|$destinationId|${objective.name}';

      final normalResult = normalCache.putIfAbsent(
        normalKey,
        () => greedy.search(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
        ),
      );

      final plan = trafficRepository.createPlan(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        scenarioId: scenarioId,
      );

      final actualResult = greedy.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: plan,
      );

      if (!sameNumber(
        plan.affectedEdgeCount.toDouble(),
        row['affected_state_edges'],
      )) {
        tracker.add(
          row,
          'affected_state_edges',
          row['affected_state_edges'],
          plan.affectedEdgeCount,
        );
      }

      if (!sameNumber(
        plan.affectedGeometryCount.toDouble(),
        row['affected_geometries'],
      )) {
        tracker.add(
          row,
          'affected_geometries',
          row['affected_geometries'],
          plan.affectedGeometryCount,
        );
      }

      final expectedFound = parseBool(row['found']);
      if (actualResult.found != expectedFound) {
        tracker.add(row, 'found', expectedFound, actualResult.found);
      }

      if (normalResult.found) {
        final expectedNormalRoute = row['normal_routes'].toString().trim();
        final actualNormalRoute = routeLabel(normalResult);
        if (expectedNormalRoute != actualNormalRoute) {
          tracker.add(
            row,
            'normal_routes',
            expectedNormalRoute,
            actualNormalRoute,
          );
        }
        if (!sameNumber(normalResult.timeMinutes, row['normal_time'])) {
          tracker.add(
            row,
            'normal_time',
            row['normal_time'],
            normalResult.timeMinutes,
          );
        }
      }

      final normalPathBlocked =
          normalResult.found &&
          normalResult.edges.any((edge) => plan.closesEdge(edge.id));
      if (normalPathBlocked != parseBool(row['normal_path_blocked'])) {
        tracker.add(
          row,
          'normal_path_blocked',
          row['normal_path_blocked'],
          normalPathBlocked,
        );
      }

      double? timeWithoutRerouting;
      if (normalResult.found && !normalPathBlocked) {
        var total = 0.0;
        var blockedDuringEvaluation = false;
        for (final edge in normalResult.edges) {
          final adjusted = traffic.adjustEdge(edge, trafficPlan: plan);
          if (adjusted == null) {
            blockedDuringEvaluation = true;
            break;
          }
          total += adjusted.costTime;
        }
        if (!blockedDuringEvaluation) timeWithoutRerouting = total;
      }

      if (!sameNumber(timeWithoutRerouting, row['time_without_rerouting'])) {
        tracker.add(
          row,
          'time_without_rerouting',
          row['time_without_rerouting'],
          timeWithoutRerouting,
        );
      }

      bool? rerouted;
      if (normalResult.found && actualResult.found) {
        final normalIds = normalResult.edges.map((edge) => edge.id).toList();
        final actualIds = actualResult.edges.map((edge) => edge.id).toList();
        rerouted = normalIds.length != actualIds.length;
        if (!rerouted) {
          for (var i = 0; i < normalIds.length; i++) {
            if (normalIds[i] != actualIds[i]) {
              rerouted = true;
              break;
            }
          }
        }
      }

      if (!sameNullableBool(rerouted, row['rerouted'])) {
        tracker.add(row, 'rerouted', row['rerouted'], rerouted);
      }

      final timeSaved =
          !normalPathBlocked &&
              actualResult.found &&
              timeWithoutRerouting != null
          ? timeWithoutRerouting - actualResult.timeMinutes
          : null;
      if (!sameNumber(timeSaved, row['time_saved'])) {
        tracker.add(row, 'time_saved', row['time_saved'], timeSaved);
      }

      final closureViolation =
          actualResult.found &&
          actualResult.edges.any((edge) => plan.closesEdge(edge.id));
      if (closureViolation != parseBool(row['closure_violation'])) {
        tracker.add(
          row,
          'closure_violation',
          row['closure_violation'],
          closureViolation,
        );
      }

      if (actualResult.found) {
        final isValid = validJourney(graph, actualResult);
        if (isValid != parseBool(row['valid_journey'])) {
          tracker.add(row, 'valid_journey', row['valid_journey'], isValid);
        }

        final actualRoute = routeLabel(actualResult);
        final expectedRoute = row['routes'].toString().trim();
        if (actualRoute != expectedRoute) {
          tracker.add(row, 'routes', expectedRoute, actualRoute);
        }

        if (!sameNumber(actualResult.distanceKm, row['distance_km'])) {
          tracker.add(
            row,
            'distance_km',
            row['distance_km'],
            actualResult.distanceKm,
          );
        }

        if (!sameNumber(actualResult.timeMinutes, row['time_minutes'])) {
          tracker.add(
            row,
            'time_minutes',
            row['time_minutes'],
            actualResult.timeMinutes,
          );
        }

        if (!sameNumber(
          actualResult.fareGeneralIdr.toDouble(),
          row['fare_general'],
        )) {
          tracker.add(
            row,
            'fare_general',
            row['fare_general'],
            actualResult.fareGeneralIdr,
          );
        }

        if (!sameNumber(
          actualResult.fareStudentIdr.toDouble(),
          row['fare_student'],
        )) {
          tracker.add(
            row,
            'fare_student',
            row['fare_student'],
            actualResult.fareStudentIdr,
          );
        }

        if (!sameNumber(
          actualResult.transferCount.toDouble(),
          row['transfers'],
        )) {
          tracker.add(
            row,
            'transfers',
            row['transfers'],
            actualResult.transferCount,
          );
        }

        final ucsKey = '$originId|$destinationId|$scenarioId|${objective.name}';
        final optimalCost = ucsCostCache.putIfAbsent(ucsKey, () {
          final res = ucs.search(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
            trafficPlan: plan,
          );
          return res.found ? res.totalCost : null;
        });

        final expectedOptimal = parseOptionalBool(row['optimal']);
        if (expectedOptimal != null && optimalCost != null) {
          final actualOptimal =
              (actualResult.totalCost - optimalCost).abs() <= optimalTolerance;
          if (actualOptimal != expectedOptimal) {
            tracker.add(row, 'optimal', expectedOptimal, actualOptimal);
          }
        }

        final expectedGap = parseOptionalDouble(row['optimality_gap_percent']);
        if (expectedGap != null && optimalCost != null && optimalCost > 0) {
          final actualGap =
              ((actualResult.totalCost - optimalCost) / optimalCost) * 100;
          if ((actualGap - expectedGap).abs() > percentTolerance) {
            tracker.add(row, 'optimality_gap_percent', expectedGap, actualGap);
          }
        }
      }

      if (tracker.totalFieldMismatches == beforeCount) {
        matchedRows++;
      }
    }

    // ignore: avoid_print
    print(
      'GREEDY TIME PARITY: scenarios=$scenarioCounts | '
      'matched=$matchedRows/${timeRows.length}',
    );

    expect(
      tracker.totalFieldMismatches,
      0,
      reason: tracker.formatSummary(
        'Greedy time Python-Dart parity mismatch',
        timeRows.length,
        matchedRows,
      ),
    );
  });

  test(
    'Greedy v1.2.0 matches all Python distance and fare regression references',
    () {
      expect(regressionRows.length, expectedGreedyRows);

      final greedy = GreedyEngine(graph);
      final ucs = UcsEngine(graph);
      final normalCache = <String, RouteResult>{};
      final ucsCostCache = <String, double?>{};
      final scenarioObjectiveCounts = <String, int>{};
      final tracker = _MismatchTracker();
      var matchedRows = 0;

      for (final row in regressionRows) {
        final originId = row['origin_id'].toString();
        final destinationId = row['destination_id'].toString();
        final objectiveName = row['objective'].toString();
        final scenarioName = row['scenario'].toString();
        final scenarioId = scenarioIds[scenarioName];
        final key = '$objectiveName|$scenarioName';
        scenarioObjectiveCounts[key] = (scenarioObjectiveCounts[key] ?? 0) + 1;

        final beforeCount = tracker.totalFieldMismatches;

        if (scenarioId == null) {
          tracker.add(row, 'scenario_mapping', 'known scenario', scenarioName);
          continue;
        }

        final objective = OptimizationObjective.values.byName(objectiveName);
        final normalKey = '$originId|$destinationId|${objective.name}';

        final normalResult = normalCache.putIfAbsent(
          normalKey,
          () => greedy.search(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
          ),
        );

        final plan = trafficRepository.createPlan(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
          scenarioId: scenarioId,
        );

        final actualResult = greedy.search(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
          trafficPlan: plan,
        );

        if (!sameNumber(
          plan.affectedEdgeCount.toDouble(),
          row['affected_state_edges'],
        )) {
          tracker.add(
            row,
            'affected_state_edges',
            row['affected_state_edges'],
            plan.affectedEdgeCount,
          );
        }

        final expectedFound = parseBool(row['found']);
        if (actualResult.found != expectedFound) {
          tracker.add(row, 'found', expectedFound, actualResult.found);
        }

        final closureViolation =
            actualResult.found &&
            actualResult.edges.any((edge) => plan.closesEdge(edge.id));
        if (closureViolation != parseBool(row['closure_violation'])) {
          tracker.add(
            row,
            'closure_violation',
            row['closure_violation'],
            closureViolation,
          );
        }

        bool? rerouted;
        if (normalResult.found && actualResult.found) {
          final normalIds = normalResult.edges.map((edge) => edge.id).toList();
          final actualIds = actualResult.edges.map((edge) => edge.id).toList();
          rerouted = normalIds.length != actualIds.length;
          if (!rerouted) {
            for (var i = 0; i < normalIds.length; i++) {
              if (normalIds[i] != actualIds[i]) {
                rerouted = true;
                break;
              }
            }
          }
        }

        if (!sameNullableBool(rerouted, row['rerouted'])) {
          tracker.add(row, 'rerouted', row['rerouted'], rerouted);
        }

        final baselineCost = normalResult.found ? normalResult.totalCost : null;
        if (!sameNumber(baselineCost, row['baseline_cost'])) {
          tracker.add(row, 'baseline_cost', row['baseline_cost'], baselineCost);
        }

        if (actualResult.found) {
          final isValid = validJourney(graph, actualResult);
          if (isValid != parseBool(row['valid_journey'])) {
            tracker.add(row, 'valid_journey', row['valid_journey'], isValid);
          }

          if (!sameNumber(actualResult.totalCost, row['cost'])) {
            tracker.add(row, 'cost', row['cost'], actualResult.totalCost);
          }

          final actualRoute = routeLabel(actualResult);
          final expectedRoute = row['routes'].toString().trim();
          if (actualRoute != expectedRoute) {
            tracker.add(row, 'routes', expectedRoute, actualRoute);
          }

          if (!sameNumber(actualResult.distanceKm, row['distance_km'])) {
            tracker.add(
              row,
              'distance_km',
              row['distance_km'],
              actualResult.distanceKm,
            );
          }

          if (!sameNumber(actualResult.timeMinutes, row['time_minutes'])) {
            tracker.add(
              row,
              'time_minutes',
              row['time_minutes'],
              actualResult.timeMinutes,
            );
          }

          if (!sameNumber(
            actualResult.fareGeneralIdr.toDouble(),
            row['fare_general'],
          )) {
            tracker.add(
              row,
              'fare_general',
              row['fare_general'],
              actualResult.fareGeneralIdr,
            );
          }

          if (!sameNumber(
            actualResult.fareStudentIdr.toDouble(),
            row['fare_student'],
          )) {
            tracker.add(
              row,
              'fare_student',
              row['fare_student'],
              actualResult.fareStudentIdr,
            );
          }

          final ucsKey =
              '$originId|$destinationId|$scenarioId|${objective.name}';
          final optimalCost = ucsCostCache.putIfAbsent(ucsKey, () {
            final res = ucs.search(
              originId: originId,
              destinationId: destinationId,
              objective: objective,
              trafficPlan: plan,
            );
            return res.found ? res.totalCost : null;
          });

          final expectedOptimal = parseOptionalBool(row['optimal']);
          if (expectedOptimal != null && optimalCost != null) {
            final actualOptimal =
                (actualResult.totalCost - optimalCost).abs() <=
                optimalTolerance;
            if (actualOptimal != expectedOptimal) {
              tracker.add(row, 'optimal', expectedOptimal, actualOptimal);
            }
          }
        }

        if (tracker.totalFieldMismatches == beforeCount) {
          matchedRows++;
        }
      }

      // ignore: avoid_print
      print(
        'GREEDY DISTANCE/FARE PARITY: dist=$scenarioObjectiveCounts | '
        'matched=$matchedRows/${regressionRows.length}',
      );

      expect(
        tracker.totalFieldMismatches,
        0,
        reason: tracker.formatSummary(
          'Greedy distance/fare Python-Dart parity mismatch',
          regressionRows.length,
          matchedRows,
        ),
      );
    },
  );
}
