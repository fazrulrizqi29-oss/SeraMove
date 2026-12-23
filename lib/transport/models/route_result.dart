import 'graph_edge.dart';

class RouteResult {
  final String algorithm;
  final OptimizationObjective objective;
  final String originId;
  final String destinationId;
  final bool found;
  final List<String> path;
  final List<GraphEdge> edges;
  final double totalCost;
  final int expandedNodes;
  final double executionTimeMs;
  final String? failureReason;

  RouteResult({
    required this.algorithm,
    required this.objective,
    required this.originId,
    required this.destinationId,
    required this.found,
    required List<String> path,
    required List<GraphEdge> edges,
    required this.totalCost,
    required this.expandedNodes,
    required this.executionTimeMs,
    this.failureReason,
  }) : path = List.unmodifiable(path),
       edges = List.unmodifiable(edges);

  double get distanceKm =>
      edges.fold<double>(0, (total, edge) => total + edge.distanceKm);

  double get timeMinutes =>
      edges.fold<double>(0, (total, edge) => total + edge.costTime);

  int get fareGeneralIdr =>
      edges.fold<int>(0, (total, edge) => total + edge.fareGeneralIdr);

  int get fareStudentIdr =>
      edges.fold<int>(0, (total, edge) => total + edge.fareStudentIdr);

  int get boardingCount =>
      edges.fold<int>(0, (total, edge) => total + edge.boardingCount);

  int get transferCount => boardingCount > 0 ? boardingCount - 1 : 0;

  double get walkingDistanceKm => edges
      .where((edge) => edge.isAccess || edge.isEgress || edge.isTransfer)
      .fold<double>(0, (total, edge) => total + edge.distanceKm);

  int get rideEdgeCount => edges.where((edge) => edge.isRide).length;

  List<String> get routeIds => List.unmodifiable(
    edges
        .where((edge) => edge.isBoarding)
        .map((edge) => edge.routeId)
        .whereType<String>()
        .where((id) => id.isNotEmpty),
  );

  Map<String, dynamic> toJson() => {
    'algorithm': algorithm,
    'objective': objective.name,
    'origin_id': originId,
    'destination_id': destinationId,
    'found': found,
    'path': path,
    'edge_ids': edges.map((edge) => edge.id).toList(),
    'route_ids': routeIds,
    'total_cost': found ? totalCost : null,
    'distance_km': distanceKm,
    'time_minutes': timeMinutes,
    'fare_general_idr': fareGeneralIdr,
    'fare_student_idr': fareStudentIdr,
    'walking_distance_km': walkingDistanceKm,
    'boarding_count': boardingCount,
    'transfer_count': transferCount,
    'ride_edge_count': rideEdgeCount,
    'expanded_nodes': expandedNodes,
    'execution_time_ms': executionTimeMs,
    'failure_reason': failureReason,
  };
}
