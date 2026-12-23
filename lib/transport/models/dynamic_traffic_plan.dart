import 'graph_edge.dart';

class DynamicTrafficScenario {
  final String id;
  final String name;
  final String scenarioKey;
  final double factor;
  final bool closed;

  const DynamicTrafficScenario({
    required this.id,
    required this.name,
    required this.scenarioKey,
    required this.factor,
    required this.closed,
  });

  factory DynamicTrafficScenario.fromJson(Map<String, dynamic> json) {
    final factor = (json['factor'] as num).toDouble();

    if (!factor.isFinite || factor < 1) {
      throw const FormatException('Invalid traffic factor');
    }

    return DynamicTrafficScenario(
      id: json['id'] as String,
      name: json['name'] as String,
      scenarioKey: json['scenario_key'] as String,
      factor: factor,
      closed: json['closed'] as bool,
    );
  }

  bool get isNormal => scenarioKey == 'NORMAL';
}

class TrafficAffectedGeometry {
  final String geometryId;
  final String routeId;
  final String direction;
  final double affectedRatio;
  final List<String> stateEdgeIds;

  TrafficAffectedGeometry({
    required this.geometryId,
    required this.routeId,
    required this.direction,
    required this.affectedRatio,
    required List<String> stateEdgeIds,
  }) : stateEdgeIds = List.unmodifiable(stateEdgeIds) {
    if (!affectedRatio.isFinite || affectedRatio <= 0 || affectedRatio > 1) {
      throw const FormatException('Invalid affected ratio');
    }

    if (this.stateEdgeIds.length != 2 ||
        this.stateEdgeIds.toSet().length != 2) {
      throw const FormatException('Invalid state edge mapping');
    }
  }

  factory TrafficAffectedGeometry.fromJson(Map<String, dynamic> json) {
    return TrafficAffectedGeometry(
      geometryId: json['geometry_id'] as String,
      routeId: json['route_id'] as String,
      direction: json['direction'] as String,
      affectedRatio: (json['affected_ratio'] as num).toDouble(),
      stateEdgeIds: List<String>.from(json['state_edge_ids'] as List),
    );
  }
}

class TrafficCorridor {
  final String key;
  final List<String> selectedGeometryIds;
  final List<TrafficAffectedGeometry> affectedGeometries;

  TrafficCorridor({
    required this.key,
    required List<String> selectedGeometryIds,
    required List<TrafficAffectedGeometry> affectedGeometries,
  }) : selectedGeometryIds = List.unmodifiable(selectedGeometryIds),
       affectedGeometries = List.unmodifiable(affectedGeometries);

  factory TrafficCorridor.fromJson(Map<String, dynamic> json) {
    return TrafficCorridor(
      key: json['corridor_key'] as String,
      selectedGeometryIds: List<String>.from(
        json['selected_geometry_ids'] as List,
      ),
      affectedGeometries: (json['affected_geometries'] as List)
          .map(
            (item) => TrafficAffectedGeometry.fromJson(
              item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
    );
  }
}

class TrafficOdReference {
  final String originId;
  final String destinationId;
  final OptimizationObjective objective;
  final String referenceAlgorithm;
  final String corridorKey;
  final List<String> selectedGeometryIds;
  final double referenceCost;

  TrafficOdReference({
    required this.originId,
    required this.destinationId,
    required this.objective,
    required this.referenceAlgorithm,
    required this.corridorKey,
    required List<String> selectedGeometryIds,
    required this.referenceCost,
  }) : selectedGeometryIds = List.unmodifiable(selectedGeometryIds);

  factory TrafficOdReference.fromJson(Map<String, dynamic> json) {
    return TrafficOdReference(
      originId: json['origin_id'] as String,
      destinationId: json['destination_id'] as String,
      objective: OptimizationObjective.values.byName(
        json['objective'] as String,
      ),
      referenceAlgorithm: json['reference_algorithm'] as String,
      corridorKey: json['corridor_key'] as String,
      selectedGeometryIds: List<String>.from(
        json['selected_geometry_ids'] as List,
      ),
      referenceCost: (json['reference_cost'] as num).toDouble(),
    );
  }

  String get key => '$originId|$destinationId|${objective.name}';
}

class DynamicTrafficPlan {
  final String originId;
  final String destinationId;
  final OptimizationObjective objective;
  final DynamicTrafficScenario scenario;
  final List<String> selectedGeometryIds;
  final List<TrafficAffectedGeometry> affectedGeometries;
  final Map<String, double> affectedEdgeRatios;

  DynamicTrafficPlan({
    required this.originId,
    required this.destinationId,
    required this.objective,
    required this.scenario,
    required List<String> selectedGeometryIds,
    required List<TrafficAffectedGeometry> affectedGeometries,
  }) : selectedGeometryIds = List.unmodifiable(selectedGeometryIds),
       affectedGeometries = List.unmodifiable(affectedGeometries),
       affectedEdgeRatios = Map.unmodifiable({
         for (final geometry in affectedGeometries)
           for (final edgeId in geometry.stateEdgeIds)
             edgeId: geometry.affectedRatio,
       }) {
    if (scenario.isNormal &&
        (this.selectedGeometryIds.isNotEmpty ||
            this.affectedGeometries.isNotEmpty)) {
      throw const FormatException('Normal scenario cannot affect edges');
    }
  }

  bool get isNormal => scenario.isNormal;

  bool get isClosure => scenario.closed;

  int get affectedEdgeCount => affectedEdgeRatios.length;

  int get affectedGeometryCount => affectedGeometries.length;

  Set<String> get affectedEdgeIds => Set.unmodifiable(affectedEdgeRatios.keys);

  Set<String> get affectedGeometryIds => Set.unmodifiable(
    affectedGeometries.map((geometry) => geometry.geometryId),
  );

  Set<String> get affectedRouteIds =>
      Set.unmodifiable(affectedGeometries.map((geometry) => geometry.routeId));

  bool affectsEdge(String edgeId) => affectedEdgeRatios.containsKey(edgeId);

  double ratioForEdge(String edgeId) => affectedEdgeRatios[edgeId] ?? 0;

  bool closesEdge(String edgeId) => isClosure && affectsEdge(edgeId);

  double factorForEdge(String edgeId) {
    return 1 + ratioForEdge(edgeId) * (scenario.factor - 1);
  }

  double adjustedTime(GraphEdge edge) {
    if (closesEdge(edge.id)) {
      return double.infinity;
    }

    if (!edge.isRide || !affectsEdge(edge.id)) {
      return edge.costTime;
    }

    return edge.normalTimeMinutes * factorForEdge(edge.id);
  }
}
