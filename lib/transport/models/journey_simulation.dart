import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../controllers/route_search_controller.dart';
import '../models/graph_edge.dart';
import '../models/route_result.dart';
import '../repositories/graph_repository.dart';
import '../services/osrm_routing_service.dart';
import '../services/route_display_resolver.dart';
import '../services/route_geometry_service.dart';

/// Palet warna deterministik per nomor trayek angkot Kota Serang.
/// Dataset v1.2.0 belum menyertakan kode hex warna trayek pada file JSON,
/// sehingga warna ditetapkan secara konsisten berdasarkan `route_id`.
class TransitRoutePalette {
  static const Map<String, Color> _routeColors = {
    '01': Color(0xFF2563EB), // Biru
    '02': Color(0xFFDC2626), // Merah
    '03': Color(0xFF16A34A), // Hijau
    '04': Color(0xFFD97706), // Oranye / Amber
    '05': Color(0xFF7C3AED), // Ungu
    '06': Color(0xFF0891B2), // Cyan / Toska
    '07': Color(0xFFDB2777), // Magenta
    '08': Color(0xFF4F46E5), // Indigo
    '09': Color(0xFF65A30D), // Hijau zaitun
    '10': Color(0xFF0D9488), // Teal
    '11': Color(0xFFEA580C), // Oranye tua
  };

  static const Color defaultColor = Color(0xFF1D4ED8);
  static const Color walkingColor = Color(0xFF334155);

  static Color colorForRoute(String? routeId) {
    final normalized = routeId?.trim();
    if (normalized == null || normalized.isEmpty) {
      return defaultColor;
    }
    return _routeColors[normalized] ?? defaultColor;
  }
}

enum SimulationMarkerMode { walking, angkot, completed }

enum SimulationStepKind {
  walkToBoard,
  board,
  ride,
  directTransfer,
  walkTransfer,
  alight,
  walkToDestination,
  arrived,
}

enum SimulationPlaybackState { idle, playing, paused, completed }

enum SimulationGeometryMode { osmNetwork, osrmRoute }

class SimulationSegment {
  final SimulationStepKind stepKind;
  final SimulationMarkerMode markerMode;
  final String statusText;
  final String currentLocation;
  final String nextLocation;
  final String? routeId;
  final String? nextRouteId;
  final Color fromColor;
  final Color toColor;
  final bool isDirectTransfer;
  final bool usesOsrmGeometry;
  final List<LatLng> points;
  final List<double> cumulativeMeters;
  final double pathLengthMeters;
  final double stationaryBearingRadians;
  final double distanceKm;
  final double durationMinutes;
  final double startFraction;
  final double endFraction;
  final double startDistanceKm;
  final double endDistanceKm;
  final double remainingMinutesAtStart;
  final double remainingMinutesAtEnd;
  final int completedTransfersAtStart;
  final int completedTransfersAtEnd;

  SimulationSegment({
    required this.stepKind,
    required this.markerMode,
    required this.statusText,
    required this.currentLocation,
    required this.nextLocation,
    required this.routeId,
    this.nextRouteId,
    required this.fromColor,
    required this.toColor,
    this.isDirectTransfer = false,
    required this.usesOsrmGeometry,
    required List<LatLng> points,
    required List<double> cumulativeMeters,
    required this.pathLengthMeters,
    this.stationaryBearingRadians = 0.0,
    required this.distanceKm,
    required this.durationMinutes,
    required this.startFraction,
    required this.endFraction,
    required this.startDistanceKm,
    required this.endDistanceKm,
    required this.remainingMinutesAtStart,
    required this.remainingMinutesAtEnd,
    required this.completedTransfersAtStart,
    required this.completedTransfersAtEnd,
  }) : points = List.unmodifiable(points),
       cumulativeMeters = List.unmodifiable(cumulativeMeters);

  bool get isWalking => markerMode == SimulationMarkerMode.walking;

  bool get isAngkot => markerMode == SimulationMarkerMode.angkot;
}

