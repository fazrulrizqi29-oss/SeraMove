import '../models/graph_edge.dart';
import '../models/graph_node.dart';
import '../repositories/graph_repository.dart';

/// Resolver global untuk menerjemahkan ID lokasi, ID simpul, ID segmen, dan
/// kode geometri menjadi nama lokasi serta deskripsi segmen perjalanan yang
/// mudah dipahami pengguna.
///
/// Sumber utama nama lokasi adalah `locations.json` melalui relasi
/// `location_id`. Atribut `original_name` tidak pernah dipakai untuk tampilan.
class RouteDisplayResolver {
  static const Map<String, String> legacyTrafficLightNames = {
    'Lampu Lalu Lintas 01': 'Simpang Warung Pojok',
    'Lampu Lalu Lintas 02': 'Simpang Ciceri',
    'Lampu Lalu Lintas 03': 'Simpang Pisang Mas',
    'Lampu Lalu Lintas 04': 'Simpang Alun-Alun',
    'Lampu Lalu Lintas 05': 'Simpang Sumur Pecung',
    'Lampu Lalu Lintas 06': 'Simpang Alun-Alun',
    'Lampu Lalu Lintas 07': 'Simpang Alun-Alun',
    'Lampu Lalu Lintas 08': 'Simpang Pisang Mas',
    'Lampu Lalu Lintas 09': 'Simpang Ciceri',
    'Lampu Lalu Lintas 10': 'Simpang Sumur Pecung',
    'Lampu Lalu Lintas 13': 'Simpang Warung Pojok',
    'Lampu Lalu Lintas 14': 'Simpang Alun-Alun',
  };

  final GraphRepository repository;
  Map<String, GraphEdge>? _geometryEdgeIndex;

  RouteDisplayResolver(this.repository);

  static String normalizeLocationName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    return legacyTrafficLightNames[trimmed] ?? trimmed;
  }

  String locationNameForLocationId(String? locationId) {
    if (locationId == null || locationId.isEmpty) {
      return '';
    }
    final location = repository.getLocation(locationId);
    if (location == null) {
      return '';
    }
    return normalizeLocationName(location.name);
  }

  String locationNameForNode(GraphNode? node) {
    if (node == null) {
      return 'Lokasi tidak diketahui';
    }

    // Prioritaskan locations.json melalui location_id.
    final fromLocation = locationNameForLocationId(node.locationId);
    if (fromLocation.isNotEmpty) {
      return fromLocation;
    }

    final fromNode = normalizeLocationName(node.name);
    if (fromNode.isNotEmpty) {
      return fromNode;
    }

    return 'Lokasi tidak diketahui';
  }

  String locationNameForNodeId(String nodeId) {
    return locationNameForNode(repository.getNode(nodeId));
  }

  /// Mengembalikan nama segmen perjalanan dalam format:
  /// - `Nama tempat asal → Nama tempat tujuan` untuk segmen perjalanan berbeda lokasi.
  /// - Deskripsi aktivitas bahasa Indonesia untuk aktivitas pada lokasi yang sama.
  String segmentNameForEdge(GraphEdge edge) {
    final fromName = locationNameForNodeId(edge.sourceNodeId);
    final toName = locationNameForNodeId(edge.targetNodeId);
    final routeId = edge.routeId?.trim() ?? '';
    final sameLocation = fromName == toName;

    if (edge.isBoarding) {
      return routeId.isNotEmpty
          ? 'Naik angkot trayek $routeId di $fromName'
          : 'Naik angkot di $fromName';
    }

    if (edge.isAlighting) {
      final place = sameLocation ? fromName : toName;
      return routeId.isNotEmpty
          ? 'Turun angkot trayek $routeId di $place'
          : 'Turun angkot di $place';
    }

    if (edge.isTransfer) {
      return sameLocation
          ? 'Berpindah trayek di $fromName'
          : 'Berpindah trayek ($fromName → $toName)';
    }

    if (edge.isAccess || edge.isEgress) {
      return 'Berjalan kaki menuju $toName';
    }

    if (edge.isRide) {
      if (sameLocation) {
        return routeId.isNotEmpty
            ? 'Perjalanan angkot trayek $routeId di $fromName'
            : 'Perjalanan angkot di $fromName';
      }
      return '$fromName → $toName';
    }

    return sameLocation ? fromName : '$fromName → $toName';
  }

  /// Label aktivitas informatif untuk baris tabel perhitungan.
  String segmentActivityLabel(GraphEdge edge) {
    final routeId = edge.routeId?.trim() ?? '';
    final baseLabel = segmentNameForEdge(edge);

    if (edge.isRide && routeId.isNotEmpty) {
      final fromName = locationNameForNodeId(edge.sourceNodeId);
      final toName = locationNameForNodeId(edge.targetNodeId);
      if (fromName != toName) {
        return 'Perjalanan angkot trayek $routeId ($baseLabel)';
      }
    }

    return baseLabel;
  }

  String segmentNameForEdgeId(String edgeId) {
    final edge = repository.getEdge(edgeId);
    if (edge == null) {
      return 'Segmen perjalanan';
    }
    return segmentNameForEdge(edge);
  }

  Map<String, GraphEdge> _ensureGeometryIndex() {
    final existing = _geometryEdgeIndex;
    if (existing != null) {
      return existing;
    }

    final index = <String, GraphEdge>{};
    for (final edge in repository.edges.values) {
      index.putIfAbsent(edge.geometryReferenceId, () => edge);
    }
    _geometryEdgeIndex = index;
    return index;
  }

  String segmentNameForGeometryId(String geometryId) {
    final edge = _ensureGeometryIndex()[geometryId];
    if (edge == null) {
      return 'Segmen perjalanan';
    }
    return segmentNameForEdge(edge);
  }

  String transferLocationLabel(String nodeId, String algorithm) {
    final name = locationNameForNodeId(nodeId);
    return 'Perpindahan angkot di $name ($algorithm)';
  }

  List<String> journeySegmentLabels(Iterable<GraphEdge> edges) {
    return List.unmodifiable(edges.map(segmentNameForEdge));
  }

  List<String> uniqueGeometrySegmentLabels(Iterable<String> geometryIds) {
    final seen = <String>{};
    final labels = <String>[];
    for (final id in geometryIds) {
      final label = segmentNameForGeometryId(id);
      if (seen.add(label)) {
        labels.add(label);
      }
    }
    return List.unmodifiable(labels);
  }
}
