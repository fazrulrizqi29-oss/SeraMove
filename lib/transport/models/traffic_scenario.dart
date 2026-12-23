class TrafficScenario {
  final List<String> affectedOriginalEdgeIds;
  final List<String> affectedStateEdgeIds;
  final String? graphStructure;
  final String id;
  final String name;
  final double factor;
  final bool closed;
  final List<String> affectedEdgeIds;
  final List<String> affectedSourceEdgeIds;
  final String scope;
  final String source;
  final String validationStatus;

  const TrafficScenario({
    this.affectedOriginalEdgeIds = const [],
    this.affectedStateEdgeIds = const [],
    this.graphStructure,
    required this.id,
    required this.name,
    required this.factor,
    required this.closed,
    required this.affectedEdgeIds,
    required this.affectedSourceEdgeIds,
    required this.scope,
    required this.source,
    required this.validationStatus,
  });

  factory TrafficScenario.fromJson(Map<String, dynamic> json) {
    return TrafficScenario(
      affectedOriginalEdgeIds: List<String>.unmodifiable(
        (json['affected_original_edge_ids'] as List? ?? const [])
            .cast<String>(),
      ),
      affectedStateEdgeIds: List<String>.unmodifiable(
        (json['affected_state_edge_ids'] as List? ?? const []).cast<String>(),
      ),
      graphStructure: json['graph_structure'] as String?,
      id: json['scenario_id'] as String,
      name: json['name'] as String,
      factor: (json['factor'] as num).toDouble(),
      closed: json['closed'] as bool,
      affectedEdgeIds: List<String>.unmodifiable(
        (json['affected_edge_ids'] as List).cast<String>(),
      ),
      affectedSourceEdgeIds: List<String>.unmodifiable(
        (json['affected_source_edge_ids'] as List).cast<String>(),
      ),
      scope: json['scope'] as String,
      source: json['source'] as String,
      validationStatus: json['validation_status'] as String,
    );
  }

  bool affectsEdge(String edgeId) {
    return affectedEdgeIds.contains(edgeId);
  }

  bool get isStateExpanded => graphStructure == 'state_expanded';

  bool get hasStateEdgeMapping => affectedStateEdgeIds.isNotEmpty;

  Set<String> get effectiveAffectedEdgeIds => Set<String>.unmodifiable(
    isStateExpanded || hasStateEdgeMapping
        ? affectedStateEdgeIds
        : affectedEdgeIds,
  );

  bool affectsOriginalEdge(String edgeId) =>
      affectedOriginalEdgeIds.contains(edgeId);

  bool affectsStateEdge(String edgeId) =>
      effectiveAffectedEdgeIds.contains(edgeId);
}
