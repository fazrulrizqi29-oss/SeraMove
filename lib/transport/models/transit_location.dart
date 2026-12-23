class TransitLocation {
  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final String category;
  final bool transportCovered;
  final String verificationStatus;
  final String operationalStatus;

  final String? explicitOriginNodeId;
  final String? explicitDestinationNodeId;

  final Map<String, dynamic> additionalMetadata;

  const TransitLocation({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.category,
    required this.transportCovered,
    required this.verificationStatus,
    required this.operationalStatus,
    this.explicitOriginNodeId,
    this.explicitDestinationNodeId,
    this.additionalMetadata = const {},
  });

  factory TransitLocation.fromJson(Map<String, dynamic> json) {
    return TransitLocation(
      id: json['id'] as String,
      name: json['name'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      category: json['category'] as String? ?? '',
      transportCovered: json['transport_covered'] as bool,
      verificationStatus: json['verification_status'] as String? ?? '',
      operationalStatus: json['operational_status'] as String? ?? '',
      explicitOriginNodeId: json['origin_node_id'] as String?,
      explicitDestinationNodeId: json['destination_node_id'] as String?,
      additionalMetadata: Map<String, dynamic>.unmodifiable(json),
    );
  }

  String? _metadataText(String key) {
    final value = additionalMetadata[key];

    if (value is! String || value.trim().isEmpty) {
      return null;
    }

    return value.trim();
  }

  String? get locationGroupId => _metadataText('location_group_id');

  String? get locationGroupName => _metadataText('location_group_name');

  String? get originalName => _metadataText('original_name');

  String? get nameSource => _metadataText('name_source');

  bool get isGrouped => locationGroupId != null;

  String get groupDisplayName => locationGroupName ?? name;

  String get accessPointLabel => 'Titik akses $id';

  String get displayName => isGrouped ? '$groupDisplayName ($id)' : name;

  bool matchesSearch(String query) {
    final keyword = query.trim().toLowerCase();

    if (keyword.isEmpty) {
      return true;
    }

    final searchable = [
      id,
      name,
      category,
      displayName,
      accessPointLabel,
      locationGroupId ?? '',
      locationGroupName ?? '',
      originalName ?? '',
    ];

    return searchable.any((value) => value.toLowerCase().contains(keyword));
  }

  String get originNodeId {
    final value = explicitOriginNodeId;

    if (value != null && value.trim().isNotEmpty) {
      return value;
    }

    return 'ORIGIN_$id';
  }

  String get destinationNodeId {
    final value = explicitDestinationNodeId;

    if (value != null && value.trim().isNotEmpty) {
      return value;
    }

    return 'DEST_$id';
  }

  bool get hasExplicitNodeReferences =>
      explicitOriginNodeId != null &&
      explicitOriginNodeId!.trim().isNotEmpty &&
      explicitDestinationNodeId != null &&
      explicitDestinationNodeId!.trim().isNotEmpty;
}
