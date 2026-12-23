enum OptimizationObjective { distance, time, fare }

class GraphEdge {
  final String id;
  final String sourceNodeId;
  final String targetNodeId;
  final String edgeType;
  final String? routeId;
  final String? direction;
  final double distanceKm;
  final double normalTimeMinutes;
  final int fareGeneralIdr;
  final int fareStudentIdr;
  final int boardingCount;
  final double congestionFactor;
  final String? sourceEdgeId;
  final String validationStatus;

  final String? originalEdgeId;
  final String? geometryEdgeId;
  final String? originalSourceNodeId;
  final String? originalTargetNodeId;
  final String? stateTransition;

  final double costDistance;
  final double costTime;
  final double costFare;

  const GraphEdge({
    required this.id,
    required this.sourceNodeId,
    required this.targetNodeId,
    required this.edgeType,
    required this.routeId,
    required this.direction,
    required this.distanceKm,
    required this.normalTimeMinutes,
    required this.fareGeneralIdr,
    required this.fareStudentIdr,
    required this.boardingCount,
    required this.congestionFactor,
    required this.sourceEdgeId,
    required this.validationStatus,
    this.originalEdgeId,
    this.geometryEdgeId,
    this.originalSourceNodeId,
    this.originalTargetNodeId,
    this.stateTransition,
    required this.costDistance,
    required this.costTime,
    required this.costFare,
  });

  factory GraphEdge.fromJson(Map<String, dynamic> json) {
    return GraphEdge(
      originalEdgeId: json['original_edge_id'] as String?,
      geometryEdgeId: json['geometry_edge_id'] as String?,
      originalSourceNodeId: json['original_source_node_id'] as String?,
      originalTargetNodeId: json['original_target_node_id'] as String?,
      stateTransition: json['state_transition'] as String?,
      id: json['edge_id'] as String,
      sourceNodeId: json['source_node_id'] as String,
      targetNodeId: json['target_node_id'] as String,
      edgeType: json['edge_type'] as String,
      routeId: json['route_id'] as String?,
      direction: json['direction'] as String?,
      distanceKm: (json['distance_km'] as num).toDouble(),
      normalTimeMinutes: (json['normal_time_minutes'] as num).toDouble(),
      fareGeneralIdr: (json['fare_general_idr'] as num).toInt(),
      fareStudentIdr: (json['fare_student_idr'] as num).toInt(),
      boardingCount: (json['boarding_count'] as num).toInt(),
      congestionFactor: (json['congestion_factor'] as num).toDouble(),
      sourceEdgeId: json['source_edge_id'] as String?,
      validationStatus: json['validation_status'] as String? ?? '',
      costDistance: (json['cost_distance'] as num).toDouble(),
      costTime: (json['cost_time'] as num).toDouble(),
      costFare: (json['cost_fare'] as num).toDouble(),
    );
  }

  bool get isRide => edgeType == 'ride';
  bool get isBoarding => edgeType == 'boarding';
  bool get isAlighting => edgeType == 'alighting';
  bool get isTransfer => edgeType == 'transfer';
  bool get isAccess => edgeType == 'access';
  bool get isEgress => edgeType == 'egress';

  double cost(OptimizationObjective objective) {
    switch (objective) {
      case OptimizationObjective.distance:
        return costDistance;
      case OptimizationObjective.time:
        return costTime;
      case OptimizationObjective.fare:
        return costFare;
    }
  }

  bool get hasStateTransition =>
      stateTransition != null && stateTransition!.isNotEmpty;

  bool get hasGeometryReference =>
      geometryEdgeId != null && geometryEdgeId!.isNotEmpty;

  String get baseEdgeId => originalEdgeId != null && originalEdgeId!.isNotEmpty
      ? originalEdgeId!
      : id;

  String get geometryReferenceId =>
      hasGeometryReference ? geometryEdgeId! : baseEdgeId;

  bool get isFirstRide => isRide && stateTransition == 'FIRST_RIDE';

  bool get isContinueRide => isRide && stateTransition == 'CONTINUE_RIDE';

  bool get isBoardNew => isBoarding && stateTransition == 'BOARD_NEW';

  bool get isAlightAfterRide =>
      isAlighting && stateTransition == 'ALIGHT_AFTER_RIDE';

  bool get isUnchanged => stateTransition == 'UNCHANGED';
}
