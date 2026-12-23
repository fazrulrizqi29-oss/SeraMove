import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../algorithms/road_geometries.dart';
import '../algorithms/route_engine.dart';
import '../app.dart';

const Color graphNormalBlue = Color(0xFF2563EB);
const Color ucsRouteGreen = Color(0xFF16A34A);
const Color greedyRoutePurple = Color(0xFF9333EA);
const Color evalOrange = Color(0xFFF59E0B);
const Color unselectedGrey = Color(0xFFCBD5E1);
const Color idleNodeGrey = Color(0xFF64748B);

enum _NodeLabelSide { above, below, left, right }

String formatDistanceKm(double km) {
  return '${km.toStringAsFixed(2)} km';
}

String formatDurationMicros(int micros) {
  if (micros < 1000) {
    return '$micros Âµs';
  }
  return '${(micros / 1000).toStringAsFixed(2)} ms';
}

IconData iconForNode(String nodeId) {
  switch (nodeId) {
    case 'RAU':
      return Icons.storefront;
    case 'ALN':
      return Icons.account_balance;
    case 'MCD':
      return Icons.fastfood;
    case 'KKL':
      return Icons.restaurant;
    case 'MOS':
      return Icons.shopping_bag;
    case 'RSB':
    case 'RSK':
      return Icons.local_hospital;
    case 'PAS':
      return Icons.gavel;
    case 'STY':
      return Icons.sports_soccer;
    default:
      return Icons.location_on;
  }
}

_NodeLabelSide _labelSideForNode(String nodeId) {
  switch (nodeId) {
    case 'ALN':
    case 'KKL':
      return _NodeLabelSide.left;
    case 'STY':
    case 'MOS':
      return _NodeLabelSide.right;
    case 'RAU':
    case 'RSK':
    case 'MCD':
      return _NodeLabelSide.above;
    case 'RSB':
    case 'PAS':
      return _NodeLabelSide.below;
    default:
      return _NodeLabelSide.above;
  }
}

/// Hybrid WebGIS OpenStreetMap visualization using real Kota Serang coordinates,
/// street-following OSRM edge geometries, 11 circular grey markers, blue branching lines, and bottom legend.
class TransitMapView extends StatelessWidget {
  final MapController mapController;
  final bool isCompareMode;
  final String originName;
  final String destinationName;

  // Primary route (UCS or Greedy in single mode; UCS in Compare mode)
  final RouteResult primaryRoute;
  final SearchStep? primaryStep;
  final bool primarySearching;
  final bool primaryShowFinal;

  // Secondary route (Greedy in Compare mode)
  final RouteResult? secondaryRoute;
  final SearchStep? secondaryStep;
  final bool secondarySearching;
  final bool secondaryShowFinal;

  final double busProgress;
  final double? secondaryBusProgress;
  final double pulseProgress;
  final ValueChanged<GraphNode>? onNodeTap;

  const TransitMapView({
    super.key,
    required this.mapController,
    required this.isCompareMode,
    required this.originName,
    required this.destinationName,
    required this.primaryRoute,
    required this.primaryStep,
    required this.primarySearching,
    required this.primaryShowFinal,
    this.secondaryRoute,
    this.secondaryStep,
    this.secondarySearching = false,
    this.secondaryShowFinal = false,
    required this.busProgress,
    this.secondaryBusProgress,
    this.pulseProgress = 0.0,
    this.onNodeTap,
  });

