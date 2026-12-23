import 'package:latlong2/latlong.dart';

class TransportEdgeGeometry {
  final String edgeId;
  final String edgeType;
  final String sourceNodeId;
  final String targetNodeId;

  final String? sourceEdgeId;
  final String? routeId;
  final String? direction;
  final String? geometryReferenceId;

  final String coordinateOrder;
  final String geometryType;
  final String geometrySource;

  final LatLng sourceCoordinate;
  final LatLng targetCoordinate;

  final List<LatLng> coordinates;
  final List<LatLng> sourceConnector;
  final List<LatLng> targetConnector;

  final double networkDistanceM;
  final double connectorDistanceM;
  final double geometryDistanceM;
  final double baselineDistanceM;
  final double candidateDistanceM;
  final double candidateTimeMinutes;

  final String geometryStatus;
  final String reviewReasons;
  final String investigationPriority;
  final String connectorValidation;

  final bool reverseDirectionWarning;
  final bool fieldVerified;
  final bool renderAsRoute;
  final bool geometryValid;

  TransportEdgeGeometry({
    required this.edgeId,
    required this.edgeType,
    required this.sourceNodeId,
    required this.targetNodeId,
    required this.sourceEdgeId,
    required this.routeId,
    required this.direction,
    required this.geometryReferenceId,
    required this.coordinateOrder,
    required this.geometryType,
    required this.geometrySource,
    required this.sourceCoordinate,
    required this.targetCoordinate,
    required List<LatLng> coordinates,
    required List<LatLng> sourceConnector,
    required List<LatLng> targetConnector,
    required this.networkDistanceM,
    required this.connectorDistanceM,
    required this.geometryDistanceM,
    required this.baselineDistanceM,
    required this.candidateDistanceM,
    required this.candidateTimeMinutes,
    required this.geometryStatus,
    required this.reviewReasons,
    required this.investigationPriority,
    required this.connectorValidation,
    required this.reverseDirectionWarning,
    required this.fieldVerified,
    required this.renderAsRoute,
    required this.geometryValid,
  }) : coordinates = List.unmodifiable(coordinates),
       sourceConnector = List.unmodifiable(sourceConnector),
       targetConnector = List.unmodifiable(targetConnector);

  static String? _optionalString(dynamic value) {
    if (value == null) return null;

    final text = value as String;

    return text.isEmpty ? null : text;
  }

  static double _nonNegativeNumber(dynamic value, String field) {
    if (value is! num) {
      throw FormatException('Invalid numeric field: $field');
    }

    final result = value.toDouble();

    if (!result.isFinite || result < 0) {
      throw FormatException('Invalid numeric value: $field');
    }

    return result;
  }

  static LatLng _parseCoordinate(dynamic value) {
    if (value is! List || value.length != 2) {
      throw const FormatException('Invalid coordinate pair');
    }

    if (value[0] is! num || value[1] is! num) {
      throw const FormatException('Non-numeric coordinate');
    }

    // JSON uses [longitude, latitude].
    final longitude = (value[0] as num).toDouble();
    final latitude = (value[1] as num).toDouble();

    if (!longitude.isFinite ||
        !latitude.isFinite ||
        longitude < -180 ||
        longitude > 180 ||
        latitude < -90 ||
        latitude > 90) {
      throw const FormatException('Coordinate out of range');
    }

    // Flutter LatLng uses latitude, longitude.
    return LatLng(latitude, longitude);
  }

  static List<LatLng> _parseCoordinates(dynamic value) {
    if (value is! List) {
      throw const FormatException('Invalid coordinate list');
    }

    return value.map(_parseCoordinate).toList();
  }

  static bool _hasDistinctPoints(List<LatLng> points) {
    if (points.length < 2) return false;

    final first = points.first;

    return points
        .skip(1)
        .any(
          (point) =>
              point.latitude != first.latitude ||
              point.longitude != first.longitude,
        );
  }

