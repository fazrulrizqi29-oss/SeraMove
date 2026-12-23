import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

const fixtureDirectory = 'test/fixtures/python_reference_v120';
const tolerance = 1e-5;
const expectedUcsRows = 17820;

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

  return decoded
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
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

bool sameNumber(double? actual, dynamic expected) {
  final reference = parseOptionalDouble(expected);
  if (actual == null || reference == null) return actual == reference;
  return (actual - reference).abs() <= tolerance;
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

  return true;
}

void addMismatch(
  List<String> mismatches,
  Map<String, dynamic> row,
  String field,
  Object? expected,
  Object? actual,
) {
  if (mismatches.length >= 30) return;
  mismatches.add(
    '${row['origin_id']} -> ${row['destination_id']} '
    '[${row['scenario']}] $field: expected=$expected actual=$actual',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository trafficRepository;
  late List<Map<String, dynamic>> dynamicRows;

  setUpAll(() async {
    graph = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_2_0',
    );
    trafficRepository = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    dynamicRows = readRows('dynamic_traffic_time_results_v120.json')
        .where((row) => row['algorithm'].toString() == 'UCS')
        .toList();
  });

  test('UCS v1.2.0 matches all Python dynamic-traffic references', () {
    expect(dynamicRows.length, expectedUcsRows);

    final ucs = UcsEngine(graph);
    final traffic = TrafficEngine(graph);
    final normalCache = <String, RouteResult>{};
    final mismatches = <String>[];
    var foundMatches = 0;
    var foundMismatches = 0;
    var comparedFoundRows = 0;

    for (final row in dynamicRows) {
      final originId = row['origin_id'].toString();
      final destinationId = row['destination_id'].toString();
      final scenarioName = row['scenario'].toString();
      final scenarioId = scenarioIds[scenarioName];

      if (scenarioId == null) {
        addMismatch(mismatches, row, 'scenario_mapping', 'known scenario', scenarioName);
        continue;
      }

      final objective = OptimizationObjective.time;
      final cacheKey = '$originId|$destinationId|${objective.name}';

      final normalResult = normalCache.putIfAbsent(
        cacheKey,
        () => ucs.search(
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

      final actualResult = ucs.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: plan,
      );

      final expectedFound = parseBool(row['found']);
      if (actualResult.found != expectedFound) {
        addMismatch(mismatches, row, 'found', expectedFound, actualResult.found);
      }

      if (normalResult.found) {
        final expectedNormalRoute = row['normal_routes'].toString().trim();
        final actualNormalRoute = routeLabel(normalResult);
        if (expectedNormalRoute != actualNormalRoute) {
          addMismatch(mismatches, row, 'normal_routes', expectedNormalRoute, actualNormalRoute);
        }
        if (!sameNumber(normalResult.timeMinutes, row['normal_time'])) {
          addMismatch(mismatches, row, 'normal_time', row['normal_time'], normalResult.timeMinutes);
        }
      }

      final normalPathBlocked = normalResult.found &&
          normalResult.edges.any((edge) => plan.closesEdge(edge.id));
      if (normalPathBlocked != parseBool(row['normal_path_blocked'])) {
        addMismatch(mismatches, row, 'normal_path_blocked', row['normal_path_blocked'], normalPathBlocked);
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
        addMismatch(mismatches, row, 'time_without_rerouting', row['time_without_rerouting'], timeWithoutRerouting);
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
        addMismatch(mismatches, row, 'rerouted', row['rerouted'], rerouted);
      }

      final timeSaved = !normalPathBlocked && actualResult.found && timeWithoutRerouting != null
          ? timeWithoutRerouting - actualResult.timeMinutes
          : null;
      if (!sameNumber(timeSaved, row['time_saved'])) {
        addMismatch(mismatches, row, 'time_saved', row['time_saved'], timeSaved);
      }

      final closureViolation = actualResult.found &&
          actualResult.edges.any((edge) => plan.closesEdge(edge.id));
      if (closureViolation != parseBool(row['closure_violation'])) {
        addMismatch(mismatches, row, 'closure_violation', row['closure_violation'], closureViolation);
      }

      if (actualResult.found) {
        comparedFoundRows++;

        if (!validJourney(graph, actualResult)) {
          addMismatch(mismatches, row, 'valid_journey', true, false);
        }

        final actualRoute = routeLabel(actualResult);
        final expectedRoute = row['routes'].toString().trim();
        if (actualRoute != expectedRoute) {
          addMismatch(mismatches, row, 'routes', expectedRoute, actualRoute);
        }

        for (final field in ['distance_km', 'time_minutes']) {
          final actual = field == 'distance_km'
              ? actualResult.distanceKm
              : actualResult.timeMinutes;
          if (!sameNumber(actual, row[field])) {
            addMismatch(mismatches, row, field, row[field], actual);
          }
        }

        if (!sameNumber(actualResult.fareGeneralIdr.toDouble(), row['fare_general'])) {
          addMismatch(mismatches, row, 'fare_general', row['fare_general'], actualResult.fareGeneralIdr);
        }
        if (!sameNumber(actualResult.fareStudentIdr.toDouble(), row['fare_student'])) {
          addMismatch(mismatches, row, 'fare_student', row['fare_student'], actualResult.fareStudentIdr);
        }
        if (!sameNumber(actualResult.transferCount.toDouble(), row['transfers'])) {
          addMismatch(mismatches, row, 'transfers', row['transfers'], actualResult.transferCount);
        }
        foundMatches++;
      } else {
        foundMismatches += expectedFound ? 1 : 0;
      }
    }

    expect(
      mismatches,
      isEmpty,
      reason: 'UCS Python-Dart parity mismatch. '
          'Found rows compared=$comparedFoundRows, '
          'found matches=$foundMatches, '
          'found mismatches=$foundMismatches. '
          'First mismatches:\n${mismatches.join('\n')}',
    );
  });
}