  static void focusCameraOnGraph(
    MapController controller, [
    RouteResult? route,
  ]) {
    final sourceNodes = (route != null && route.path.length >= 2)
        ? route.path
        : RouteEngine.nodes;

    if (sourceNodes.isEmpty) return;

    final points = sourceNodes
        .map((node) => LatLng(node.latitude, node.longitude))
        .toList();

    try {
      controller.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.fromLTRB(100, 75, 100, 95),
          maxZoom: 15.0,
        ),
      );
    } catch (_) {
      // Map controller belum siap.
    }
  }

  static List<LatLng> _edgePoints(String fromId, String toId) {
    final from = RouteEngine.findNodeById(fromId);
    final to = RouteEngine.findNodeById(toId);
    return RoadGeometries.pointsBetween(
      fromId,
      toId,
      LatLng(from.latitude, from.longitude),
      LatLng(to.latitude, to.longitude),
    );
  }

  static List<LatLng> _routePoints(List<GraphNode> path) {
    if (path.isEmpty) return const [];
    if (path.length == 1) {
      return [LatLng(path.first.latitude, path.first.longitude)];
    }

    final pts = <LatLng>[];
    for (var i = 0; i < path.length - 1; i++) {
      final seg = _edgePoints(path[i].id, path[i + 1].id);
      if (i == 0) {
        pts.addAll(seg);
      } else {
        pts.addAll(seg.skip(1));
      }
    }
    return pts;
  }

  /// Applies a small perpendicular visual offset (without modifying node or graph data)
  /// so UCS and Greedy routes remain simultaneously readable when sharing streets.
  static List<LatLng> _offsetPolylinePoints(
    List<LatLng> pts,
    double offsetDeg,
  ) {
    if (pts.length < 2 || offsetDeg == 0) return pts;
    final out = <LatLng>[];
    for (var i = 0; i < pts.length; i++) {
      final prev = i > 0 ? pts[i - 1] : pts[i];
      final next = i < pts.length - 1 ? pts[i + 1] : pts[i];
      final dx = next.longitude - prev.longitude;
      final dy = next.latitude - prev.latitude;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len <= 0) {
        out.add(pts[i]);
      } else {
        final nx = -dy / len;
        final ny = dx / len;
        out.add(
          LatLng(
            pts[i].latitude + ny * offsetDeg,
            pts[i].longitude + nx * offsetDeg,
          ),
        );
      }
    }
    return out;
  }

  static final Map<String, LatLng> _cachedEdgeLabelPositions =
      _computeEdgeLabelPositions();

  static Map<String, LatLng> _computeEdgeLabelPositions() {
    final result = <String, LatLng>{};
    final occupied = RouteEngine.nodes
        .map((n) => LatLng(n.latitude, n.longitude))
        .toList();

    for (final edge in RouteEngine.edges) {
      final pts = _edgePoints(edge.from, edge.to);
      final key = '${edge.from}-${edge.to}';

      final candidates = <LatLng>[];
      if (pts.length >= 2) {
        final midIdx = pts.length ~/ 2;
        for (final idx in {
          midIdx,
          (pts.length * 0.4).floor().clamp(0, pts.length - 1),
          (pts.length * 0.6).floor().clamp(0, pts.length - 1),
        }) {
          final base = pts[idx];
          candidates.add(base);
          candidates.add(LatLng(base.latitude + 0.00055, base.longitude));
          candidates.add(LatLng(base.latitude - 0.00055, base.longitude));
          candidates.add(LatLng(base.latitude, base.longitude + 0.00055));
          candidates.add(LatLng(base.latitude, base.longitude - 0.00055));
        }
      }

      var best = candidates.first;
      var bestMinDist = -1.0;

      for (final candidate in candidates) {
        var minDist = double.infinity;
        for (final point in occupied) {
          final dLat = candidate.latitude - point.latitude;
          final dLng = candidate.longitude - point.longitude;
          final dist = math.sqrt(dLat * dLat + dLng * dLng);
          if (dist < minDist) minDist = dist;
        }
        if (minDist > bestMinDist) {
          bestMinDist = minDist;
          best = candidate;
        }
      }

      result[key] = best;
      occupied.add(best);
    }

    return result;
  }

  LatLng _busPositionFor(RouteResult route, double progress) {
    final pts = _routePoints(route.path);
    if (pts.isEmpty) {
      return const LatLng(-6.1315, 106.1705);
    }
    if (pts.length == 1) {
      return pts.first;
    }

    var totalLen = 0.0;
    final segLens = <double>[];
    for (var i = 0; i < pts.length - 1; i++) {
      final dLat = pts[i + 1].latitude - pts[i].latitude;
      final dLng = pts[i + 1].longitude - pts[i].longitude;
      final len = math.sqrt(dLat * dLat + dLng * dLng);
      segLens.add(len);
      totalLen += len;
    }

    if (totalLen <= 0) return pts.first;

    var target = progress.clamp(0.0, 1.0) * totalLen;
    for (var i = 0; i < segLens.length; i++) {
      final len = segLens[i];
      if (target <= len || i == segLens.length - 1) {
        final t = len > 0 ? (target / len).clamp(0.0, 1.0) : 0.0;
        return LatLng(
          pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * t,
          pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * t,
        );
      }
      target -= len;
    }

    return pts.last;
  }

  bool _edgeMatches(GraphEdge a, GraphEdge b) {
    return (a.from == b.from && a.to == b.to) ||
        (a.from == b.to && a.to == b.from);
  }

  bool _isEdgeOnPath(GraphEdge edge, List<GraphNode> path) {
    for (var i = 0; i < path.length - 1; i++) {
      final u = path[i].id;
      final v = path[i + 1].id;
      if ((edge.from == u && edge.to == v) ||
          (edge.from == v && edge.to == u)) {
        return true;
      }
    }
    return false;
  }

  Polyline _styledRoadPolyline({
    required List<LatLng> points,
    required Color color,
    double strokeWidth = 4.5,
    double borderStrokeWidth = 1.6,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return Polyline(
      points: points,
      strokeWidth: strokeWidth,
      color: color,
      borderStrokeWidth: borderStrokeWidth,
      borderColor: Colors.white,
      pattern: pattern,
      strokeCap: StrokeCap.round,
      strokeJoin: StrokeJoin.round,
    );
  }

  List<Polyline> _buildPolylines() {
    final polylines = <Polyline>[];
    final hasAnyProgress =
        primarySearching ||
        secondarySearching ||
        primaryShowFinal ||
        secondaryShowFinal ||
        primaryStep != null ||
        secondaryStep != null;

    // 1. Base graph edges: biru (#2563EB) saat idle, abu-abu (#CBD5E1) saat evaluasi/hasil.
    final baseColor = hasAnyProgress ? unselectedGrey : graphNormalBlue;
    for (final edge in RouteEngine.edges) {
      polylines.add(
        _styledRoadPolyline(
          points: _edgePoints(edge.from, edge.to),
          color: baseColor,
          strokeWidth: 4.5,
          borderStrokeWidth: 1.5,
        ),
      );
    }

    // 2. Previously explored edges during search.
    if (primaryStep != null) {
      for (final edge in primaryStep!.exploredEdges) {
        polylines.add(
          _styledRoadPolyline(
            points: _edgePoints(edge.from, edge.to),
            color: isCompareMode
                ? ucsRouteGreen.withValues(alpha: 0.45)
                : evalOrange.withValues(alpha: 0.55),
            strokeWidth: 4.5,
            borderStrokeWidth: 1.2,
          ),
        );
      }
    }

    if (isCompareMode && secondaryStep != null) {
      for (final edge in secondaryStep!.exploredEdges) {
        polylines.add(
          _styledRoadPolyline(
            points: _offsetPolylinePoints(
              _edgePoints(edge.from, edge.to),
              0.00010,
            ),
            color: greedyRoutePurple.withValues(alpha: 0.45),
            strokeWidth: 4.0,
            borderStrokeWidth: 0,
            pattern: StrokePattern.dashed(segments: const [8, 6]),
          ),
        );
      }
    }

    // 3. Final routes (UCS: hijau #16A34A, Greedy: ungu #9333EA).
    final bothFinalVisible =
        isCompareMode &&
        primaryShowFinal &&
        secondaryShowFinal &&
        primaryRoute.path.length >= 2 &&
        secondaryRoute != null &&
        secondaryRoute!.path.length >= 2;

    if (primaryShowFinal && primaryRoute.path.length >= 2) {
      final primaryColor = primaryRoute.algorithm == 'Greedy'
          ? greedyRoutePurple
          : ucsRouteGreen;
      final pts = _routePoints(primaryRoute.path);
      polylines.add(
        _styledRoadPolyline(
          points: bothFinalVisible ? _offsetPolylinePoints(pts, -0.00013) : pts,
          color: primaryColor,
          strokeWidth: 5.0,
          borderStrokeWidth: 2.0,
        ),
      );
    }

    if (isCompareMode &&
        secondaryShowFinal &&
        secondaryRoute != null &&
        secondaryRoute!.path.length >= 2) {
      final pts = _routePoints(secondaryRoute!.path);
      polylines.add(
        _styledRoadPolyline(
          points: bothFinalVisible ? _offsetPolylinePoints(pts, 0.00013) : pts,
          color: greedyRoutePurple,
          strokeWidth: 5.0,
          borderStrokeWidth: 2.0,
        ),
      );
    }

    // 4. Edges actively being evaluated in the current step (oranye #F59E0B).
    if (primarySearching && primaryStep != null) {
      for (final edge in primaryStep!.currentEdges) {
        polylines.add(
          _styledRoadPolyline(
            points: _edgePoints(edge.from, edge.to),
            color: evalOrange,
            strokeWidth: 5.2,
            borderStrokeWidth: 1.8,
          ),
        );
      }
    }

    if (isCompareMode && secondarySearching && secondaryStep != null) {
      for (final edge in secondaryStep!.currentEdges) {
        polylines.add(
          _styledRoadPolyline(
            points: _offsetPolylinePoints(
              _edgePoints(edge.from, edge.to),
              0.00011,
            ),
            color: evalOrange,
            strokeWidth: 4.8,
            borderStrokeWidth: 1.5,
            pattern: StrokePattern.dashed(segments: const [8, 5]),
          ),
        );
      }
    }

    return polylines;
  }

  List<Marker> _buildEdgeDistanceMarkers() {
    final markers = <Marker>[];

    for (final edge in RouteEngine.edges) {
      final key = '${edge.from}-${edge.to}';
      final position = _cachedEdgeLabelPositions[key]!;

      final onPrimaryFinal =
          primaryShowFinal && _isEdgeOnPath(edge, primaryRoute.path);
      final onSecondaryFinal =
          isCompareMode &&
          secondaryShowFinal &&
          secondaryRoute != null &&
          _isEdgeOnPath(edge, secondaryRoute!.path);
      final isCurrentPrimary =
          primarySearching &&
          (primaryStep?.currentEdges.any((e) => _edgeMatches(e, edge)) ??
              false);
      final isCurrentSecondary =
          isCompareMode &&
          secondarySearching &&
          (secondaryStep?.currentEdges.any((e) => _edgeMatches(e, edge)) ??
              false);
      final exploredPrimary =
          primaryStep?.exploredEdges.any((e) => _edgeMatches(e, edge)) ?? false;
      final exploredSecondary =
          isCompareMode &&
          (secondaryStep?.exploredEdges.any((e) => _edgeMatches(e, edge)) ??
              false);

      Color borderColor = graphNormalBlue.withValues(alpha: 0.55);
      Color textColor = darkNavy;
      if (isCurrentPrimary || isCurrentSecondary) {
        borderColor = evalOrange;
        textColor = Colors.orange.shade900;
      } else if (onPrimaryFinal && onSecondaryFinal) {
        borderColor = ucsRouteGreen;
        textColor = ucsRouteGreen;
      } else if (onPrimaryFinal) {
        borderColor = primaryRoute.algorithm == 'Greedy'
            ? greedyRoutePurple
            : ucsRouteGreen;
        textColor = borderColor;
      } else if (onSecondaryFinal) {
        borderColor = greedyRoutePurple;
        textColor = greedyRoutePurple;
      } else if (exploredPrimary || exploredSecondary) {
        borderColor = evalOrange.withValues(alpha: 0.75);
        textColor = Colors.orange.shade900;
      }

      markers.add(
        Marker(
          point: position,
          width: 48,
          height: 22,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: const [
                  BoxShadow(color: Colors.black12, blurRadius: 2),
                ],
              ),
              child: Text(
                formatDistanceKm(edge.distance),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return markers;
  }

  Widget _buildNodeCircle({
    required GraphNode node,
    required Color fillColor,
    required Color iconColor,
    required Color borderColor,
    required bool isCurrent,
    required bool isEndpoint,
  }) {
    final pulseFactor = isCurrent
        ? 0.5 - 0.5 * math.cos(pulseProgress * 2 * math.pi)
        : 0.0;
    final baseSize = isCurrent || isEndpoint ? 34.0 : 30.0;
    final haloSize = baseSize + 10.0 + pulseFactor * 8.0;

    return Tooltip(
      message: '${node.id} â€” ${node.name} (${node.description})',
      child: GestureDetector(
        onTap: onNodeTap != null ? () => onNodeTap!(node) : null,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (isCurrent)
                Container(
                  width: haloSize,
                  height: haloSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: evalOrange.withValues(
                      alpha: 0.25 + 0.2 * (1.0 - pulseFactor),
                    ),
                    border: Border.all(color: evalOrange, width: 2),
                  ),
                ),
              Container(
                width: baseSize,
                height: baseSize,
                decoration: BoxDecoration(
                  color: fillColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isCurrent ? evalOrange : borderColor,
                    width: isCurrent ? 2.6 : 2,
                  ),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 4),
                  ],
                ),
                child: Icon(
                  iconForNode(node.id),
                  color: iconColor,
                  size: isCurrent || isEndpoint ? 17 : 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNodeLabelPill(
    GraphNode node,
    Color accentColor,
    bool isCurrent,
  ) {
    return GestureDetector(
      onTap: onNodeTap != null ? () => onNodeTap!(node) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: isCurrent
              ? Colors.amber.shade50
              : Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isCurrent ? evalOrange : accentColor.withValues(alpha: 0.55),
            width: isCurrent ? 1.3 : 1.0,
          ),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
        ),
        child: Text(
          node.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: isCurrent ? Colors.orange.shade900 : darkNavy,
          ),
        ),
      ),
    );
  }

  List<Marker> _buildNodeAndBusMarkers() {
    final markers = <Marker>[];
    final hasAnyProgress =
        primarySearching ||
        secondarySearching ||
        primaryShowFinal ||
        secondaryShowFinal ||
        primaryStep != null ||
        secondaryStep != null;
    final primaryPathIds = primaryShowFinal
        ? primaryRoute.path.map((n) => n.id).toSet()
        : <String>{};
    final secondaryPathIds =
        isCompareMode && secondaryShowFinal && secondaryRoute != null
        ? secondaryRoute!.path.map((n) => n.id).toSet()
        : <String>{};

    for (final node in RouteEngine.nodes) {
      final isOrigin = node.name == originName;
      final isDestination = node.name == destinationName;

      final isCurrentPrimary =
          primarySearching && primaryStep?.currentNodeId == node.id;
      final isCurrentSecondary =
          isCompareMode &&
          secondarySearching &&
          secondaryStep?.currentNodeId == node.id;
      final isCurrent = isCurrentPrimary || isCurrentSecondary;

      final isFrontierPrimary =
          primaryStep?.frontierIds.contains(node.id) ?? false;
      final isFrontierSecondary =
          isCompareMode &&
          (secondaryStep?.frontierIds.contains(node.id) ?? false);
      final isFrontier = isFrontierPrimary || isFrontierSecondary;

      final isVisitedPrimary =
          primaryStep?.visitedIds.contains(node.id) ?? false;
      final isVisitedSecondary =
          isCompareMode &&
          (secondaryStep?.visitedIds.contains(node.id) ?? false);
      final isVisited = isVisitedPrimary || isVisitedSecondary;

      final onPrimaryPath = primaryPathIds.contains(node.id);
      final onSecondaryPath = secondaryPathIds.contains(node.id);

      Color fillColor;
      Color iconColor;
      Color borderColor;

      if (!hasAnyProgress) {
        fillColor = idleNodeGrey;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (isOrigin) {
        fillColor = ucsRouteGreen;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (isDestination) {
        fillColor = Colors.red.shade600;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (isCurrent) {
        fillColor = evalOrange;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (onPrimaryPath) {
        fillColor = primaryRoute.algorithm == 'Greedy'
            ? greedyRoutePurple
            : ucsRouteGreen;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (onSecondaryPath) {
        fillColor = greedyRoutePurple;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (isFrontier) {
        fillColor = greedyRoutePurple;
        iconColor = Colors.white;
        borderColor = Colors.white;
      } else if (isVisited) {
        fillColor = Colors.lightBlue.shade100;
        iconColor = graphNormalBlue;
        borderColor = Colors.lightBlue.shade400;
      } else {
        fillColor = idleNodeGrey;
        iconColor = Colors.white;
        borderColor = Colors.white;
      }

      final accentColor = !hasAnyProgress
          ? idleNodeGrey
          : isOrigin
          ? ucsRouteGreen
          : isDestination
          ? Colors.red.shade600
          : (fillColor == idleNodeGrey ? idleNodeGrey : fillColor);

      final circle = _buildNodeCircle(
        node: node,
        fillColor: fillColor,
        iconColor: iconColor,
        borderColor: borderColor,
        isCurrent: isCurrent,
        isEndpoint: isOrigin || isDestination,
      );
      final pill = _buildNodeLabelPill(node, accentColor, isCurrent);
      final side = _labelSideForNode(node.id);

      late final double markerWidth;
      late final double markerHeight;
      late final Widget markerChild;

      switch (side) {
        case _NodeLabelSide.above:
          markerWidth = 175;
          markerHeight = 78;
          markerChild = Stack(
            alignment: Alignment.center,
            children: [
              circle,
              Positioned(top: 1, left: 4, right: 4, child: Center(child: pill)),
            ],
          );
        case _NodeLabelSide.below:
          markerWidth = 175;
          markerHeight = 78;
          markerChild = Stack(
            alignment: Alignment.center,
            children: [
              circle,
              Positioned(
                bottom: 1,
                left: 4,
                right: 4,
                child: Center(child: pill),
              ),
            ],
          );
        case _NodeLabelSide.left:
          markerWidth = 220;
          markerHeight = 54;
          markerChild = Stack(
            alignment: Alignment.center,
            children: [
              circle,
              Positioned(
                left: 2,
                right: 108,
                child: Align(alignment: Alignment.centerRight, child: pill),
              ),
            ],
          );
        case _NodeLabelSide.right:
          markerWidth = 220;
          markerHeight = 54;
          markerChild = Stack(
            alignment: Alignment.center,
            children: [
              circle,
              Positioned(
                left: 108,
                right: 2,
                child: Align(alignment: Alignment.centerLeft, child: pill),
              ),
            ],
          );
      }

      markers.add(
        Marker(
          point: LatLng(node.latitude, node.longitude),
          width: markerWidth,
          height: markerHeight,
          child: markerChild,
        ),
      );
    }

    if (primaryShowFinal && primaryRoute.found) {
      final busColor = primaryRoute.algorithm == 'Greedy'
          ? greedyRoutePurple
          : ucsRouteGreen;
      markers.add(
        _busMarker(
          point: _busPositionFor(primaryRoute, busProgress),
          color: busColor,
          tooltip: 'Bus ${primaryRoute.algorithm}',
        ),
      );
    }

    if (isCompareMode &&
        secondaryShowFinal &&
        secondaryRoute != null &&
        secondaryRoute!.found) {
      markers.add(
        _busMarker(
          point: _busPositionFor(
            secondaryRoute!,
            secondaryBusProgress ?? busProgress,
          ),
          color: greedyRoutePurple,
          tooltip: 'Bus Greedy',
        ),
      );
    }

    return markers;
  }

  Marker _busMarker({
    required LatLng point,
    required Color color,
    required String tooltip,
  }) {
    return Marker(
      point: point,
      width: 36,
      height: 36,
      child: Tooltip(
        message: tooltip,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
          ),
          child: const Icon(
            Icons.directions_bus,
            color: Colors.white,
            size: 18,
          ),
        ),
      ),
    );
  }

  void _zoomBy(double delta) {
    try {
      final cam = mapController.camera;
      final nextZoom = (cam.zoom + delta).clamp(5.0, 18.0);
      mapController.move(cam.center, nextZoom);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FlutterMap(
          mapController: mapController,
          options: MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(
                RouteEngine.nodes
                    .map((node) => LatLng(node.latitude, node.longitude))
                    .toList(),
              ),
              padding: const EdgeInsets.fromLTRB(100, 75, 100, 95),
              maxZoom: 15.0,
            ),
            minZoom: 5,
            maxZoom: 18,
          ),
          children: [
            ColorFiltered(
              colorFilter: const ColorFilter.matrix(<double>[
                0.28,
                0.45,
                0.14,
                0,
                40,
                0.28,
                0.45,
                0.14,
                0,
                40,
                0.28,
                0.45,
                0.14,
                0,
                44,
                0,
                0,
                0,
                1,
                0,
              ]),
              child: TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.transit_route_optimizer',
              ),
            ),
            IgnorePointer(
              child: Container(color: Colors.white.withValues(alpha: 0.16)),
            ),
            PolylineLayer(polylines: _buildPolylines()),
            MarkerLayer(markers: _buildEdgeDistanceMarkers()),
            MarkerLayer(markers: _buildNodeAndBusMarkers()),
            ExpandableAttributionLayer(
              expandedBuilder: (context) =>
                  const Text('Â© OpenStreetMap contributors'),
            ),
          ],
        ),
        Positioned(
          top: 12,
          right: 12,
          child: Material(
            color: Colors.white,
            elevation: 2,
            borderRadius: BorderRadius.circular(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Perbesar',
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () => _zoomBy(0.8),
                ),
                const Divider(height: 1),
                IconButton(
                  tooltip: 'Perkecil',
                  icon: const Icon(Icons.remove, size: 20),
                  onPressed: () => _zoomBy(-0.8),
                ),
                const Divider(height: 1),
                IconButton(
                  tooltip: 'Fokus ke Graph',
                  icon: const Icon(Icons.center_focus_strong, size: 19),
                  onPressed: () => focusCameraOnGraph(mapController),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Color legend matching node & edge search visualization states in the sidebar.
class SearchLegend extends StatelessWidget {
  final bool isCompareMode;

  const SearchLegend({super.key, this.isCompareMode = false});

  Widget _dot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: darkNavy),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      children: [
        _dot(ucsRouteGreen, 'Awal'),
        _dot(Colors.red.shade600, 'Tujuan'),
        _dot(evalOrange, 'Diproses'),
        _dot(greedyRoutePurple, 'Frontier'),
        _dot(Colors.lightBlue.shade300, 'Dikunjungi'),
        _dot(ucsRouteGreen, 'Jalur UCS'),
        _dot(greedyRoutePurple, 'Jalur Greedy'),
      ],
    );
  }
}