class SimulationSnapshot {
  final LatLng position;
  final double bearingRadians;
  final SimulationMarkerMode markerMode;
  final SimulationStepKind stepKind;
  final Color activeColor;
  final String? activeRouteId;
  final String statusText;
  final String currentLocation;
  final String nextLocation;
  final double distanceTraveledKm;
  final double remainingDistanceKm;
  final double remainingTimeMinutes;
  final int completedTransfers;
  final int totalTransfers;
  final double progress;
  final double walkProgress;
  final bool isArrived;
  final bool isDirectTransferPause;
  final bool usesOsrmGeometry;
  final double animationElapsedSeconds;
  final double totalAnimationSeconds;

  const SimulationSnapshot({
    required this.position,
    required this.bearingRadians,
    required this.markerMode,
    required this.stepKind,
    required this.activeColor,
    required this.activeRouteId,
    required this.statusText,
    required this.currentLocation,
    required this.nextLocation,
    required this.distanceTraveledKm,
    required this.remainingDistanceKm,
    required this.remainingTimeMinutes,
    required this.completedTransfers,
    required this.totalTransfers,
    required this.progress,
    required this.walkProgress,
    required this.isArrived,
    required this.isDirectTransferPause,
    required this.usesOsrmGeometry,
    required this.animationElapsedSeconds,
    required this.totalAnimationSeconds,
  });

  double get progressPercent => (progress * 100).clamp(0.0, 100.0);
}

class JourneySimulationPlan {
  final String algorithm;
  final String originName;
  final String destinationName;
  final double totalDistanceKm;
  final double totalTimeMinutes;
  final int totalFareIdr;
  final int totalTransfers;
  final double totalAnimationSeconds;
  final bool usesAnyOsrmGeometry;
  final SimulationGeometryMode geometryMode;
  final List<SimulationSegment> segments;
  final List<LatLng> walkingPathPoints;
  final List<List<LatLng>> osrmPathSegments;

  JourneySimulationPlan({
    required this.algorithm,
    required this.originName,
    required this.destinationName,
    required this.totalDistanceKm,
    required this.totalTimeMinutes,
    required this.totalFareIdr,
    required this.totalTransfers,
    required this.totalAnimationSeconds,
    required this.usesAnyOsrmGeometry,
    this.geometryMode = SimulationGeometryMode.osmNetwork,
    required List<SimulationSegment> segments,
    required List<LatLng> walkingPathPoints,
    List<List<LatLng>> osrmPathSegments = const [],
  }) : segments = List.unmodifiable(segments),
       walkingPathPoints = List.unmodifiable(walkingPathPoints),
       osrmPathSegments = List.unmodifiable(
         osrmPathSegments.map(List<LatLng>.unmodifiable),
       );

  bool get isValid => segments.isNotEmpty;

