class GraphNode {
  final String id;
  final String nodeType;
  final String? locationId;
  final String name;
  final double latitude;
  final double longitude;
  final String? routeId;
  final String? direction;

  final String? originalNodeId;
  final String? journeyState;

  const GraphNode({
    required this.id,
    required this.nodeType,
    required this.locationId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.routeId,
    required this.direction,
    this.originalNodeId,
    this.journeyState,
  });

  factory GraphNode.fromJson(Map<String, dynamic> json) {
    return GraphNode(
      id: json['graph_node_id'] as String,
      nodeType: json['node_type'] as String,
      locationId: json['location_id'] as String?,
      name: json['name'] as String? ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      routeId: json['route_id'] as String?,
      direction: json['direction'] as String?,
      originalNodeId: json['original_node_id'] as String?,
      journeyState: json['journey_state'] as String?,
    );
  }

  bool get isOrigin => nodeType == 'origin';

  bool get isDestination => nodeType == 'destination';

  bool get isWaiting => nodeType == 'waiting';

  bool get isOnboard => nodeType == 'onboard';

  bool get isAlighting => nodeType == 'alighting';

  bool get isNewlyBoarded => isOnboard && journeyState == 'NEWLY_BOARDED';

  bool get isRidden => isOnboard && journeyState == 'RIDDEN';

  bool get isUnchanged => journeyState == 'UNCHANGED';

  bool get hasJourneyState => journeyState != null && journeyState!.isNotEmpty;

  bool get hasOriginalNodeReference =>
      originalNodeId != null && originalNodeId!.isNotEmpty;

  String get baseNodeId => hasOriginalNodeReference ? originalNodeId! : id;
}
