import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/transport_edge_geometry.dart';

class GeometryRepository {
  final String assetDirectory;
  final String assetFilename;

  final Map<String, TransportEdgeGeometry> geometries;

  GeometryRepository._({
    required this.assetDirectory,
    required this.assetFilename,
    required Map<String, TransportEdgeGeometry> geometries,
  }) : geometries = Map.unmodifiable(geometries);

  static Future<GeometryRepository> load({
    AssetBundle? bundle,
    String assetDirectory = 'assets/data_v1_1_0',
    String assetFilename = 'transport_edge_geometries.json',
  }) async {
    final directory = assetDirectory.trim().replaceAll(RegExp(r'/+$'), '');

    final filename = assetFilename.trim();

    if (directory.isEmpty) {
      throw ArgumentError('Asset directory cannot be empty');
    }

    if (filename.isEmpty || filename.contains('/') || filename.contains('\\')) {
      throw ArgumentError('Invalid geometry asset filename');
    }

    final assetBundle = bundle ?? rootBundle;

    final raw = await assetBundle.loadString('$directory/$filename');

    final decoded = jsonDecode(raw);

    if (decoded is! List || decoded.isEmpty) {
      throw const FormatException(
        'Geometry asset must contain a non-empty JSON array',
      );
    }

    final records = <String, TransportEdgeGeometry>{};

    for (final item in decoded) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid geometry record');
      }

      final geometry = TransportEdgeGeometry.fromJson(item);

      if (geometry.edgeId.trim().isEmpty) {
        throw const FormatException('Geometry edge ID cannot be empty');
      }

      if (records.containsKey(geometry.edgeId)) {
        throw FormatException('Duplicate geometry ID: ${geometry.edgeId}');
      }

      if (!geometry.geometryValid) {
        throw FormatException('Invalid geometry: ${geometry.edgeId}');
      }

      records[geometry.edgeId] = geometry;
    }

    return GeometryRepository._(
      assetDirectory: directory,
      assetFilename: filename,
      geometries: records,
    );
  }

  String get assetPath => '$assetDirectory/$assetFilename';

  int get count => geometries.length;

  bool get isEmpty => geometries.isEmpty;

  Iterable<TransportEdgeGeometry> get all => geometries.values;

  TransportEdgeGeometry? getGeometry(String edgeId) => geometries[edgeId];

  bool containsGeometry(String edgeId) => geometries.containsKey(edgeId);

  TransportEdgeGeometry requireGeometry(String edgeId) {
    final geometry = getGeometry(edgeId);

    if (geometry == null) {
      throw StateError('Geometry not found: $edgeId');
    }

    return geometry;
  }

  List<TransportEdgeGeometry> getGeometries(Iterable<String> edgeIds) {
    return List.unmodifiable(edgeIds.map(requireGeometry));
  }

  List<TransportEdgeGeometry> get lineGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.isLineString));

  List<TransportEdgeGeometry> get pointGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.isPoint));

  List<TransportEdgeGeometry> get rideGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.isRide));

  List<TransportEdgeGeometry> get walkingGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.isWalking));

  List<TransportEdgeGeometry> get activityGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.isActivity));

  List<TransportEdgeGeometry> get drawableGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.canRenderNetwork));

  List<TransportEdgeGeometry> get warningGeometries =>
      List.unmodifiable(all.where((geometry) => geometry.hasWarning));

  List<TransportEdgeGeometry> get significantConnectors => List.unmodifiable(
    all.where((geometry) => geometry.hasSignificantConnector),
  );

  List<TransportEdgeGeometry> get longConnectors =>
      List.unmodifiable(all.where((geometry) => geometry.hasLongConnector));

  List<TransportEdgeGeometry> get unverifiedConnectors => List.unmodifiable(
    all.where((geometry) => geometry.hasUnverifiedConnector),
  );

  int get totalCoordinateCount =>
      all.fold<int>(0, (sum, geometry) => sum + geometry.coordinates.length);

  List<TransportEdgeGeometry> geometriesByRoute(
    String routeId, {
    String? direction,
  }) {
    return List.unmodifiable(
      all.where(
        (geometry) =>
            geometry.routeId == routeId &&
            (direction == null || geometry.direction == direction),
      ),
    );
  }

  Map<String, int> _distribution(
    String Function(TransportEdgeGeometry) selector,
  ) {
    final result = <String, int>{};

    for (final geometry in all) {
      final key = selector(geometry);

      result[key] = (result[key] ?? 0) + 1;
    }

    return Map.unmodifiable(result);
  }

  Map<String, int> get geometryTypeDistribution =>
      _distribution((geometry) => geometry.geometryType);

  Map<String, int> get geometrySourceDistribution =>
      _distribution((geometry) => geometry.geometrySource);

  Map<String, int> get geometryStatusDistribution =>
      _distribution((geometry) => geometry.geometryStatus);

  Map<String, int> get edgeTypeDistribution =>
      _distribution((geometry) => geometry.edgeType);

  Map<String, dynamic> get summary => Map.unmodifiable({
    'asset_path': assetPath,
    'geometry_count': count,
    'coordinate_count': totalCoordinateCount,
    'linestring_count': lineGeometries.length,
    'point_count': pointGeometries.length,
    'ride_count': rideGeometries.length,
    'walking_count': walkingGeometries.length,
    'activity_count': activityGeometries.length,
    'drawable_count': drawableGeometries.length,
    'warning_count': warningGeometries.length,
    'significant_connector_count': significantConnectors.length,
    'long_connector_count': longConnectors.length,
    'unverified_connector_count': unverifiedConnectors.length,
    'field_verified_count': all
        .where((geometry) => geometry.fieldVerified)
        .length,
    'geometry_type_distribution': geometryTypeDistribution,
    'geometry_source_distribution': geometrySourceDistribution,
    'geometry_status_distribution': geometryStatusDistribution,
    'edge_type_distribution': edgeTypeDistribution,
  });
}