  SimulationSnapshot snapshotAt(double rawProgress) {
    final t = rawProgress.clamp(0.0, 1.0).toDouble();
    final elapsedSeconds = t * totalAnimationSeconds;

    if (segments.isEmpty) {
      return SimulationSnapshot(
        position: const LatLng(-6.1200, 106.1600),
        bearingRadians: 0,
        markerMode: SimulationMarkerMode.completed,
        stepKind: SimulationStepKind.arrived,
        activeColor: TransitRoutePalette.defaultColor,
        activeRouteId: null,
        statusText: 'Tidak ada rute untuk disimulasikan.',
        currentLocation: originName,
        nextLocation: destinationName,
        distanceTraveledKm: 0,
        remainingDistanceKm: 0,
        remainingTimeMinutes: 0,
        completedTransfers: 0,
        totalTransfers: 0,
        progress: t,
        walkProgress: 0,
        isArrived: true,
        isDirectTransferPause: false,
        usesOsrmGeometry: false,
        animationElapsedSeconds: elapsedSeconds,
        totalAnimationSeconds: totalAnimationSeconds,
      );
    }

    if (t >= 1.0) {
      final last = segments.last;
      return SimulationSnapshot(
        position: last.points.last,
        bearingRadians: _bearingBetween(
          last.points.length >= 2
              ? last.points[last.points.length - 2]
              : last.points.last,
          last.points.last,
        ),
        markerMode: SimulationMarkerMode.completed,
        stepKind: SimulationStepKind.arrived,
        activeColor: last.toColor,
        activeRouteId: null,
        statusText: 'Telah sampai di tujuan.',
        currentLocation: destinationName,
        nextLocation: destinationName,
        distanceTraveledKm: totalDistanceKm,
        remainingDistanceKm: 0,
        remainingTimeMinutes: 0,
        completedTransfers: totalTransfers,
        totalTransfers: totalTransfers,
        progress: 1.0,
        walkProgress: 0,
        isArrived: true,
        isDirectTransferPause: false,
        usesOsrmGeometry: usesAnyOsrmGeometry,
        animationElapsedSeconds: totalAnimationSeconds,
        totalAnimationSeconds: totalAnimationSeconds,
      );
    }

    var active = segments.last;
    for (final seg in segments) {
      if (t <= seg.endFraction) {
        active = seg;
        break;
      }
    }

    final span = active.endFraction - active.startFraction;
    final localT = span > 0
        ? ((t - active.startFraction) / span).clamp(0.0, 1.0)
        : 1.0;

    final interpolated = _interpolatePolyline(active, localT);
    final activeColor = active.isDirectTransfer
        ? (Color.lerp(active.fromColor, active.toColor, localT) ??
              active.toColor)
        : active.toColor;
    final activeRoute = active.isDirectTransfer
        ? (localT < 0.5 ? active.routeId : active.nextRouteId)
        : active.routeId;

    final traveledKm =
        active.startDistanceKm +
        (active.endDistanceKm - active.startDistanceKm) * localT;
    final remainingKm = math.max(0.0, totalDistanceKm - traveledKm);
    final remainingMinutes = math.max(
      0.0,
      active.remainingMinutesAtStart +
          (active.remainingMinutesAtEnd - active.remainingMinutesAtStart) *
              localT,
    );
    final completedTransfers = active.isDirectTransfer && localT >= 0.5
        ? active.completedTransfersAtEnd
        : active.completedTransfersAtStart;

    return SimulationSnapshot(
      position: interpolated.point,
      bearingRadians: interpolated.bearingRadians,
      markerMode: active.markerMode,
      stepKind: active.stepKind,
      activeColor: activeColor,
      activeRouteId: activeRoute,
      statusText: active.statusText,
      currentLocation: active.currentLocation,
      nextLocation: active.nextLocation,
      distanceTraveledKm: traveledKm,
      remainingDistanceKm: remainingKm,
      remainingTimeMinutes: remainingMinutes,
      completedTransfers: completedTransfers,
      totalTransfers: totalTransfers,
      progress: t,
      walkProgress: active.isWalking ? (elapsedSeconds * 3.2) % 1.0 : 0.0,
      isArrived: false,
      isDirectTransferPause: active.isDirectTransfer,
      usesOsrmGeometry: active.usesOsrmGeometry,
      animationElapsedSeconds: elapsedSeconds,
      totalAnimationSeconds: totalAnimationSeconds,
    );
  }

  static ({LatLng point, double bearingRadians}) _interpolatePolyline(
    SimulationSegment segment,
    double localT,
  ) {
    final pts = segment.points;
    if (pts.length == 1 || segment.pathLengthMeters <= 0.001) {
      return (
        point: pts.first,
        bearingRadians: segment.stationaryBearingRadians,
      );
    }

    final targetMeters = localT * segment.pathLengthMeters;
    final cum = segment.cumulativeMeters;

    var idx = 1;
    while (idx < cum.length - 1 && cum[idx] < targetMeters) {
      idx++;
    }

    final prevDist = cum[idx - 1];
    final segDist = cum[idx] - prevDist;
    final segT = segDist > 0
        ? ((targetMeters - prevDist) / segDist).clamp(0.0, 1.0)
        : 0.0;

    final start = pts[idx - 1];
    final end = pts[idx];
    final point = LatLng(
      start.latitude + (end.latitude - start.latitude) * segT,
      start.longitude + (end.longitude - start.longitude) * segT,
    );
    final bearing = _bearingBetween(start, end);
    return (point: point, bearingRadians: bearing);
  }

  static double _bearingBetween(LatLng from, LatLng to) {
    if ((from.latitude - to.latitude).abs() < 1e-9 &&
        (from.longitude - to.longitude).abs() < 1e-9) {
      return 0.0;
    }

    double rad(double deg) => deg * math.pi / 180.0;
    final lat1 = rad(from.latitude);
    final lat2 = rad(to.latitude);
    final dLon = rad(to.longitude - from.longitude);

    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    // math.atan2(y, x) returns clockwise angle from North (0 = North, pi/2 = East).
    return math.atan2(y, x);
  }
}

