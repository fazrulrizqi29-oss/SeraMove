import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/route_result.dart';
import '../repositories/graph_repository.dart';

enum OsrmRouteSource { osrmLive, fallbackEstimate }

enum OsrmTripLegType {
  walkingToBoard,
  angkotRide,
  walkingTransfer,
  walkingToDestination,
}

class OsrmTripLeg {
  final OsrmTripLegType type;
  final String label;
  final String? routeId;
  final double distanceKm;
  final double durationMinutes;
  final OsrmRouteSource source;
  final List<LatLng>? geometryPoints;

  OsrmTripLeg({
    required this.type,
    required this.label,
    this.routeId,
    required this.distanceKm,
    required this.durationMinutes,
    required this.source,
    List<LatLng>? geometryPoints,
  }) : geometryPoints = geometryPoints != null
           ? List.unmodifiable(geometryPoints)
           : null;

  bool get isWalking =>
      type == OsrmTripLegType.walkingToBoard ||
      type == OsrmTripLegType.walkingTransfer ||
      type == OsrmTripLegType.walkingToDestination;

  bool get isAngkot => type == OsrmTripLegType.angkotRide;

  bool get isLive => source == OsrmRouteSource.osrmLive;
}

class OsrmSegmentResponse {
  final double distanceMeters;
  final double durationSeconds;
  final List<LatLng>? geometryPoints;

  const OsrmSegmentResponse({
    required this.distanceMeters,
    required this.durationSeconds,
    this.geometryPoints,
  });
}

typedef OsrmLegFetcher = Future<OsrmSegmentResponse> Function({
  required String profile,
  required double startLat,
  required double startLon,
  required double endLat,
  required double endLon,
});

typedef OsrmPolylineFetcher = Future<OsrmSegmentResponse> Function({
  required String profile,
  required List<LatLng> waypoints,
});

class OsrmSegmentEstimate {
  final String edgeId;
  final String edgeType;
  final double distanceKm;
  final double durationMinutes;
  final double trafficFactor;
  final OsrmRouteSource source;
  final List<LatLng>? geometryPoints;

  const OsrmSegmentEstimate({
    required this.edgeId,
    required this.edgeType,
    required this.distanceKm,
    required this.durationMinutes,
    required this.trafficFactor,
    required this.source,
    this.geometryPoints,
  });

  bool get isLive => source == OsrmRouteSource.osrmLive;

  bool get hasGeometry => geometryPoints != null && geometryPoints!.length >= 2;
}

class OsrmRouteEstimate {
  final String algorithm;
  final OptimizationObjective objective;
  final double distanceKm;
  final double walkingDistanceKm;
  final double walkingTimeMinutes;
  final double angkotDistanceKm;
  final double angkotTimeMinutes;
  final double trafficDelayMinutes;
  final double timeMinutes;
  final double graphDistanceKm;
  final double graphWalkingDistanceKm;
  final double graphTimeMinutes;
  final int fareGeneralIdr;
  final int fareStudentIdr;
  final int boardingCount;
  final int transferCount;
  final double objectiveCost;
  final OsrmRouteSource source;
  final String? fallbackReason;
  final int liveSegmentCount;
  final int totalSegmentCount;
  final List<OsrmSegmentEstimate> segments;
  final List<OsrmTripLeg> legs;

  OsrmRouteEstimate({
    required this.algorithm,
    required this.objective,
    required this.distanceKm,
    required this.walkingDistanceKm,
    this.walkingTimeMinutes = 0,
    this.angkotDistanceKm = 0,
    this.angkotTimeMinutes = 0,
    this.trafficDelayMinutes = 0,
    required this.timeMinutes,
    required this.graphDistanceKm,
    required this.graphWalkingDistanceKm,
    required this.graphTimeMinutes,
    required this.fareGeneralIdr,
    required this.fareStudentIdr,
    required this.boardingCount,
    required this.transferCount,
    required this.objectiveCost,
    required this.source,
    required this.fallbackReason,
    required this.liveSegmentCount,
    required this.totalSegmentCount,
    required List<OsrmSegmentEstimate> segments,
    List<OsrmTripLeg> legs = const [],
  }) : segments = List.unmodifiable(segments),
       legs = List.unmodifiable(legs);

  bool get isLive => source == OsrmRouteSource.osrmLive;

