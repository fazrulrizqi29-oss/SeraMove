import 'route_result.dart';

class ReroutingEvaluation {
  final RouteResult normalResult;
  final RouteResult actualResult;
  final double? timeWithoutRerouting;
  final bool normalPathBlocked;

  ReroutingEvaluation({
    required this.normalResult,
    required this.actualResult,
    required double? timeWithoutRerouting,
    required this.normalPathBlocked,
  }) : timeWithoutRerouting = normalPathBlocked ? null : timeWithoutRerouting;

  bool get found => actualResult.found;

  double? get normalTimeMinutes =>
      normalResult.found ? normalResult.timeMinutes : null;

  double? get actualTimeMinutes =>
      actualResult.found ? actualResult.timeMinutes : null;

  bool? get rerouted {
    if (!normalResult.found || !actualResult.found) {
      return null;
    }

    final normalEdges = normalResult.edges;
    final actualEdges = actualResult.edges;

    if (normalEdges.length != actualEdges.length) {
      return true;
    }

    for (var i = 0; i < normalEdges.length; i++) {
      if (normalEdges[i].id != actualEdges[i].id) {
        return true;
      }
    }

    return false;
  }

  double? get timeSavedMinutes {
    if (normalPathBlocked ||
        !actualResult.found ||
        timeWithoutRerouting == null) {
      return null;
    }

    return timeWithoutRerouting! - actualResult.timeMinutes;
  }

  double? get trafficDelayMinutes {
    if (!normalResult.found || !actualResult.found) {
      return null;
    }

    return actualResult.timeMinutes - normalResult.timeMinutes;
  }

  double? get timeSavedPercent {
    final saved = timeSavedMinutes;
    final baseline = timeWithoutRerouting;

    if (saved == null || baseline == null || baseline == 0) {
      return null;
    }

    return (saved / baseline) * 100;
  }

  double? get distanceChangeKm {
    if (!normalResult.found || !actualResult.found) {
      return null;
    }

    return actualResult.distanceKm - normalResult.distanceKm;
  }

  int? get fareChangeGeneral {
    if (!normalResult.found || !actualResult.found) {
      return null;
    }

    return actualResult.fareGeneralIdr - normalResult.fareGeneralIdr;
  }

  int? get fareChangeStudent {
    if (!normalResult.found || !actualResult.found) {
      return null;
    }

    return actualResult.fareStudentIdr - normalResult.fareStudentIdr;
  }

  String get status {
    if (!actualResult.found) {
      return 'ROUTE_UNAVAILABLE';
    }

    if (normalPathBlocked) {
      return 'CLOSURE_ALTERNATIVE_FOUND';
    }

    if (rerouted == true) {
      return 'ROUTE_CHANGED';
    }

    return 'ROUTE_UNCHANGED';
  }

  Map<String, dynamic> toJson() => {
    'algorithm': actualResult.algorithm,
    'found': found,
    'status': status,
    'normal_path_blocked': normalPathBlocked,
    'normal_time_minutes': normalTimeMinutes,
    'actual_time_minutes': actualTimeMinutes,
    'time_without_rerouting': timeWithoutRerouting,
    'rerouted': rerouted,
    'time_saved_minutes': timeSavedMinutes,
    'traffic_delay_minutes': trafficDelayMinutes,
    'time_saved_percent': timeSavedPercent,
    'distance_change_km': distanceChangeKm,
    'fare_change_general': fareChangeGeneral,
    'fare_change_student': fareChangeStudent,
    'normal_edge_ids': normalResult.edges.map((edge) => edge.id).toList(),
    'actual_edge_ids': actualResult.edges.map((edge) => edge.id).toList(),
  };
}