class _RawSimStep {
  final SimulationStepKind stepKind;
  final SimulationMarkerMode markerMode;
  final String statusText;
  final String currentLocation;
  final String nextLocation;
  final String? routeId;
  final String? nextRouteId;
  final Color fromColor;
  final Color toColor;
  final bool isDirectTransfer;
  final bool usesOsrmGeometry;
  final List<LatLng> points;
  final double distanceKm;
  final double durationMinutes;
  final double visualWeight;
  final int transferIncrement;

  const _RawSimStep({
    required this.stepKind,
    required this.markerMode,
    required this.statusText,
    required this.currentLocation,
    required this.nextLocation,
    required this.routeId,
    this.nextRouteId,
    required this.fromColor,
    required this.toColor,
    this.isDirectTransfer = false,
    required this.usesOsrmGeometry,
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    required this.visualWeight,
    this.transferIncrement = 0,
  });
}

class JourneySimulationBuilder {
  const JourneySimulationBuilder._();

  static const Distance _distanceCalc = Distance();

  static List<LatLng> _deduplicatePoints(List<LatLng> input) {
    if (input.length <= 1) return input;
    final out = <LatLng>[input.first];
    for (var i = 1; i < input.length; i++) {
      final prev = out.last;
      final curr = input[i];
      if ((curr.latitude - prev.latitude).abs() > 1e-8 ||
          (curr.longitude - prev.longitude).abs() > 1e-8) {
        out.add(curr);
      }
    }
    return out;
  }

