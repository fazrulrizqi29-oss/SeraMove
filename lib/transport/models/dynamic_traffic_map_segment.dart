import 'package:latlong2/latlong.dart';

class DynamicTrafficMapSegment {
  final String geometryId;
  final String routeId;
  final String direction;
  final List<LatLng> points;
  final double affectedRatio;
  final double? effectiveFactor;
  final bool closed;
  final bool isSelectedSeed;

  DynamicTrafficMapSegment({
    required this.geometryId,
    required this.routeId,
    required this.direction,
    required List<LatLng> points,
    required this.affectedRatio,
    required this.effectiveFactor,
    required this.closed,
    required this.isSelectedSeed,
  }) : points = List.unmodifiable(points);

  bool get isPartial => affectedRatio < 1.0;

  bool get hasGeometry => points.length >= 2;

  LatLng get markerPoint => points[points.length ~/ 2];
}
