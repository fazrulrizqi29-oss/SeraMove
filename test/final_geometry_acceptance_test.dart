import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/geometry_repository.dart';
import 'package:transit_route_optimizer/transport/services/graph_geometry_resolver.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late GraphRepository legacy;
  late GeometryRepository geometries;
  late GraphGeometryResolver resolver;
  late RouteGeometryService service;

  final checks = <Map<String, dynamic>>[];

  void acceptance(
    String id,
    String name,
    Object? Function() actual,
    Object? expected,
  ) {
    test('$id - $name', () {
      final value = actual();

      checks.add({
        'id': id,
        'name': name,
        'actual': value,
        'expected': expected,
        'passed': value == expected,
      });

      expect(value, expected);
    });
  }

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    legacy = await GraphRepository.load();

    geometries = await GeometryRepository.load();

    resolver = GraphGeometryResolver.fromRepositories(
      graphRepository: graph,
      geometryRepository: geometries,
    );

    service = RouteGeometryService(graph, resolver: resolver);
  });

  // ========================================================
  // FINAL ACCEPTANCE CHECKS
  // ========================================================

  acceptance('G01', 'Dataset version', () => graph.datasetVersion, '1.1.0');

  acceptance('G02', 'State expanded graph', () => graph.isStateExpanded, true);

  acceptance('G03', 'Graph node count', () => graph.nodes.length, 1168);

  acceptance('G04', 'Graph edge count', () => graph.edges.length, 4634);

  acceptance('G05', 'Geometry record count', () => geometries.count, 4400);

  acceptance(
    'G06',
    'LineString count',
    () => geometries.lineGeometries.length,
    3085,
  );

  acceptance(
    'G07',
    'Point count',
    () => geometries.pointGeometries.length,
    1315,
  );

  acceptance(
    'G08',
    'Network coordinate count',
    () => geometries.totalCoordinateCount,
    36530,
  );

  acceptance('G09', 'Mapped graph edges', () => resolver.mappedEdgeCount, 4634);

  acceptance(
    'G10',
    'Unique geometry references',
    () => resolver.uniqueGeometryCount,
    4400,
  );

  acceptance(
    'G11',
    'Shared geometry references',
    () => resolver.sharedReferenceCount,
    234,
  );

  acceptance(
    'G12',
    'Missing geometry references',
    () => graph.edges.values
        .where((edge) => !resolver.containsEdge(edge.id))
        .length,
    0,
  );

  acceptance(
    'G13',
    'Unused geometry records',
    () => geometries.count - resolver.uniqueGeometryCount,
    0,
  );

  acceptance(
    'G14',
    'Invalid geometry records',
    () => geometries.all.where((geometry) => !geometry.geometryValid).length,
    0,
  );

  acceptance(
    'G15',
    'Significant snap connectors',
    () => geometries.significantConnectors.length,
    444,
  );

  acceptance(
    'G16',
    'Long snap connectors',
    () => geometries.longConnectors.length,
    158,
  );

  acceptance(
    'G17',
    'Covered locations',
    () => graph.coveredLocations.length,
    55,
  );

  acceptance(
    'G18',
    'Uncovered locations',
    () => graph.uncoveredLocations.length,
    17,
  );

  test('G19 - Reference route final acceptance', () {
    final route = UcsEngine(graph).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    final rideSegments = service.rideSegments(route);
    final walkingSegments = service.walkingSegments(route);
    final connectors = service.connectorSegments(route);

    final passed =
        route.found &&
        route.routeIds.join(',') == '03' &&
        (route.distanceKm - 3.101123).abs() < 1e-6 &&
        (route.timeMinutes - 16.766898).abs() < 1e-6 &&
        route.fareGeneralIdr == 5000 &&
        route.transferCount == 0 &&
        rideSegments.length == 2 &&
        walkingSegments.length == 2 &&
        connectors.length == 2 &&
        rideSegments.every((segment) => segment.isNetworkGeometry) &&
        connectors.every(
          (segment) => segment.isConnector && !segment.fieldVerified,
        );

    checks.add({
      'id': 'G19',
      'name': 'Reference route final acceptance',
      'passed': passed,
      'actual': {
        'found': route.found,
        'routes': route.routeIds,
        'distance_km': route.distanceKm,
        'time_minutes': route.timeMinutes,
        'fare_general_idr': route.fareGeneralIdr,
        'fare_student_idr': route.fareStudentIdr,
        'transfers': route.transferCount,
        'ride_segments': rideSegments.length,
        'walking_segments': walkingSegments.length,
        'connector_segments': connectors.length,
        'route_coordinates': service.routePoints(route).length,
      },
    });

    expect(passed, isTrue);
  });

  test('G20 - Legacy and closure compatibility', () {
    final legacyService = RouteGeometryService(legacy);

    final legacySegment = legacyService.edgeGeometry(legacy.edges['TR000616']!);

    final closure = graph.trafficScenarios['S05']!;

    final closureSegments = service.trafficSegments(closure);

    final passed =
        legacy.datasetVersion == '1.0.0' &&
        legacy.nodes.length == 912 &&
        legacy.edges.length == 4408 &&
        legacySegment != null &&
        legacySegment.isLegacyGeometry &&
        legacySegment.points.length == 2 &&
        closure.closed &&
        closure.effectiveAffectedEdgeIds.length == 4 &&
        closureSegments.length == 2 &&
        closureSegments.every((segment) => segment.isNetworkGeometry);

    checks.add({
      'id': 'G20',
      'name': 'Legacy and closure compatibility',
      'passed': passed,
      'actual': {
        'legacy_version': legacy.datasetVersion,
        'legacy_nodes': legacy.nodes.length,
        'legacy_edges': legacy.edges.length,
        'closure_state_edges': closure.effectiveAffectedEdgeIds.length,
        'closure_geometry_segments': closureSegments.length,
      },
    });

    expect(passed, isTrue);
  });

  // ========================================================
  // EXPORT ACTUAL ACCEPTANCE RESULTS
  // ========================================================

  tearDownAll(() {
    final passedCount = checks.where((check) => check['passed'] == true).length;

    final approved = checks.length == 20 && passedCount == 20;

    final report = {
      'stage': 'Flutter 13D.7A',
      'dataset_version': graph.datasetVersion,
      'generated_at': DateTime.now().toIso8601String(),
      'expected_checks': 20,
      'executed_checks': checks.length,
      'passed_checks': passedCount,
      'failed_checks': checks.length - passedCount,
      'geometry_acceptance_passed': approved,
      'approved_for_algorithm_validation': approved,
      'graph_nodes': graph.nodes.length,
      'graph_edges': graph.edges.length,
      'geometry_records': geometries.count,
      'network_coordinates': geometries.totalCoordinateCount,
      'checks': checks,
      'limitations': [
        'Field validation has not been established.',
        'Snap connectors remain unverified.',
        'Traffic scenarios are simulated.',
        'Flutter map integration is pending.',
        'Full Python-Dart parity is pending.',
      ],
    };

    final directory = Directory('research_output/geometry_v1_1_0');

    directory.createSync(recursive: true);

    final file = File('${directory.path}/final_geometry_acceptance.json');

    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));

    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(report));
  });
}