  static ({List<double> cumulative, double total}) _measurePolyline(
    List<LatLng> points,
  ) {
    final cumulative = <double>[0.0];
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += _distanceCalc.as(LengthUnit.Meter, points[i - 1], points[i]);
      cumulative.add(total);
    }
    return (cumulative: cumulative, total: total);
  }

  static List<LatLng> _orientPolyline(
    List<LatLng> points,
    LatLng? sourcePoint,
    LatLng? targetPoint,
  ) {
    if (points.length < 2 || sourcePoint == null || targetPoint == null) {
      return points;
    }

    final forward =
        _distanceCalc.as(LengthUnit.Meter, sourcePoint, points.first) +
        _distanceCalc.as(LengthUnit.Meter, targetPoint, points.last);
    final reverse =
        _distanceCalc.as(LengthUnit.Meter, sourcePoint, points.last) +
        _distanceCalc.as(LengthUnit.Meter, targetPoint, points.first);

    if (reverse + 5.0 < forward) {
      return points.reversed.toList();
    }
    return points;
  }

  static ({List<LatLng> points, bool usesOsrm}) _resolveEdgePoints({
    required GraphEdge edge,
    required RouteGeometryService geometryService,
    required OsrmSegmentEstimate? osrmSegment,
    required SimulationGeometryMode geometryMode,
  }) {
    final src = geometryService.nodePoint(edge.sourceNodeId);
    final dst = geometryService.nodePoint(edge.targetNodeId);

    // Mode OSRM: utamakan geometri hasil pencarian OSRM apabila tersedia.
    if (geometryMode == SimulationGeometryMode.osrmRoute &&
        osrmSegment != null &&
        osrmSegment.hasGeometry) {
      final oriented = _orientPolyline(
        _deduplicatePoints(osrmSegment.geometryPoints!),
        src,
        dst,
      );
      return (points: oriented, usesOsrm: true);
    }

    // Mode default OSM: ikuti geometri jaringan OSMnx persis seperti garis
    // rute yang digambar di peta (sourceConnector -> coordinates -> targetConnector).
    final pts = <LatLng>[];
    if (geometryService.repository.supportsGeometry &&
        geometryService.resolver != null) {
      final geo = geometryService.resolver!.requireGeometryForEdgeId(edge.id);
      final networkPoints = _orientPolyline(geo.coordinates, src, dst);
      pts.addAll(geo.sourceConnector);
      pts.addAll(networkPoints);
      pts.addAll(geo.targetConnector);
    } else if (osrmSegment != null && osrmSegment.hasGeometry) {
      // Untuk dataset legacy tanpa geometri OSMnx, gunakan geometri OSRM jika tersedia.
      final oriented = _orientPolyline(
        _deduplicatePoints(osrmSegment.geometryPoints!),
        src,
        dst,
      );
      return (points: oriented, usesOsrm: true);
    } else {
      if (src != null) pts.add(src);
      if (dst != null) pts.add(dst);
    }

    if (pts.isEmpty) {
      final fallback = src ?? dst;
      if (fallback != null) {
        pts.add(fallback);
      }
    }

    return (points: _deduplicatePoints(pts), usesOsrm: false);
  }

  static bool _isWalkingTransfer(
    GraphEdge edge,
    List<LatLng> points,
    double distanceKm,
  ) {
    if (!edge.isTransfer) return false;
    if (distanceKm > 0.001) return true;
    if (points.length >= 2) {
      final measure = _measurePolyline(points);
      if (measure.total > 1.0) return true;
    }
    return false;
  }

  static JourneySimulationPlan build({
    required RouteResult route,
    required GraphRepository repository,
    required RouteGeometryService geometryService,
    required PassengerType passengerType,
    OsrmRouteEstimate? osrmEstimate,
    SimulationGeometryMode geometryMode = SimulationGeometryMode.osmNetwork,
  }) {
    final displayResolver = RouteDisplayResolver(repository);
    final originName = displayResolver.locationNameForLocationId(
      route.originId,
    );
    final destName = displayResolver.locationNameForLocationId(
      route.destinationId,
    );

    if (!route.found || route.edges.isEmpty) {
      return JourneySimulationPlan(
        algorithm: route.algorithm,
        originName: originName,
        destinationName: destName,
        totalDistanceKm: 0,
        totalTimeMinutes: 0,
        totalFareIdr: 0,
        totalTransfers: 0,
        totalAnimationSeconds: 0,
        usesAnyOsrmGeometry: false,
        segments: const [],
        walkingPathPoints: const [],
      );
    }

    final osrmByEdgeId = <String, OsrmSegmentEstimate>{};
    if (osrmEstimate != null) {
      for (final seg in osrmEstimate.segments) {
        osrmByEdgeId[seg.edgeId] = seg;
      }
    }

    final edges = route.edges;
    final rawSteps = <_RawSimStep>[];
    final walkingPathPoints = <LatLng>[];
    final osrmPathSegments = <List<LatLng>>[];
    var usesAnyOsrm = false;
    var hasBoardedOnce = false;
    String? lastRouteId;
    Color lastRouteColor = TransitRoutePalette.defaultColor;

    var i = 0;
    while (i < edges.length) {
      final edge = edges[i];
      final osrmSeg = osrmByEdgeId[edge.id];
      final geo = _resolveEdgePoints(
        edge: edge,
        geometryService: geometryService,
        osrmSegment: osrmSeg,
        geometryMode: geometryMode,
      );
      if (geo.usesOsrm && geo.points.length >= 2) {
        usesAnyOsrm = true;
        osrmPathSegments.add(geo.points);
      }

      final fromName = displayResolver.locationNameForNodeId(edge.sourceNodeId);
      final toName = displayResolver.locationNameForNodeId(edge.targetNodeId);
      final segDistKm = osrmSeg?.distanceKm ?? edge.distanceKm;
      final segTimeMin = osrmSeg?.durationMinutes ?? edge.costTime;

      // Deteksi perpindahan langsung antarangkot (tanpa berjalan kaki):
      // alighting (route A) -> [zero-distance transfer] -> boarding (route B).
      if (edge.isAlighting && hasBoardedOnce) {
        int? transferIdx;
        int? nextBoardIdx;

        if (i + 1 < edges.length && edges[i + 1].isBoarding) {
          nextBoardIdx = i + 1;
        } else if (i + 2 < edges.length &&
            edges[i + 1].isTransfer &&
            edges[i + 2].isBoarding) {
          final transferEdge = edges[i + 1];
          final transferOsrm = osrmByEdgeId[transferEdge.id];
          final transferGeo = _resolveEdgePoints(
            edge: transferEdge,
            geometryService: geometryService,
            osrmSegment: transferOsrm,
            geometryMode: geometryMode,
          );
          final transferDist =
              transferOsrm?.distanceKm ?? transferEdge.distanceKm;
          if (!_isWalkingTransfer(
            transferEdge,
            transferGeo.points,
            transferDist,
          )) {
            transferIdx = i + 1;
            nextBoardIdx = i + 2;
          }
        }

        if (nextBoardIdx != null) {
          final nextBoard = edges[nextBoardIdx];
          final nextRouteId = nextBoard.routeId?.trim() ?? '';
          final nextColor = TransitRoutePalette.colorForRoute(nextRouteId);
          final transferPoint = geo.points.isNotEmpty
              ? geo.points.last
              : (geometryService.nodePoint(nextBoard.sourceNodeId) ??
                    const LatLng(-6.1200, 106.1600));

          var combinedMinutes = segTimeMin;
          if (transferIdx != null) {
            final tEdge = edges[transferIdx];
            combinedMinutes +=
                osrmByEdgeId[tEdge.id]?.durationMinutes ?? tEdge.costTime;
          }
          combinedMinutes +=
              osrmByEdgeId[nextBoard.id]?.durationMinutes ?? nextBoard.costTime;

          // Hanya ubah warna & nomor trayek pada ikon angkot (tanpa berganti ke ikon manusia).
          rawSteps.add(
            _RawSimStep(
              stepKind: SimulationStepKind.directTransfer,
              markerMode: SimulationMarkerMode.angkot,
              statusText: nextRouteId.isNotEmpty
                  ? 'Berpindah ke angkot trayek $nextRouteId.'
                  : 'Berpindah angkot.',
              currentLocation: fromName,
              nextLocation: displayResolver.locationNameForNodeId(
                nextBoard.targetNodeId,
              ),
              routeId: lastRouteId,
              nextRouteId: nextRouteId,
              fromColor: lastRouteColor,
              toColor: nextColor,
              isDirectTransfer: true,
              usesOsrmGeometry: false,
              points: [transferPoint],
              distanceKm: 0,
              durationMinutes: combinedMinutes,
              // Jeda singkat yang jelas untuk transisi warna saat perpindahan.
              visualWeight: math.max(1.2, combinedMinutes * 0.45),
              transferIncrement: 1,
            ),
          );

          lastRouteId = nextRouteId;
          lastRouteColor = nextColor;
          i = nextBoardIdx + 1;
          continue;
        }
      }

      if (edge.isAccess) {
        walkingPathPoints.addAll(geo.points);
        rawSteps.add(
          _RawSimStep(
            stepKind: SimulationStepKind.walkToBoard,
            markerMode: SimulationMarkerMode.walking,
            statusText: 'Berjalan kaki menuju lokasi naik angkot.',
            currentLocation: fromName,
            nextLocation: toName,
            routeId: null,
            fromColor: TransitRoutePalette.walkingColor,
            toColor: TransitRoutePalette.walkingColor,
            usesOsrmGeometry: geo.usesOsrm,
            points: geo.points,
            distanceKm: segDistKm,
            durationMinutes: segTimeMin,
            visualWeight: math.max(0.8, segTimeMin),
          ),
        );
      } else if (edge.isBoarding) {
        final routeId = edge.routeId?.trim() ?? '';
        final routeColor = TransitRoutePalette.colorForRoute(routeId);
        final point = geo.points.isNotEmpty
            ? geo.points.first
            : (geometryService.nodePoint(edge.sourceNodeId) ??
                  const LatLng(-6.1200, 106.1600));
        final isTransferAfterWalk = hasBoardedOnce;
        rawSteps.add(
          _RawSimStep(
            stepKind: SimulationStepKind.board,
            markerMode: SimulationMarkerMode.angkot,
            statusText: routeId.isNotEmpty
                ? (isTransferAfterWalk
                      ? 'Berpindah ke angkot trayek $routeId.'
                      : 'Naik angkot trayek $routeId.')
                : 'Naik angkot.',
            currentLocation: fromName,
            nextLocation: toName,
            routeId: routeId,
            fromColor: routeColor,
            toColor: routeColor,
            usesOsrmGeometry: false,
            points: [point],
            distanceKm: segDistKm,
            durationMinutes: segTimeMin,
            visualWeight: math.max(0.75, segTimeMin * 0.35),
            transferIncrement: isTransferAfterWalk ? 1 : 0,
          ),
        );
        hasBoardedOnce = true;
        lastRouteId = routeId;
        lastRouteColor = routeColor;
      } else if (edge.isRide) {
        final routeId = edge.routeId?.trim() ?? lastRouteId ?? '';
        final routeColor = TransitRoutePalette.colorForRoute(routeId);
        rawSteps.add(
          _RawSimStep(
            stepKind: SimulationStepKind.ride,
            markerMode: SimulationMarkerMode.angkot,
            statusText: routeId.isNotEmpty
                ? 'Dalam perjalanan menggunakan angkot trayek $routeId.'
                : 'Dalam perjalanan menggunakan angkot.',
            currentLocation: fromName,
            nextLocation: toName,
            routeId: routeId,
            fromColor: routeColor,
            toColor: routeColor,
            usesOsrmGeometry: geo.usesOsrm,
            points: geo.points,
            distanceKm: segDistKm,
            durationMinutes: segTimeMin,
            visualWeight: math.max(0.7, segTimeMin),
          ),
        );
        lastRouteId = routeId;
        lastRouteColor = routeColor;
      } else if (edge.isAlighting) {
        final point = geo.points.isNotEmpty
            ? geo.points.last
            : (geometryService.nodePoint(edge.targetNodeId) ??
                  const LatLng(-6.1200, 106.1600));
        rawSteps.add(
          _RawSimStep(
            stepKind: SimulationStepKind.alight,
            markerMode: SimulationMarkerMode.walking,
            statusText: 'Turun dari angkot.',
            currentLocation: fromName,
            nextLocation: toName,
            routeId: lastRouteId,
            fromColor: TransitRoutePalette.walkingColor,
            toColor: TransitRoutePalette.walkingColor,
            usesOsrmGeometry: false,
            points: [point],
            distanceKm: segDistKm,
            durationMinutes: segTimeMin,
            visualWeight: math.max(0.45, segTimeMin * 0.4),
          ),
        );
      } else if (edge.isTransfer) {
        if (_isWalkingTransfer(edge, geo.points, segDistKm)) {
          walkingPathPoints.addAll(geo.points);
          rawSteps.add(
            _RawSimStep(
              stepKind: SimulationStepKind.walkTransfer,
              markerMode: SimulationMarkerMode.walking,
              statusText: 'Berjalan kaki menuju lokasi naik angkot.',
              currentLocation: fromName,
              nextLocation: toName,
              routeId: null,
              fromColor: TransitRoutePalette.walkingColor,
              toColor: TransitRoutePalette.walkingColor,
              usesOsrmGeometry: geo.usesOsrm,
              points: geo.points,
              distanceKm: segDistKm,
              durationMinutes: segTimeMin,
              visualWeight: math.max(0.7, segTimeMin),
            ),
          );
        }
      } else if (edge.isEgress) {
        walkingPathPoints.addAll(geo.points);
        rawSteps.add(
          _RawSimStep(
            stepKind: SimulationStepKind.walkToDestination,
            markerMode: SimulationMarkerMode.walking,
            statusText: 'Berjalan kaki menuju tujuan.',
            currentLocation: fromName,
            nextLocation: toName,
            routeId: null,
            fromColor: TransitRoutePalette.walkingColor,
            toColor: TransitRoutePalette.walkingColor,
            usesOsrmGeometry: geo.usesOsrm,
            points: geo.points,
            distanceKm: segDistKm,
            durationMinutes: segTimeMin,
            visualWeight: math.max(0.8, segTimeMin),
          ),
        );
      }

      i++;
    }

    final totalDistanceKm = rawSteps.fold<double>(
      0.0,
      (sum, s) => sum + s.distanceKm,
    );
    final totalTimeMinutes = rawSteps.fold<double>(
      0.0,
      (sum, s) => sum + s.durationMinutes,
    );
    final totalWeight = rawSteps.fold<double>(
      0.0,
      (sum, s) => sum + s.visualWeight,
    );
    final totalTransfers = route.transferCount;

    // Skala durasi animasi layar (1×) agar proporsional terhadap waktu tempuh
    // termasuk efek kemacetan, namun tetap nyaman untuk presentasi (12–40 detik).
    final totalAnimationSeconds = (totalTimeMinutes * 0.9)
        .clamp(12.0, 40.0)
        .toDouble();

    // Hitung arah hadap (bearing) untuk setiap segmen bergerak dan wariskan
    // ke segmen diam (naik angkot / perpindahan langsung) agar kendaraan
    // tidak berputar tiba-tiba saat berhenti sejenak.
    final startBearings = List<double>.filled(rawSteps.length, 0.0);
    final endBearings = List<double>.filled(rawSteps.length, 0.0);
    for (var idx = 0; idx < rawSteps.length; idx++) {
      final pts = rawSteps[idx].points;
      if (pts.length >= 2) {
        startBearings[idx] = JourneySimulationPlan._bearingBetween(
          pts.first,
          pts[1],
        );
        endBearings[idx] = JourneySimulationPlan._bearingBetween(
          pts[pts.length - 2],
          pts.last,
        );
      }
    }

    final segments = <SimulationSegment>[];
    var fracCursor = 0.0;
    var distCursor = 0.0;
    var timeRemaining = totalTimeMinutes;
    var transfersDone = 0;
    var lastMovingBearing = 0.0;

    for (var idx = 0; idx < rawSteps.length; idx++) {
      final raw = rawSteps[idx];
      final weightRatio = totalWeight > 0
          ? raw.visualWeight / totalWeight
          : 1.0 / rawSteps.length;
      final endFrac = idx == rawSteps.length - 1
          ? 1.0
          : fracCursor + weightRatio;
      final measured = _measurePolyline(raw.points);
      final endDist = distCursor + raw.distanceKm;
      final endRemaining = math.max(0.0, timeRemaining - raw.durationMinutes);
      final endTransfers = transfersDone + raw.transferIncrement;

      var stationaryBearing = lastMovingBearing;
      if (measured.total > 0.001) {
        lastMovingBearing = endBearings[idx];
        stationaryBearing = startBearings[idx];
      } else if (raw.stepKind == SimulationStepKind.board) {
        // Saat pertama naik angkot, arahkan kendaraan mengikuti awal segmen ride berikutnya.
        for (var j = idx + 1; j < rawSteps.length; j++) {
          if (rawSteps[j].points.length >= 2) {
            stationaryBearing = startBearings[j];
            break;
          }
        }
      }

      segments.add(
        SimulationSegment(
          stepKind: raw.stepKind,
          markerMode: raw.markerMode,
          statusText: raw.statusText,
          currentLocation: raw.currentLocation,
          nextLocation: raw.nextLocation,
          routeId: raw.routeId,
          nextRouteId: raw.nextRouteId,
          fromColor: raw.fromColor,
          toColor: raw.toColor,
          isDirectTransfer: raw.isDirectTransfer,
          usesOsrmGeometry: raw.usesOsrmGeometry,
          points: raw.points,
          cumulativeMeters: measured.cumulative,
          pathLengthMeters: measured.total,
          stationaryBearingRadians: stationaryBearing,
          distanceKm: raw.distanceKm,
          durationMinutes: raw.durationMinutes,
          startFraction: fracCursor,
          endFraction: endFrac,
          startDistanceKm: distCursor,
          endDistanceKm: endDist,
          remainingMinutesAtStart: timeRemaining,
          remainingMinutesAtEnd: endRemaining,
          completedTransfersAtStart: transfersDone,
          completedTransfersAtEnd: endTransfers,
        ),
      );

      fracCursor = endFrac;
      distCursor = endDist;
      timeRemaining = endRemaining;
      transfersDone = endTransfers;
    }

    final totalFareIdr = passengerType == PassengerType.student
        ? route.fareStudentIdr
        : route.fareGeneralIdr;

    return JourneySimulationPlan(
      algorithm: route.algorithm,
      originName: originName,
      destinationName: destName,
      totalDistanceKm: totalDistanceKm,
      totalTimeMinutes: totalTimeMinutes,
      totalFareIdr: totalFareIdr,
      totalTransfers: totalTransfers,
      totalAnimationSeconds: totalAnimationSeconds,
      usesAnyOsrmGeometry: usesAnyOsrm,
      geometryMode: geometryMode,
      segments: segments,
      walkingPathPoints: _deduplicatePoints(walkingPathPoints),
      osrmPathSegments: osrmPathSegments,
    );
  }
}