  factory TransportEdgeGeometry.fromJson(Map<String, dynamic> json) {
    final order = json['coordinate_order'] as String;

    if (order != 'longitude_latitude') {
      throw FormatException('Unsupported coordinate order: $order');
    }

    final type = json['geometry_type'] as String;
    final coordinates = _parseCoordinates(json['coordinates']);

    final sourceConnector = _parseCoordinates(json['source_connector']);

    final targetConnector = _parseCoordinates(json['target_connector']);

    final renderAsRoute = json['render_as_route'] as bool;

    if (type == 'LineString') {
      if (coordinates.length < 2 || !_hasDistinctPoints(coordinates)) {
        throw const FormatException('Invalid LineString');
      }
    } else if (type == 'Point') {
      if (coordinates.length != 1 || renderAsRoute) {
        throw const FormatException('Invalid Point geometry');
      }
    } else {
      throw FormatException('Unsupported geometry type: $type');
    }

    for (final connector in [sourceConnector, targetConnector]) {
      if (connector.isNotEmpty && connector.length < 2) {
        throw const FormatException('Invalid connector');
      }
    }

    return TransportEdgeGeometry(
      edgeId: json['edge_id'] as String,
      edgeType: json['edge_type'] as String,
      sourceNodeId: json['source_node_id'] as String,
      targetNodeId: json['target_node_id'] as String,
      sourceEdgeId: _optionalString(json['source_edge_id']),
      routeId: _optionalString(json['route_id']),
      direction: _optionalString(json['direction']),
      geometryReferenceId: _optionalString(json['geometry_reference_id']),
      coordinateOrder: order,
      geometryType: type,
      geometrySource: json['geometry_source'] as String,
      sourceCoordinate: _parseCoordinate(json['source_coordinate']),
      targetCoordinate: _parseCoordinate(json['target_coordinate']),
      coordinates: coordinates,
      sourceConnector: sourceConnector,
      targetConnector: targetConnector,
      networkDistanceM: _nonNegativeNumber(
        json['network_distance_m'],
        'network_distance_m',
      ),
      connectorDistanceM: _nonNegativeNumber(
        json['connector_distance_m'],
        'connector_distance_m',
      ),
      geometryDistanceM: _nonNegativeNumber(
        json['geometry_distance_m'],
        'geometry_distance_m',
      ),
      baselineDistanceM: _nonNegativeNumber(
        json['baseline_distance_m'],
        'baseline_distance_m',
      ),
      candidateDistanceM: _nonNegativeNumber(
        json['candidate_distance_m'],
        'candidate_distance_m',
      ),
      candidateTimeMinutes: _nonNegativeNumber(
        json['candidate_time_minutes'],
        'candidate_time_minutes',
      ),
      geometryStatus: json['geometry_status'] as String,
      reviewReasons: json['review_reasons'] as String,
      investigationPriority: json['investigation_priority'] as String,
      connectorValidation: json['connector_validation'] as String,
      reverseDirectionWarning: json['reverse_direction_warning'] as bool,
      fieldVerified: json['field_verified'] as bool,
      renderAsRoute: renderAsRoute,
      geometryValid: json['geometry_valid'] as bool,
    );
  }

  bool get isLineString => geometryType == 'LineString';

  bool get isPoint => geometryType == 'Point';

  bool get isRide => edgeType == 'ride';

  bool get isWalking =>
      edgeType == 'access' || edgeType == 'egress' || edgeType == 'transfer';

  bool get isActivity => edgeType == 'boarding' || edgeType == 'alighting';

  bool get isOsmWalkingGeometry => geometrySource == 'OSMnx_walk';

  bool get isOsmRideGeometry => geometrySource == 'OSM_transit_ride_geometry';

  bool get hasWarning =>
      geometryStatus == 'ACCEPT_WITH_WARNING' ||
      reviewReasons.isNotEmpty ||
      reverseDirectionWarning;

  bool get hasSourceConnector => _hasDistinctPoints(sourceConnector);

  bool get hasTargetConnector => _hasDistinctPoints(targetConnector);

  bool get hasConnector => hasSourceConnector || hasTargetConnector;

  bool get hasSignificantConnector => connectorDistanceM > 0.01;

  bool get hasLongConnector => connectorDistanceM > 25;

  bool get hasUnverifiedConnector =>
      hasConnector && connectorValidation == 'not_field_verified';

  bool get canRenderNetwork =>
      geometryValid &&
      renderAsRoute &&
      isLineString &&
      _hasDistinctPoints(coordinates);

  double get candidateDistanceKm => candidateDistanceM / 1000;

  double get networkDistanceKm => networkDistanceM / 1000;

  double get geometryDistanceKm => geometryDistanceM / 1000;

  List<String> get warningReasons => List.unmodifiable(
    reviewReasons
        .split('|')
        .map((reason) => reason.trim())
        .where((reason) => reason.isNotEmpty),
  );

  // Keep each component separate to avoid artificial lines.
  List<List<LatLng>> get drawableComponents => List.unmodifiable([
    if (geometryValid && hasSourceConnector) sourceConnector,
    if (canRenderNetwork) coordinates,
    if (geometryValid && hasTargetConnector) targetConnector,
  ]);
}
