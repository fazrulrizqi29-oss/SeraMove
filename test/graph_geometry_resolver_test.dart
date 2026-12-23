import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/geometry_repository.dart';
import 'package:transit_route_optimizer/transport/services/graph_geometry_resolver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late GraphRepository legacy;
  late GeometryRepository geometries;
  late GraphGeometryResolver resolver;

  const referenceIds = [
    'TR000993',
    'TR000215',
    'FIRST_TR000616',
    'TR000617',
    'TR000220',
    'TR000998',
  ];

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    legacy = await GraphRepository.load();

    geometries = await GeometryRepository.load();

    resolver = GraphGeometryResolver.fromRepositories(
      graphRepository: graph,
      geometryRepository: geometries,
    );
  });

  test('01 - Resolver dataset version', () {
    expect(resolver.datasetVersion, '1.1.0');
  });

  test('02 - All graph edges mapped', () {
    expect(resolver.mappedEdgeCount, 4634);
  });

  test('03 - All geometry records referenced', () {
    expect(resolver.uniqueGeometryCount, 4400);
  });

  test('04 - Shared geometry references', () {
    expect(resolver.sharedReferenceCount, 234);
  });

  test('05 - All graph edges have geometry', () {
    for (final edge in graph.edges.values) {
      expect(resolver.containsEdge(edge.id), isTrue, reason: edge.id);
    }
  });

  test('06 - Unknown graph edge returns null', () {
    expect(resolver.getGeometryForEdgeId('UNKNOWN'), isNull);
  });

  test('07 - Unknown required edge throws', () {
    expect(
      () => resolver.requireGeometryForEdgeId('UNKNOWN'),
      throwsStateError,
    );
  });

  test('08 - First ride shares original geometry object', () {
    final first = resolver.requireGeometryForEdgeId('FIRST_TR000616');

    final original = resolver.requireGeometryForEdgeId('TR000616');

    expect(identical(first, original), isTrue);
    expect(first.coordinates.length, 86);
  });

  test('09 - All first ride geometries share objects', () {
    var checked = 0;

    for (final edge in graph.edges.values) {
      if (!edge.isFirstRide) continue;

      final first = resolver.geometryForEdge(edge);

      final original = resolver.requireGeometryForEdgeId(edge.baseEdgeId);

      expect(identical(first, original), isTrue);

      checked++;
    }

    expect(checked, 234);
  });

  test('10 - Geometry lookup preserves graph endpoints', () {
    for (final edge in graph.edges.values) {
      final geometry = resolver.geometryForEdge(edge);

      final source = graph.nodes[edge.sourceNodeId]!;
      final target = graph.nodes[edge.targetNodeId]!;

      expect(geometry.sourceNodeId, source.baseNodeId);
      expect(geometry.targetNodeId, target.baseNodeId);
    }
  });

  test('11 - Geometry edge types match graph edges', () {
    for (final edge in graph.edges.values) {
      final geometry = resolver.geometryForEdge(edge);

      expect(geometry.edgeType, edge.edgeType);
    }
  });

  test('12 - Route and direction consistency', () {
    for (final edge in graph.edges.values) {
      final geometry = resolver.geometryForEdge(edge);

      expect(
        GraphGeometryResolver.normalizeOptionalAttribute(geometry.routeId),
        GraphGeometryResolver.normalizeOptionalAttribute(edge.routeId),
      );
      expect(
        GraphGeometryResolver.normalizeOptionalAttribute(geometry.direction),
        GraphGeometryResolver.normalizeOptionalAttribute(edge.direction),
      );
    }
  });

  test('13 - Geometry candidate distances match graph weights', () {
    for (final edge in graph.edges.values) {
      final geometry = resolver.geometryForEdge(edge);

      expect(
        geometry.candidateDistanceM,
        closeTo(edge.distanceKm * 1000, 0.001),
        reason: edge.id,
      );
    }
  });

  test('14 - Reference route geometry order', () {
    final records = resolver.geometriesForEdgeIds(referenceIds);

    expect(records.map((geometry) => geometry.edgeId).toList(), [
      'TR000993',
      'TR000215',
      'TR000616',
      'TR000617',
      'TR000220',
      'TR000998',
    ]);
  });

  test('15 - GraphEdge batch lookup', () {
    final edges = referenceIds.map((id) => graph.edges[id]!).toList();

    final records = resolver.geometriesForEdges(edges);

    expect(records.length, 6);
    expect(records.where((g) => g.isRide).length, 2);
    expect(records.where((g) => g.isWalking).length, 2);
    expect(records.where((g) => g.isActivity).length, 2);
  });

  test('16 - Reference route distance consistency', () {
    final records = resolver.geometriesForEdgeIds(referenceIds);

    final distance = records.fold<double>(
      0,
      (sum, geometry) => sum + geometry.candidateDistanceKm,
    );

    expect(distance, closeTo(3.101123, 1e-6));
  });

  test('17 - Reference route time consistency', () {
    final records = resolver.geometriesForEdgeIds(referenceIds);

    final time = records.fold<double>(
      0,
      (sum, geometry) => sum + geometry.candidateTimeMinutes,
    );

    expect(time, closeTo(16.766898, 1e-6));
  });

  test('18 - Activity points remain non-drawable', () {
    final records = resolver.geometriesForEdgeIds(referenceIds);

    for (final geometry in records.where((g) => g.isActivity)) {
      expect(geometry.isPoint, isTrue);
      expect(geometry.canRenderNetwork, isFalse);
    }
  });

  test('19 - Walking connectors remain separate', () {
    final access = resolver.requireGeometryForEdgeId('TR000993');

    final egress = resolver.requireGeometryForEdgeId('TR000998');

    expect(access.hasSourceConnector, isTrue);
    expect(egress.hasTargetConnector, isTrue);

    expect(access.drawableComponents.length, 2);
    expect(egress.drawableComponents.length, 2);
  });

  test('20 - Traffic edge references resolve to ride geometries', () {
    for (final scenario in graph.trafficScenarios.values) {
      for (final id in scenario.effectiveAffectedEdgeIds) {
        final geometry = resolver.requireGeometryForEdgeId(id);

        expect(geometry.isRide, isTrue);
        expect(geometry.isOsmRideGeometry, isTrue);
      }
    }
  });

  test('21 - Closure geometry references are deduplicated', () {
    final scenario = graph.trafficScenarios['S05']!;

    final records = resolver.uniqueGeometriesForEdgeIds(
      scenario.effectiveAffectedEdgeIds,
    );

    expect(scenario.effectiveAffectedEdgeIds.length, 4);
    expect(records.length, 2);

    expect(records.map((g) => g.edgeId).toSet(), {'TR000616', 'TR000617'});
  });

  test('22 - Unique lookup preserves first occurrence order', () {
    final records = resolver.uniqueGeometriesForEdgeIds([
      'FIRST_TR000616',
      'TR000616',
      'TR000617',
      'FIRST_TR000617',
    ]);

    expect(records.map((g) => g.edgeId).toList(), ['TR000616', 'TR000617']);
  });

  test('23 - Standard batch lookup preserves repeated edges', () {
    final records = resolver.geometriesForEdgeIds([
      'FIRST_TR000616',
      'TR000616',
    ]);

    expect(records.length, 2);
    expect(identical(records[0], records[1]), isTrue);
  });

  test('24 - Resolver mapping is immutable', () {
    expect(() => resolver.edgeGeometries.clear(), throwsUnsupportedError);
  });

  test('25 - Geometry batch is immutable', () {
    final records = resolver.geometriesForEdgeIds(referenceIds);

    expect(() => records.clear(), throwsUnsupportedError);
  });

  test('26 - Legacy dataset rejects geometry integration', () {
    expect(
      () => GraphGeometryResolver.fromRepositories(
        graphRepository: legacy,
        geometryRepository: geometries,
      ),
      throwsStateError,
    );
  });

  test('27 - Legacy dataset remains unchanged', () {
    expect(legacy.datasetVersion, '1.0.0');
    expect(legacy.nodes.length, 912);
    expect(legacy.edges.length, 4408);
    expect(legacy.supportsGeometry, isFalse);
  });

  test('28 - Automatic geometry loading uses graph configuration', () async {
    final loaded = await GraphGeometryResolver.load(graphRepository: graph);

    expect(loaded.mappedEdgeCount, 4634);
    expect(loaded.uniqueGeometryCount, 4400);

    expect(loaded.geometryRepository.assetDirectory, graph.assetDirectory);
  });

  test('29 - Automatic loading rejects unsupported dataset', () async {
    await expectLater(
      GraphGeometryResolver.load(graphRepository: legacy),
      throwsStateError,
    );
  });

  test('30 - Resolver summary consistency', () {
    final summary = resolver.summary;

    expect(summary['dataset_version'], '1.1.0');
    expect(summary['graph_edge_count'], 4634);
    expect(summary['geometry_record_count'], 4400);
    expect(summary['mapped_edge_count'], 4634);
    expect(summary['unique_geometry_count'], 4400);
    expect(summary['shared_reference_count'], 234);
    expect(summary['missing_reference_count'], 0);
    expect(summary['unused_geometry_count'], 0);

    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(summary));
  });

  test('31 - Null and empty attributes are equivalent', () {
    expect(
      GraphGeometryResolver.normalizeOptionalAttribute(null),
      GraphGeometryResolver.normalizeOptionalAttribute(''),
    );
  });

  test('32 - Valid route identifiers are preserved', () {
    expect(GraphGeometryResolver.normalizeOptionalAttribute('03'), '03');

    expect(GraphGeometryResolver.normalizeOptionalAttribute('04'), '04');
  });

  test('33 - Different route identifiers remain different', () {
    expect(
      GraphGeometryResolver.normalizeOptionalAttribute('03'),
      isNot(GraphGeometryResolver.normalizeOptionalAttribute('04')),
    );
  });

  test('34 - Different directions remain different', () {
    expect(
      GraphGeometryResolver.normalizeOptionalAttribute('inbound'),
      isNot(GraphGeometryResolver.normalizeOptionalAttribute('outbound')),
    );
  });

  test('35 - Previously failing edge resolves correctly', () {
    final edge = graph.edges['TR000791']!;
    final geometry = resolver.geometryForEdge(edge);

    expect(edge.edgeType, 'access');
    expect(geometry.edgeType, 'access');

    expect(
      GraphGeometryResolver.normalizeOptionalAttribute(edge.routeId),
      GraphGeometryResolver.normalizeOptionalAttribute(geometry.routeId),
    );

    expect(
      GraphGeometryResolver.normalizeOptionalAttribute(edge.direction),
      GraphGeometryResolver.normalizeOptionalAttribute(geometry.direction),
    );
  });
}