  bool get isFallback => source == OsrmRouteSource.fallbackEstimate;

  bool get isPartialFallback =>
      isFallback &&
      liveSegmentCount > 0 &&
      liveSegmentCount < totalSegmentCount;

  bool get hasAnyGeometry => segments.any((s) => s.hasGeometry);

  String get sourceLabel {
    if (isLive) {
      return 'OSRM (trayek berurutan, angkot 20 km/jam) + jalan kaki 5 km/jam';
    }
    if (isPartialFallback) {
      return 'Sebagian segmen memakai data graf (OSRM tidak lengkap)';
    }
    return 'OSRM tidak tersedia — menggunakan data graf';
  }
}

/// Service simulasi berbasis OSRM (Open Source Routing Machine) untuk
/// menghitung jarak dan estimasi waktu perjalanan per segmen:
/// - **Jalan kaki** (`access`, `egress`, `transfer`): memakai jarak jaringan
///   jalan kaki OSMnx dari graf dengan kecepatan konsisten **5 km/jam**.
///   Server publik OSRM tidak memiliki profil pejalan kaki terpisah (endpoint
///   `/foot/` tetap memakai graf mobil satu arah), sehingga query OSRM foot
///   dihindari agar jarak jalan kaki tidak membengkak.
/// - **Angkot** (`ride`): setiap rangkaian segmen trayek yang berurutan
///   dikirim ke OSRM `/route/v1/driving/` dengan seluruh titik trayek secara
///   berurutan (bukan rute mobil tercepat langsung dari asal ke tujuan).
/// - **Total jarak** = jumlah seluruh segmen (`jalan kaki + angkot`).
/// - **Total waktu** = `jalan kaki (5 km/jam) + angkot (durasi OSRM) + tambahan kemacetan`.
/// - Apabila OSRM gagal diakses, segmen angkot otomatis memakai data graf
///   dengan status fallback yang jelas.
class OsrmRoutingService {
  static const String defaultBaseUrl = 'https://router.project-osrm.org';
  static const double walkingSpeedKmh = 5.0;
  static const double angkotSpeedKmh = 20.0;

  final String baseUrl;
  final Duration timeout;
  final bool enabled;
  final http.Client? client;
  final OsrmLegFetcher? _customFetcher;
  final OsrmPolylineFetcher? _customPolylineFetcher;
  final Map<String, OsrmSegmentResponse> _cache = {};
  DateTime? _offlineUntil;

