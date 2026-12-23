class TransportConfig {
  final String? graphStructure;
  final bool geometryEnabled;
  final String? geometryAsset;
  final String? geometryReferenceField;
  final String? geometryCoordinateOrder;
  final String? walkingWeightModel;
  final int minimumRideEdgesPerBoarding;
  final String? trafficEdgeReference;
  final int maxAlternatives;
  final int maxYenCandidates;
  final String datasetVersion;
  final String graphType;
  final double walkingSpeedKmh;
  final double walkingDistanceFactor;
  final double boardingTimeMinutes;
  final double alightingTimeMinutes;
  final int fareGeneralIdr;
  final int fareStudentIdr;
  final int maxPrimaryRecommendations;
  final double shortRideDiagnosticKm;
  final double nearDuplicateDiagnosticM;
  final String trafficMode;
  final String fareModel;

  const TransportConfig({
    this.graphStructure,
    this.geometryEnabled = false,
    this.geometryAsset,
    this.geometryReferenceField,
    this.geometryCoordinateOrder,
    this.walkingWeightModel,
    this.minimumRideEdgesPerBoarding = 0,
    this.trafficEdgeReference,
    this.maxAlternatives = 3,
    this.maxYenCandidates = 300,
    required this.datasetVersion,
    required this.graphType,
    required this.walkingSpeedKmh,
    required this.walkingDistanceFactor,
    required this.boardingTimeMinutes,
    required this.alightingTimeMinutes,
    required this.fareGeneralIdr,
    required this.fareStudentIdr,
    required this.maxPrimaryRecommendations,
    required this.shortRideDiagnosticKm,
    required this.nearDuplicateDiagnosticM,
    required this.trafficMode,
    required this.fareModel,
  });

  factory TransportConfig.fromJson(Map<String, dynamic> json) {
    return TransportConfig(
      graphStructure: json['graph_structure'] as String?,
      geometryEnabled: json['geometry_enabled'] as bool? ?? false,
      geometryAsset: json['geometry_asset'] as String?,
      geometryReferenceField: json['geometry_reference_field'] as String?,
      geometryCoordinateOrder: json['geometry_coordinate_order'] as String?,
      walkingWeightModel: json['walking_weight_model'] as String?,
      minimumRideEdgesPerBoarding:
          (json['minimum_ride_edges_per_boarding'] as num?)?.toInt() ?? 0,
      trafficEdgeReference: json['traffic_edge_reference'] as String?,
      maxAlternatives: (json['max_alternatives'] as num?)?.toInt() ?? 3,
      maxYenCandidates: (json['max_yen_candidates'] as num?)?.toInt() ?? 300,
      datasetVersion: json['dataset_version'] as String,
      graphType: json['graph_type'] as String,
      walkingSpeedKmh: (json['walking_speed_kmh'] as num).toDouble(),
      walkingDistanceFactor: (json['walking_distance_factor'] as num)
          .toDouble(),
      boardingTimeMinutes: (json['boarding_time_minutes'] as num).toDouble(),
      alightingTimeMinutes: (json['alighting_time_minutes'] as num).toDouble(),
      fareGeneralIdr: (json['fare_general_idr'] as num).toInt(),
      fareStudentIdr: (json['fare_student_idr'] as num).toInt(),
      maxPrimaryRecommendations: (json['max_primary_recommendations'] as num)
          .toInt(),
      shortRideDiagnosticKm: (json['short_ride_diagnostic_km'] as num)
          .toDouble(),
      nearDuplicateDiagnosticM: (json['near_duplicate_diagnostic_m'] as num)
          .toDouble(),
      trafficMode: json['traffic_mode'] as String,
      fareModel: json['fare_model'] as String,
    );
  }

  bool get isStateExpanded => graphStructure == 'state_expanded';

  bool get usesNetworkWalkingWeights =>
      walkingWeightModel == 'network_distance_with_snap_connectors';

  bool get usesLongitudeLatitude =>
      geometryCoordinateOrder == 'longitude_latitude';

  bool get requiresRideBeforeAlighting => minimumRideEdgesPerBoarding >= 1;

  bool get usesStateEdgeTrafficReferences =>
      trafficEdgeReference == 'affected_state_edge_ids';
}
