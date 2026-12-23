import 'dart:math' as math;

import '../models/graph_edge.dart';
import '../repositories/graph_repository.dart';

class TransportHeuristic {
  final GraphRepository repository;

  static const double earthRadiusKm = 6371.0088;
  static const double referenceSpeedKmh = 40.0;

  const TransportHeuristic(this.repository);

  static double haversine(double lat1, double lon1, double lat2, double lon2) {
    double radians(double value) => value * math.pi / 180;

    final phi1 = radians(lat1);
    final phi2 = radians(lat2);

    final dLat = phi2 - phi1;
    final dLon = radians(lon2 - lon1);

    final sinLat = math.sin(dLat / 2);
    final sinLon = math.sin(dLon / 2);

    final a =
        (sinLat * sinLat + math.cos(phi1) * math.cos(phi2) * sinLon * sinLon)
            .clamp(0.0, 1.0)
            .toDouble();

    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }

  double estimate(
    String nodeId,
    String goalId,
    OptimizationObjective objective,
  ) {
    if (nodeId == goalId) {
      return 0;
    }

    final node = repository.getNode(nodeId);
    final goal = repository.getNode(goalId);

    if (node == null || goal == null) {
      throw ArgumentError('Invalid heuristic node: $nodeId -> $goalId');
    }

    if (objective == OptimizationObjective.fare) {
      if (node.isOnboard || node.isAlighting) {
        return 0;
      }

      return repository.config.fareGeneralIdr.toDouble();
    }

    final distance = haversine(
      node.latitude,
      node.longitude,
      goal.latitude,
      goal.longitude,
    );

    switch (objective) {
      case OptimizationObjective.distance:
        return distance;

      case OptimizationObjective.time:
        return distance / referenceSpeedKmh * 60;

      case OptimizationObjective.fare:
        return repository.config.fareGeneralIdr.toDouble();
    }
  }
}
