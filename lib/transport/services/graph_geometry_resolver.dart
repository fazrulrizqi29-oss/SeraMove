import 'package:flutter/services.dart';

import '../models/graph_edge.dart';
import '../models/transport_edge_geometry.dart';
import '../repositories/geometry_repository.dart';
import '../repositories/graph_repository.dart';

class GraphGeometryResolver {
  static String? normalizeOptionalAttribute(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }

    return value;
  }

  final GraphRepository graphRepository;
  final GeometryRepository geometryRepository;

  final Map<String, TransportEdgeGeometry> edgeGeometries;

  GraphGeometryResolver._({
    required this.graphRepository,
    required this.geometryRepository,
    required Map<String, TransportEdgeGeometry> edgeGeometries,
  }) : edgeGeometries = Map.unmodifiable(edgeGeometries);

  static Future<GraphGeometryResolver> load({
    required GraphRepository graphRepository,
    AssetBundle? bundle,
  }) async {
    if (!graphRepository.supportsGeometry) {
      throw StateError(
        'Dataset does not support network geometry: '
        '${graphRepository.datasetVersion}',
      );
    }

    final filename = graphRepository.config.geometryAsset;

    if (filename == null || filename.trim().isEmpty) {
      throw StateError('Geometry asset is not configured');
    }

    final geometryRepository = await GeometryRepository.load(
      bundle: bundle,
      assetDirectory: graphRepository.assetDirectory,
      assetFilename: filename,
    );

    return GraphGeometryResolver.fromRepositories(
      graphRepository: graphRepository,
      geometryRepository: geometryRepository,
    );
  }

  factory GraphGeometryResolver.fromRepositories({
    required GraphRepository graphRepository,
    required GeometryRepository geometryRepository,
  }) {
    if (!graphRepository.supportsGeometry) {
      throw StateError('Graph does not support geometry');
    }

    if (graphRepository.assetDirectory != geometryRepository.assetDirectory) {
      throw StateError('Graph and geometry asset directories differ');
    }

    if (graphRepository.config.geometryAsset !=
        geometryRepository.assetFilename) {
      throw StateError('Geometry asset filename mismatch');
    }

    final mapping = <String, TransportEdgeGeometry>{};

    for (final edge in graphRepository.edges.values) {
      if (!edge.hasGeometryReference) {
        throw StateError('Missing geometry reference: ${edge.id}');
      }

      final geometry = geometryRepository.requireGeometry(
        edge.geometryReferenceId,
      );

      final source = graphRepository.nodes[edge.sourceNodeId];

      final target = graphRepository.nodes[edge.targetNodeId];

      if (source == null || target == null) {
        throw StateError('Missing graph endpoint: ${edge.id}');
      }

      if (geometry.sourceNodeId != source.baseNodeId ||
          geometry.targetNodeId != target.baseNodeId) {
        throw StateError('Geometry endpoint mismatch: ${edge.id}');
      }

      if (geometry.edgeType != edge.edgeType) {
        throw StateError('Geometry edge type mismatch: ${edge.id}');
      }

      if (normalizeOptionalAttribute(geometry.routeId) !=
              normalizeOptionalAttribute(edge.routeId) ||
          normalizeOptionalAttribute(geometry.direction) !=
              normalizeOptionalAttribute(edge.direction)) {
        throw StateError('Geometry route or direction mismatch: ${edge.id}');
      }

      const tolerance = 1e-6;

      if ((geometry.sourceCoordinate.latitude - source.latitude).abs() >
              tolerance ||
          (geometry.sourceCoordinate.longitude - source.longitude).abs() >
              tolerance ||
          (geometry.targetCoordinate.latitude - target.latitude).abs() >
              tolerance ||
          (geometry.targetCoordinate.longitude - target.longitude).abs() >
              tolerance) {
        throw StateError('Geometry coordinate mismatch: ${edge.id}');
      }

      final graphDistanceM = edge.distanceKm * 1000;

      if ((geometry.candidateDistanceM - graphDistanceM).abs() > 0.001) {
        throw StateError('Geometry candidate distance mismatch: ${edge.id}');
      }

      mapping[edge.id] = geometry;
    }

    return GraphGeometryResolver._(
      graphRepository: graphRepository,
      geometryRepository: geometryRepository,
      edgeGeometries: mapping,
    );
  }

  String get datasetVersion => graphRepository.datasetVersion;

  int get mappedEdgeCount => edgeGeometries.length;

  int get uniqueGeometryCount =>
      edgeGeometries.values.map((geometry) => geometry.edgeId).toSet().length;

  int get sharedReferenceCount => mappedEdgeCount - uniqueGeometryCount;

  bool containsEdge(String edgeId) => edgeGeometries.containsKey(edgeId);

  TransportEdgeGeometry? getGeometryForEdgeId(String edgeId) =>
      edgeGeometries[edgeId];

  TransportEdgeGeometry requireGeometryForEdgeId(String edgeId) {
    final geometry = getGeometryForEdgeId(edgeId);

    if (geometry == null) {
      throw StateError('No geometry mapped for graph edge: $edgeId');
    }

    return geometry;
  }

  TransportEdgeGeometry geometryForEdge(GraphEdge edge) {
    final original = graphRepository.edges[edge.id];

    if (original == null) {
      throw StateError('Unknown graph edge: ${edge.id}');
    }

    // Traffic may modify costs, but not geometry identity.
    if (original.sourceNodeId != edge.sourceNodeId ||
        original.targetNodeId != edge.targetNodeId ||
        original.geometryReferenceId != edge.geometryReferenceId) {
      throw StateError('Graph edge identity mismatch: ${edge.id}');
    }

    return requireGeometryForEdgeId(edge.id);
  }

  List<TransportEdgeGeometry> geometriesForEdges(Iterable<GraphEdge> edges) =>
      List.unmodifiable(edges.map(geometryForEdge));

  List<TransportEdgeGeometry> geometriesForEdgeIds(Iterable<String> edgeIds) =>
      List.unmodifiable(edgeIds.map(requireGeometryForEdgeId));

  List<TransportEdgeGeometry> uniqueGeometriesForEdgeIds(
    Iterable<String> edgeIds,
  ) {
    final result = <String, TransportEdgeGeometry>{};

    for (final id in edgeIds) {
      final geometry = requireGeometryForEdgeId(id);

      result.putIfAbsent(geometry.edgeId, () => geometry);
    }

    return List.unmodifiable(result.values);
  }

  Map<String, dynamic> get summary => Map.unmodifiable({
    'dataset_version': datasetVersion,
    'graph_edge_count': graphRepository.edges.length,
    'geometry_record_count': geometryRepository.count,
    'mapped_edge_count': mappedEdgeCount,
    'unique_geometry_count': uniqueGeometryCount,
    'shared_reference_count': sharedReferenceCount,
    'missing_reference_count': graphRepository.edges.length - mappedEdgeCount,
    'unused_geometry_count': geometryRepository.count - uniqueGeometryCount,
  });
}