  OsrmRoutingService({
    this.baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 6),
    this.enabled = true,
    this.client,
    OsrmLegFetcher? fetcher,
    OsrmPolylineFetcher? polylineFetcher,
  }) : _customFetcher = fetcher,
       _customPolylineFetcher = polylineFetcher;

  void clearCache() {
    _cache.clear();
    _offlineUntil = null;
  }

  static double walkingMinutesForDistanceKm(double distanceKm) {
    if (!distanceKm.isFinite || distanceKm <= 0) {
      return 0;
    }
    return distanceKm / walkingSpeedKmh * 60.0;
  }

  static double angkotMinutesForDistanceKm(double distanceKm) {
    if (!distanceKm.isFinite || distanceKm <= 0) {
      return 0;
    }
    return distanceKm / angkotSpeedKmh * 60.0;
  }

  static String _coordKey(double value) => value.toStringAsFixed(6);

  static String _polylineCacheKey(String profile, List<LatLng> waypoints) {
    final encoded = waypoints
        .map((p) => '${_coordKey(p.latitude)},${_coordKey(p.longitude)}')
        .join(';');
    return '$profile|$encoded';
  }

  static List<LatLng> _deduplicateWaypoints(List<LatLng> raw) {
    final out = <LatLng>[];
    for (final pt in raw) {
      if (out.isEmpty ||
          (out.last.latitude - pt.latitude).abs() >= 1e-6 ||
          (out.last.longitude - pt.longitude).abs() >= 1e-6) {
        out.add(pt);
      }
    }
    return out;
  }

  Future<OsrmSegmentResponse> _fetchPolylineFromNetwork({
    required String profile,
    required List<LatLng> waypoints,
  }) async {
    final coordString = waypoints
        .map((p) => '${_coordKey(p.longitude)},${_coordKey(p.latitude)}')
        .join(';');
    final uri = Uri.parse(
      '$baseUrl/route/v1/$profile/$coordString?overview=full&geometries=geojson',
    );

    final http.Response response;
    if (client != null) {
      response = await client!.get(uri).timeout(timeout);
    } else {
      response = await http.get(uri).timeout(timeout);
    }

    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respons OSRM tidak valid');
    }

    final code = decoded['code'] as String?;
    if (code != 'Ok') {
      throw StateError('Status OSRM: ${code ?? 'unknown'}');
    }

    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty || routes.first is! Map) {
      throw const FormatException('Rute OSRM kosong');
    }

    final firstRoute = routes.first as Map;
    final distance = firstRoute['distance'];
    final duration = firstRoute['duration'];

    if (distance is! num || duration is! num) {
      throw const FormatException('Jarak/durasi OSRM tidak numerik');
    }

    final distanceMeters = distance.toDouble();
    final durationSeconds = duration.toDouble();

    if (!distanceMeters.isFinite ||
        distanceMeters < 0 ||
        !durationSeconds.isFinite ||
        durationSeconds < 0) {
      throw const FormatException('Nilai jarak/durasi OSRM tidak valid');
    }

    List<LatLng>? geometryPoints;
    final rawGeometry = firstRoute['geometry'];
    if (rawGeometry is Map && rawGeometry['coordinates'] is List) {
      final coords = rawGeometry['coordinates'] as List;
      final parsed = <LatLng>[];
      for (final item in coords) {
        if (item is List &&
            item.length >= 2 &&
            item[0] is num &&
            item[1] is num) {
          final lon = (item[0] as num).toDouble();
          final lat = (item[1] as num).toDouble();
          if (lat.isFinite && lon.isFinite && lat >= -90 && lat <= 90) {
            parsed.add(LatLng(lat, lon));
          }
        }
      }
      if (parsed.length >= 2) {
        geometryPoints = List.unmodifiable(parsed);
      }
    }

    return OsrmSegmentResponse(
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      geometryPoints: geometryPoints,
    );
  }

  Future<OsrmSegmentResponse> _getDrivingLeg(List<LatLng> waypoints) async {
    final key = _polylineCacheKey('driving', waypoints);
    final cached = _cache[key];
    if (cached != null) {
      return cached;
    }

    final OsrmSegmentResponse fetched;
    if (_customPolylineFetcher != null) {
      fetched = await _customPolylineFetcher(
        profile: 'driving',
        waypoints: waypoints,
      );
    } else if (_customFetcher != null) {
      fetched = await _customFetcher(
        profile: 'driving',
        startLat: waypoints.first.latitude,
        startLon: waypoints.first.longitude,
        endLat: waypoints.last.latitude,
        endLon: waypoints.last.longitude,
      );
    } else {
      fetched = await _fetchPolylineFromNetwork(
        profile: 'driving',
        waypoints: waypoints,
      );
    }

    _cache[key] = fetched;
    return fetched;
  }

  Future<OsrmRouteEstimate> estimateRoute({
    required RouteResult route,
    required GraphRepository repository,
    DynamicTrafficPlan? trafficPlan,
    int? extraTrafficMinutes,
    bool forceRefresh = false,
  }) async {
    if (!route.found || route.edges.isEmpty) {
      return OsrmRouteEstimate(
        algorithm: route.algorithm,
        objective: route.objective,
        distanceKm: 0,
        walkingDistanceKm: 0,
        timeMinutes: 0,
        graphDistanceKm: 0,
        graphWalkingDistanceKm: 0,
        graphTimeMinutes: 0,
        fareGeneralIdr: 0,
        fareStudentIdr: 0,
        boardingCount: 0,
        transferCount: 0,
        objectiveCost: route.totalCost,
        source: OsrmRouteSource.fallbackEstimate,
        fallbackReason: 'Rute tidak ditemukan',
        liveSegmentCount: 0,
        totalSegmentCount: 0,
        segments: const [],
        legs: const [],
      );
    }

    final segments = <OsrmSegmentEstimate>[];
    final legs = <OsrmTripLeg>[];

    var walkingDistanceKm = 0.0;
    var walkingTimeMinutes = 0.0;
    var angkotDistanceKm = 0.0;
    var angkotTimeMinutes = 0.0;
    var liveRideLegs = 0;
    var totalRideLegs = 0;
    String? fallbackReason;

    final now = DateTime.now();
    var networkCircuitOpen =
        !enabled ||
        (!forceRefresh &&
            _offlineUntil != null &&
            now.isBefore(_offlineUntil!));

    if (!enabled) {
      fallbackReason = 'Layanan OSRM dinonaktifkan';
    } else if (networkCircuitOpen) {
      fallbackReason = 'OSRM sementara tidak dapat diakses';
    }

    final edges = route.edges;
    var i = 0;

    while (i < edges.length) {
      final edge = edges[i];

      // 1. Segmen jalan kaki: access, transfer (jika jarak > 0), egress.
      //    Gunakan jarak jaringan OSMnx dari graf dan kecepatan 5 km/jam.
      if (edge.isAccess || edge.isEgress || edge.isTransfer) {
        final distKm = edge.distanceKm;
        final walkMin = walkingMinutesForDistanceKm(distKm);

        if (distKm > 0) {
          final OsrmTripLegType legType;
          final String legLabel;
          if (edge.isAccess) {
            legType = OsrmTripLegType.walkingToBoard;
            legLabel = 'Jalan kaki ke titik naik';
          } else if (edge.isTransfer) {
            legType = OsrmTripLegType.walkingTransfer;
            legLabel = 'Jalan kaki pindah trayek';
          } else {
            legType = OsrmTripLegType.walkingToDestination;
            legLabel = 'Jalan kaki ke tujuan';
          }

          walkingDistanceKm += distKm;
          walkingTimeMinutes += walkMin;

          legs.add(
            OsrmTripLeg(
              type: legType,
              label: legLabel,
              distanceKm: distKm,
              durationMinutes: walkMin,
              source: OsrmRouteSource.osrmLive,
            ),
          );
        }

        segments.add(
          OsrmSegmentEstimate(
            edgeId: edge.id,
            edgeType: edge.edgeType,
            distanceKm: distKm,
            durationMinutes: walkMin,
            trafficFactor: 1.0,
            source: OsrmRouteSource.osrmLive,
          ),
        );
        i++;
        continue;
      }

      // 2. Aktivitas naik/turun kendaraan tidak menambah jarak;
      //    tetap dicatat pada segments tanpa menduplikasi leg perjalanan.
      if (edge.isBoarding || edge.isAlighting) {
        segments.add(
          OsrmSegmentEstimate(
            edgeId: edge.id,
            edgeType: edge.edgeType,
            distanceKm: edge.distanceKm,
            durationMinutes: 0.0,
            trafficFactor: 1.0,
            source: OsrmRouteSource.osrmLive,
          ),
        );
        i++;
        continue;
      }

      // 3. Rangkaian segmen angkot (ride) berurutan untuk trayek yang sama.
      if (edge.isRide) {
        final rideRouteId = edge.routeId?.trim() ?? '';
        final rideRun = <GraphEdge>[];
        while (i < edges.length &&
            edges[i].isRide &&
            (edges[i].routeId?.trim() ?? '') == rideRouteId) {
          rideRun.add(edges[i]);
          i++;
        }

        totalRideLegs++;

        final rawWaypoints = <LatLng>[];
        var graphLegDistKm = 0.0;

        for (final rEdge in rideRun) {
          graphLegDistKm += rEdge.distanceKm;
          final src = repository.getNode(rEdge.sourceNodeId);
          final dst = repository.getNode(rEdge.targetNodeId);
          if (src != null) {
            rawWaypoints.add(LatLng(src.latitude, src.longitude));
          }
          if (dst != null) {
            rawWaypoints.add(LatLng(dst.latitude, dst.longitude));
          }
        }

        final waypoints = _deduplicateWaypoints(rawWaypoints);
        final legLabel = rideRouteId.isNotEmpty
            ? 'Angkot trayek $rideRouteId'
            : 'Angkot';

        if (!networkCircuitOpen && waypoints.length >= 2) {
          try {
            final osrm = await _getDrivingLeg(waypoints);
            final legDistKm = osrm.distanceMeters / 1000.0;
            final legTimeMin = angkotMinutesForDistanceKm(legDistKm);

            angkotDistanceKm += legDistKm;
            angkotTimeMinutes += legTimeMin;
            liveRideLegs++;

            legs.add(
              OsrmTripLeg(
                type: OsrmTripLegType.angkotRide,
                label: legLabel,
                routeId: rideRouteId,
                distanceKm: legDistKm,
                durationMinutes: legTimeMin,
                source: OsrmRouteSource.osrmLive,
                geometryPoints: osrm.geometryPoints,
              ),
            );

            final totalGraphDist = graphLegDistKm > 0
                ? graphLegDistKm
                : rideRun.length.toDouble();
            for (var j = 0; j < rideRun.length; j++) {
              final rEdge = rideRun[j];
              final ratio = graphLegDistKm > 0
                  ? rEdge.distanceKm / totalGraphDist
                  : 1.0 / rideRun.length;
              segments.add(
                OsrmSegmentEstimate(
                  edgeId: rEdge.id,
                  edgeType: rEdge.edgeType,
                  distanceKm: legDistKm * ratio,
                  durationMinutes: legTimeMin * ratio,
                  trafficFactor: 1.0,
                  source: OsrmRouteSource.osrmLive,
                  geometryPoints: j == 0 ? osrm.geometryPoints : null,
                ),
              );
            }
            continue;
          } catch (error) {
            fallbackReason ??= 'OSRM tidak dapat diakses ($error)';
            networkCircuitOpen = true;
            if (_customFetcher == null && _customPolylineFetcher == null) {
              _offlineUntil = DateTime.now().add(const Duration(seconds: 20));
            }
          }
        }

        // Fallback ke data graf dataset apabila OSRM gagal/offline.
        final fallbackLegTimeMin = angkotMinutesForDistanceKm(graphLegDistKm);
        angkotDistanceKm += graphLegDistKm;
        angkotTimeMinutes += fallbackLegTimeMin;

        legs.add(
          OsrmTripLeg(
            type: OsrmTripLegType.angkotRide,
            label: '$legLabel (data graf)',
            routeId: rideRouteId,
            distanceKm: graphLegDistKm,
            durationMinutes: fallbackLegTimeMin,
            source: OsrmRouteSource.fallbackEstimate,
          ),
        );

        for (final rEdge in rideRun) {
          segments.add(
            OsrmSegmentEstimate(
              edgeId: rEdge.id,
              edgeType: rEdge.edgeType,
              distanceKm: rEdge.distanceKm,
              durationMinutes: angkotMinutesForDistanceKm(rEdge.distanceKm),
              trafficFactor: 1.0,
              source: OsrmRouteSource.fallbackEstimate,
            ),
          );
        }
        continue;
      }

      i++;
    }

    final trafficDelayMinutes =
        (extraTrafficMinutes != null && extraTrafficMinutes > 0)
        ? extraTrafficMinutes.toDouble()
        : 0.0;

    final totalDistanceKm = walkingDistanceKm + angkotDistanceKm;
    final totalTimeMinutes =
        walkingTimeMinutes + angkotTimeMinutes + trafficDelayMinutes;

    final allLive = totalRideLegs == 0 || liveRideLegs == totalRideLegs;
    final resolvedSource = allLive
        ? OsrmRouteSource.osrmLive
        : OsrmRouteSource.fallbackEstimate;

    final graphBaseTime = route.edges.fold<double>(
      0.0,
      (sum, e) => sum + e.normalTimeMinutes,
    );

    return OsrmRouteEstimate(
      algorithm: route.algorithm,
      objective: route.objective,
      distanceKm: totalDistanceKm,
      walkingDistanceKm: walkingDistanceKm,
      walkingTimeMinutes: walkingTimeMinutes,
      angkotDistanceKm: angkotDistanceKm,
      angkotTimeMinutes: angkotTimeMinutes,
      trafficDelayMinutes: trafficDelayMinutes,
      timeMinutes: totalTimeMinutes,
      graphDistanceKm: route.distanceKm,
      graphWalkingDistanceKm: route.walkingDistanceKm,
      graphTimeMinutes: graphBaseTime + trafficDelayMinutes,
      fareGeneralIdr: route.fareGeneralIdr,
      fareStudentIdr: route.fareStudentIdr,
      boardingCount: route.boardingCount,
      transferCount: route.transferCount,
      objectiveCost: route.totalCost,
      source: resolvedSource,
      fallbackReason: allLive ? null : fallbackReason,
      liveSegmentCount: liveRideLegs,
      totalSegmentCount: totalRideLegs,
      segments: segments,
      legs: legs,
    );
  }
}
