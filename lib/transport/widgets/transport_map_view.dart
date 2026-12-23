import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../controllers/route_search_controller.dart';
import '../models/route_result.dart';
import '../models/algorithm_calculation_trace.dart';
import '../models/dynamic_traffic_map_segment.dart';
import '../models/journey_simulation.dart';
import '../models/rerouting_evaluation.dart';
import '../services/route_display_resolver.dart';
import '../services/route_geometry_service.dart';
import 'journey_simulation_marker.dart';
import 'journey_simulation_panel.dart';

class TransportMapView extends StatefulWidget {
  final RouteSearchController controller;
  final bool showHeader;

  const TransportMapView({
    super.key,
    required this.controller,
    this.showHeader = true,
  });

  @override
  State<TransportMapView> createState() => _TransportMapViewState();
}

class _TransportMapViewState extends State<TransportMapView>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();

  late final AnimationController _simController;
  final ValueNotifier<SimulationSnapshot?> _simSnapshot =
      ValueNotifier<SimulationSnapshot?>(null);

  JourneySimulationPlan? _simulationPlan;
  SimulationPlaybackState _simPlaybackState = SimulationPlaybackState.idle;
  SimulationGeometryMode _simGeometryMode = SimulationGeometryMode.osmNetwork;
  String _simAlgorithm = 'UCS';
  double _simSpeed = 1.0;
  bool _followCamera = true;
  bool _arrivalNotified = false;
  DateTime _lastCameraMoveAt = DateTime.fromMillisecondsSinceEpoch(0);
  Object? _lastSimKey;

  static const LatLng _serangCenter = LatLng(-6.1200, 106.1600);

  static const Color _ucsColor = Color(0xFF2563EB);
  static const Color _greedyColor = Color(0xFFEA580C);
  static const Color _walkingColor = Color(0xFF64748B);
  static const Color _trafficColor = Color(0xFFDC2626);
  static const Color _transferColor = Color(0xFF9333EA);
  static const Color _alternativeColor = Color(0xFF7C3AED);

  bool _mapReady = false;
  bool get _showUcs => controller.showUcsLayer;
  bool get _showGreedy => controller.showGreedyLayer;
  bool get _showTraffic => controller.showTrafficLayer;
  bool get _showWalking => controller.showWalkingLayer;
  bool get _showConnectors => controller.showConnectorsLayer;

  static const Color _connectorColor = Color(0xFF0D9488);

  RouteResult? _lastUcs;
  RouteResult? _lastGreedy;
  RouteResult? _lastAlternative;
  Object? _lastTrafficPlan;
  Object? _lastMapSnapshot;

  Object? _cachedTrafficPlanRef;
  bool _cachedTrafficShow = false;
  List<DynamicTrafficMapSegment> _cachedDynamicTraffic = const [];

  Object? _polylineCacheKey;
  List<Polyline> _cachedPolylines = const [];
  Object? _markerCacheKey;
  List<Marker> _cachedMarkers = const [];

  RouteSearchController get controller => widget.controller;

  RouteGeometryService? get geometry => controller.geometryService;

  RouteDisplayResolver? get _displayResolver {
    final repo = controller.repository;
    return repo == null ? null : RouteDisplayResolver(repo);
  }

  List<DynamicTrafficMapSegment> get _visibleDynamicTraffic {
    if (!_showTraffic || !controller.usesDynamicTraffic) {
      return const [];
    }

    final plan = controller.dynamicTrafficPlan;
    if (identical(plan, _cachedTrafficPlanRef) &&
        _cachedTrafficShow == _showTraffic) {
      return _cachedDynamicTraffic;
    }

    _cachedTrafficPlanRef = plan;
    _cachedTrafficShow = _showTraffic;
    _cachedDynamicTraffic = geometry?.dynamicTrafficSegments(plan) ?? const [];
    return _cachedDynamicTraffic;
  }

  Color get _activeTrafficColor {
    if (!controller.usesDynamicTraffic) {
      return _trafficColor;
    }

    final plan = controller.dynamicTrafficPlan;

    if (plan == null) {
      return _trafficColor;
    }

    if (plan.isClosure) {
      return const Color(0xFF7F1D1D);
    }

    switch (plan.scenario.id) {
      case 'S01':
        return const Color(0xFFEAB308);
      case 'S02':
        return const Color(0xFFF97316);
      case 'S03':
        return const Color(0xFFDC2626);
      case 'S04':
        return const Color(0xFF991B1B);
      default:
        return _trafficColor;
    }
  }

  String _formatMinutes(double? value) {
    if (value == null || !value.isFinite) {
      return '-';
    }

    return '${formatIndoNumber(value, decimals: 2)} menit';
  }

  String _formatChange(double? value) {
    if (value == null || !value.isFinite) {
      return '-';
    }

    final normalized = value.abs() < 0.000001 ? 0.0 : value;
    final prefix = normalized > 0 ? '+' : '';

    return '$prefix${formatIndoNumber(normalized, decimals: 2)} menit';
  }

  String _reroutingStatus(String status) {
    switch (status) {
      case 'ROUTE_UNAVAILABLE':
        return 'Rute tidak tersedia';
      case 'CLOSURE_ALTERNATIVE_FOUND':
        return 'Rute alternatif ditemukan setelah penutupan';
      case 'ROUTE_CHANGED':
        return 'Lintasan perjalanan berubah';
      case 'ROUTE_UNCHANGED':
        return 'Lintasan perjalanan tetap';
      default:
        return status;
    }
  }

  Widget _metric(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reroutingCard(
    String algorithm,
    ReroutingEvaluation evaluation,
    Color color,
  ) {
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Evaluasi $algorithm',
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(_reroutingStatus(evaluation.status)),
            const Divider(),
            _metric(
              'Waktu normal',
              _formatMinutes(evaluation.normalTimeMinutes),
            ),
            _metric(
              'Tanpa rerouting',
              evaluation.normalPathBlocked
                  ? 'Lintasan tertutup'
                  : _formatMinutes(evaluation.timeWithoutRerouting),
            ),
            _metric(
              'Waktu aktual',
              _formatMinutes(evaluation.actualTimeMinutes),
            ),
            _metric(
              'Penghematan waktu',
              _formatChange(evaluation.timeSavedMinutes),
            ),
            _metric(
              'Perubahan dari normal',
              _formatChange(evaluation.trafficDelayMinutes),
            ),
            if (evaluation.timeSavedMinutes != null &&
                evaluation.timeSavedMinutes! < -0.000001)
              const Text(
                'Nilai penghematan negatif berarti waktu '
                'perjalanan bertambah dibanding lintasan awal.',
                style: TextStyle(fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dynamicTrafficSummary() {
    final plan = controller.dynamicTrafficPlan;

    if (!controller.usesDynamicTraffic || plan == null) {
      return const SizedBox.shrink();
    }

    final routes = plan.affectedRouteIds.toList()..sort();

    final hasPartialOverlap = plan.affectedGeometries.any(
      (item) => item.affectedRatio < 1.0,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Simulasi kemacetan',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _activeTrafficColor,
                  ),
                ),
                const SizedBox(height: 6),
                _metric('Skenario', plan.scenario.name),
                _metric('Segmen utama', '${plan.selectedGeometryIds.length}'),
                if (_displayResolver != null &&
                    plan.selectedGeometryIds.isNotEmpty)
                  _metric(
                    'Lokasi segmen utama',
                    _displayResolver!
                        .uniqueGeometrySegmentLabels(plan.selectedGeometryIds)
                        .join(', '),
                  ),
                _metric('Geometri terdampak', '${plan.affectedGeometryCount}'),
                _metric(
                  'Segmen perjalanan terdampak',
                  '${plan.affectedEdgeCount}',
                ),
                _metric('Jumlah trayek terdampak', '${routes.length}'),
                _metric(
                  'Trayek terdampak',
                  routes.isEmpty ? '-' : routes.join(', '),
                ),
                _metric(
                  'Tambahan waktu',
                  plan.isClosure
                      ? 'Jalan ditutup (mencari jalan lain)'
                      : RouteSearchController.trafficDelayMinutesForScenario(
                              plan.scenario.id,
                            ) >
                            0
                      ? '+${RouteSearchController.trafficDelayMinutesForScenario(plan.scenario.id)} menit'
                      : '+0 menit (Normal)',
                ),
                if (plan.isClosure)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Seluruh segmen perjalanan terdampak ditutup '
                      'dalam simulasi.',
                      style: TextStyle(
                        color: Color(0xFF991B1B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const Divider(),
                const Text(
                  'Simulasi berdasarkan rute perjalanan dan '
                  'overlap geometri jaringan angkot. '
                  'Bukan informasi lalu lintas real-time.',
                  style: TextStyle(fontSize: 12),
                ),
                if (hasPartialOverlap)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Garis menunjukkan segmen perjalanan angkot '
                      'terdampak secara keseluruhan. '
                      'Untuk kemacetan, pembobotan waktu '
                      'mengikuti proporsi overlap. '
                      'Untuk penutupan, seluruh segmen perjalanan '
                      'terdampak tidak dapat dilalui.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (controller.ucsRerouting != null)
          _reroutingCard('UCS', controller.ucsRerouting!, _ucsColor),
        if (controller.greedyRerouting != null)
          _reroutingCard('Greedy', controller.greedyRerouting!, _greedyColor),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _simController = AnimationController(vsync: this)
      ..addListener(_onSimulationTick)
      ..addStatusListener(_onSimulationStatusChanged);
    controller.addListener(_onControllerChanged);
    _syncSimulationPlan(resetPlayback: true);
  }

  void _onSimulationTick() {
    final plan = _simulationPlan;
    if (plan == null || !plan.isValid) {
      return;
    }

    final snapshot = plan.snapshotAt(_simController.value);
    _simSnapshot.value = snapshot;

    if (_followCamera &&
        _mapReady &&
        _simPlaybackState == SimulationPlaybackState.playing) {
      final now = DateTime.now();
      if (now.difference(_lastCameraMoveAt).inMilliseconds >= 60) {
        _lastCameraMoveAt = now;
        final currentCenter = _mapController.camera.center;
        final target = snapshot.position;
        final nextCenter = LatLng(
          currentCenter.latitude +
              (target.latitude - currentCenter.latitude) * 0.25,
          currentCenter.longitude +
              (target.longitude - currentCenter.longitude) * 0.25,
        );
        // Pertahankan zoom pengguna agar tidak berubah berlebihan.
        _mapController.move(nextCenter, _mapController.camera.zoom);
      }
    }
  }

  void _onSimulationStatusChanged(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed) {
      final plan = _simulationPlan;
      if (plan != null && plan.isValid) {
        _simSnapshot.value = plan.snapshotAt(1.0);
        if (_followCamera && _mapReady) {
          _mapController.move(
            _simSnapshot.value!.position,
            _mapController.camera.zoom,
          );
        }
      }
      setState(() {
        _simPlaybackState = SimulationPlaybackState.completed;
      });
      if (!_arrivalNotified) {
        _arrivalNotified = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Anda telah sampai di tujuan'),
            backgroundColor: Color(0xFF16A34A),
          ),
        );
      }
    }
  }

  RouteResult? _resolveActiveSimulationRoute() {
    final ucs = controller.ucsResult?.found == true
        ? controller.ucsResult
        : null;
    final greedy = controller.greedyResult?.found == true
        ? controller.greedyResult
        : null;

    if (_simAlgorithm == 'Greedy' && greedy != null) {
      return greedy;
    }
    if (_simAlgorithm == 'UCS' && ucs != null) {
      return ucs;
    }
    if (ucs != null) {
      _simAlgorithm = 'UCS';
      return ucs;
    }
    if (greedy != null) {
      _simAlgorithm = 'Greedy';
      return greedy;
    }
    return null;
  }

  void _syncSimulationPlan({required bool resetPlayback}) {
    final repo = controller.repository;
    final geo = geometry;
    final route = _resolveActiveSimulationRoute();

    final simKey = (
      repo,
      geo,
      route,
      route != null ? controller.osrmEstimateFor(route) : null,
      controller.passengerType,
      _simAlgorithm,
      _simGeometryMode,
    );

    if (!resetPlayback && simKey == _lastSimKey) {
      return;
    }

    final previousKey =
        _lastSimKey
            as (Object?, Object?, Object?, Object?, Object?, Object?, Object?)?;
    final routeChanged =
        previousKey == null ||
        previousKey.$3 != route ||
        previousKey.$6 != _simAlgorithm ||
        previousKey.$7 != _simGeometryMode;

    _lastSimKey = simKey;

    if (repo == null || geo == null || route == null) {
      _simController.stop();
      _simController.value = 0;
      _simulationPlan = null;
      _simSnapshot.value = null;
      _simPlaybackState = SimulationPlaybackState.idle;
      _arrivalNotified = false;
      return;
    }

    final osrmEstimate = controller.osrmEstimateFor(route);
    final effectiveMode =
        osrmEstimate?.hasAnyGeometry == true &&
            _simGeometryMode == SimulationGeometryMode.osrmRoute
        ? SimulationGeometryMode.osrmRoute
        : SimulationGeometryMode.osmNetwork;

    final newPlan = JourneySimulationBuilder.build(
      route: route,
      repository: repo,
      geometryService: geo,
      passengerType: controller.passengerType,
      osrmEstimate: osrmEstimate,
      geometryMode: effectiveMode,
    );

    _simulationPlan = newPlan;

    if (resetPlayback || routeChanged) {
      _simController.stop();
      _simController.value = 0;
      _simPlaybackState = SimulationPlaybackState.idle;
      _arrivalNotified = false;
      _simSnapshot.value = null;
    } else if (_simPlaybackState != SimulationPlaybackState.idle) {
      _simSnapshot.value = newPlan.snapshotAt(_simController.value);
    }

    _updateSimulationDuration();
  }

  void _updateSimulationDuration() {
    final plan = _simulationPlan;
    if (plan == null || !plan.isValid) return;
    final durationMs = ((plan.totalAnimationSeconds / _simSpeed) * 1000)
        .round()
        .clamp(1000, 120000);
    _simController.duration = Duration(milliseconds: durationMs);
  }

  void _startSimulation() {
    final plan = _simulationPlan;
    if (plan == null || !plan.isValid) return;
    _arrivalNotified = false;
    _updateSimulationDuration();
    _simController.value = 0;
    _simSnapshot.value = plan.snapshotAt(0);
    setState(() {
      _simPlaybackState = SimulationPlaybackState.playing;
    });
    if (_followCamera && _mapReady) {
      _mapController.move(
        _simSnapshot.value!.position,
        _mapController.camera.zoom,
      );
    }
    _simController.forward(from: 0);
  }

  void _pauseSimulation() {
    if (_simPlaybackState != SimulationPlaybackState.playing) return;
    _simController.stop(canceled: false);
    setState(() {
      _simPlaybackState = SimulationPlaybackState.paused;
    });
  }

  void _resumeSimulation() {
    if (_simPlaybackState != SimulationPlaybackState.paused) return;
    _updateSimulationDuration();
    setState(() {
      _simPlaybackState = SimulationPlaybackState.playing;
    });
    _simController.forward(from: _simController.value);
  }

  void _restartSimulation() {
    _startSimulation();
  }

  void _stopSimulation() {
    _simController.stop();
    _simController.value = 0;
    _arrivalNotified = false;
    _simSnapshot.value = null;
    setState(() {
      _simPlaybackState = SimulationPlaybackState.idle;
    });
  }

  void _changeSimulationSpeed(double speed) {
    if ((_simSpeed - speed).abs() < 0.01) return;
    final wasPlaying = _simPlaybackState == SimulationPlaybackState.playing;
    final currentProgress = _simController.value;
    setState(() {
      _simSpeed = speed;
    });
    _updateSimulationDuration();
    if (wasPlaying) {
      _simController.forward(from: currentProgress);
    }
  }

  void _changeSimulationAlgorithm(String algorithm) {
    if (_simAlgorithm == algorithm) return;
    setState(() {
      _simAlgorithm = algorithm;
      _syncSimulationPlan(resetPlayback: true);
    });
  }

  void _changeSimulationGeometryMode(SimulationGeometryMode mode) {
    if (_simGeometryMode == mode) return;
    setState(() {
      _simGeometryMode = mode;
      _polylineCacheKey = null;
      _syncSimulationPlan(resetPlayback: true);
    });
  }

  @override
  void didUpdateWidget(covariant TransportMapView oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != controller) {
      oldWidget.controller.removeListener(_onControllerChanged);

      controller.addListener(_onControllerChanged);

      _lastUcs = null;
      _lastGreedy = null;
      _lastAlternative = null;
      _lastTrafficPlan = null;
      _lastMapSnapshot = null;
      _cachedTrafficPlanRef = null;
      _cachedDynamicTraffic = const [];
      _polylineCacheKey = null;
      _cachedPolylines = const [];
      _markerCacheKey = null;
      _cachedMarkers = const [];
      _lastSimKey = null;

      _onControllerChanged();
    }
  }

  void _onControllerChanged() {
    if (!mounted) {
      return;
    }

    final ucs = controller.ucsResult;
    final greedy = controller.greedyResult;
    final alternative = controller.previewedAlternative;

    final trafficPlan = controller.dynamicTrafficPlan;

    final changed =
        !identical(ucs, _lastUcs) ||
        !identical(greedy, _lastGreedy) ||
        !identical(alternative, _lastAlternative) ||
        !identical(trafficPlan, _lastTrafficPlan);

    final snapshot = (
      controller.isLoading,
      controller.repository,
      controller.geometryService,
      controller.error,
      controller.originId,
      controller.destinationId,
      controller.scenarioId,
      controller.ucsResult,
      controller.greedyResult,
      controller.ucsOsrmEstimate,
      controller.greedyOsrmEstimate,
      controller.passengerType,
      controller.previewedAlternative,
      controller.dynamicTrafficPlan,
      controller.showUcsLayer,
      controller.showGreedyLayer,
      controller.showWalkingLayer,
      controller.showConnectorsLayer,
      controller.showTrafficLayer,
    );

    if (snapshot == _lastMapSnapshot) {
      return;
    }

    _lastMapSnapshot = snapshot;
    _lastTrafficPlan = trafficPlan;

    _lastUcs = ucs;
    _lastGreedy = greedy;
    _lastAlternative = alternative;

    _syncSimulationPlan(resetPlayback: changed);

    setState(() {});

    if (changed &&
        (ucs?.found == true ||
            greedy?.found == true ||
            alternative?.found == true ||
            _visibleDynamicTraffic.isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapReady) {
          _fitRoutes();
        }
      });
    }
  }

  List<RouteResult> get visibleRoutes {
    return [
      if (_showUcs && controller.ucsResult?.found == true)
        controller.ucsResult!,
      if (_showGreedy && controller.greedyResult?.found == true)
        controller.greedyResult!,
    ];
  }

  void _fitRoutes() {
    if (!_mapReady) {
      return;
    }

    final service = geometry;

    if (service == null) {
      return;
    }

    final points = <LatLng>[];

    for (final route in visibleRoutes) {
      points.addAll(service.routePoints(route));
    }

    final previewed = controller.previewedAlternative;
    if (previewed != null && previewed.found) {
      points.addAll(service.routePoints(previewed));
    }

    for (final segment in _visibleDynamicTraffic) {
      points.addAll(segment.points);
    }

    if (_showTraffic && !controller.usesDynamicTraffic) {
      for (final segment in service.trafficSegments(
        controller.selectedScenario,
      )) {
        points.addAll(segment.points);
      }
    }

    final origin = service.locationPoint(controller.originId ?? '');

    final destination = service.locationPoint(controller.destinationId ?? '');

    if (origin != null) {
      points.add(origin);
    }

    if (destination != null) {
      points.add(destination);
    }

    if (points.isEmpty) {
      _mapController.move(_serangCenter, 12);
      return;
    }

    final first = points.first;

    final distinct = points.any(
      (point) =>
          point.latitude != first.latitude ||
          point.longitude != first.longitude,
    );

    if (!distinct) {
      _mapController.move(first, 15);
      return;
    }

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.all(45),
        maxZoom: 17,
      ),
    );
  }

  List<Polyline> _buildPolylines() {
    final service = geometry;

    if (service == null) {
      return const [];
    }

    final previewed = controller.previewedAlternative;
    final key = (
      service,
      controller.ucsResult,
      controller.greedyResult,
      previewed,
      controller.dynamicTrafficPlan,
      controller.selectedScenario,
      _showUcs,
      _showGreedy,
      _showWalking,
      _showConnectors,
      _showTraffic,
      _simGeometryMode,
      _simulationPlan,
    );

    if (key == _polylineCacheKey) {
      return _cachedPolylines;
    }

    final polylines = <Polyline>[];

    for (final route in visibleRoutes) {
      final color = route.algorithm == 'UCS' ? _ucsColor : _greedyColor;

      for (final segment in service.rideSegments(route)) {
        polylines.add(
          Polyline(
            points: segment.points,
            color: color,
            strokeWidth: route.algorithm == 'UCS' ? 8 : 4,
          ),
        );
      }

      if (_showWalking) {
        for (final segment in service.walkingSegments(route)) {
          polylines.add(
            Polyline(
              points: segment.points,
              color: _walkingColor,
              strokeWidth: 3,
              pattern: StrokePattern.dashed(segments: const [6, 5]),
            ),
          );
        }
      }
    }

    final previewedAlt = previewed;
    if (previewedAlt != null && previewedAlt.found) {
      for (final segment in service.rideSegments(previewedAlt)) {
        polylines.add(
          Polyline(
            points: segment.points,
            color: _alternativeColor,
            strokeWidth: 5,
            pattern: StrokePattern.dashed(segments: const [12, 6]),
          ),
        );
      }

      if (_showWalking) {
        for (final segment in service.walkingSegments(previewedAlt)) {
          polylines.add(
            Polyline(
              points: segment.points,
              color: _alternativeColor.withValues(alpha: 0.65),
              strokeWidth: 2.5,
              pattern: StrokePattern.dashed(segments: const [5, 5]),
            ),
          );
        }
      }
    }

    if (_showConnectors) {
      final renderedConnectors = <String>{};

      for (final route in visibleRoutes) {
        for (final segment in service.connectorSegments(route)) {
          final key = segment.points
              .map((point) => '${point.latitude},${point.longitude}')
              .join('|');

          if (!renderedConnectors.add(key)) {
            continue;
          }

          polylines.add(
            Polyline(
              points: segment.points,
              color: _connectorColor,
              strokeWidth: 3,
              pattern: StrokePattern.dashed(segments: const [3, 5]),
            ),
          );
        }
      }
    }

    if (_showTraffic) {
      if (controller.usesDynamicTraffic) {
        for (final segment in _visibleDynamicTraffic) {
          polylines.add(
            Polyline(
              points: segment.points,
              color: _activeTrafficColor.withValues(
                alpha: segment.isSelectedSeed ? 1.0 : 0.75,
              ),
              strokeWidth: segment.isSelectedSeed ? 6 : 4,
              pattern: StrokePattern.dashed(segments: const [10, 8]),
            ),
          );
        }
      } else {
        for (final segment in service.trafficSegments(
          controller.selectedScenario,
        )) {
          polylines.add(
            Polyline(
              points: segment.points,
              color: _trafficColor,
              strokeWidth: 4,
              pattern: StrokePattern.dashed(segments: const [10, 8]),
            ),
          );
        }
      }
    }

    // Saat pengguna memilih mode Jalur OSRM, tampilkan garis putus-putus
    // OSRM di atas peta agar marker animasi tetap berada tepat pada garis jalan
    // tanpa mengubah warna jalur rute utama UCS/Greedy.
    if (_simGeometryMode == SimulationGeometryMode.osrmRoute &&
        _simulationPlan != null &&
        _simulationPlan!.osrmPathSegments.isNotEmpty) {
      for (final segPoints in _simulationPlan!.osrmPathSegments) {
        polylines.add(
          Polyline(
            points: segPoints,
            color: const Color(0xFF0F766E),
            strokeWidth: 3.5,
            pattern: StrokePattern.dashed(segments: const [8, 5]),
          ),
        );
      }
    }

    _polylineCacheKey = key;
    _cachedPolylines = polylines;
    return polylines;
  }

  Marker _marker({
    required LatLng point,
    required Color color,
    required IconData icon,
    required String label,
    double size = 42,
  }) {
    return Marker(
      point: point,
      width: size,
      height: size,
      child: Tooltip(
        message: label,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5)],
          ),
          child: Icon(icon, color: Colors.white, size: size * 0.55),
        ),
      ),
    );
  }

  List<Marker> _buildMarkers() {
    final service = geometry;

    if (service == null) {
      return const [];
    }

    final key = (
      service,
      controller.ucsResult,
      controller.greedyResult,
      controller.dynamicTrafficPlan,
      controller.selectedScenario,
      controller.originId,
      controller.destinationId,
      _showUcs,
      _showGreedy,
      _showTraffic,
    );

    if (key == _markerCacheKey) {
      return _cachedMarkers;
    }

    final markers = <Marker>[];

    final resolver = _displayResolver;

    for (final route in visibleRoutes) {
      for (final item in service.transferPointItems(route)) {
        markers.add(
          _marker(
            point: item.point,
            color: _transferColor,
            icon: Icons.swap_horiz,
            label: resolver != null
                ? resolver.transferLocationLabel(item.nodeId, route.algorithm)
                : 'Perpindahan angkot - ${route.algorithm}',
            size: 32,
          ),
        );
      }
    }

    if (_showTraffic && controller.usesDynamicTraffic) {
      for (final segment in _visibleDynamicTraffic) {
        if (!segment.closed || !segment.isSelectedSeed) {
          continue;
        }

        final segmentLabel = resolver != null
            ? resolver.segmentNameForGeometryId(segment.geometryId)
            : 'Segmen perjalanan';

        markers.add(
          _marker(
            point: segment.markerPoint,
            color: _activeTrafficColor,
            icon: Icons.block,
            label:
                'Segmen perjalanan ditutup: $segmentLabel '
                '| Trayek ${segment.routeId}',
            size: 34,
          ),
        );
      }
    } else if (_showTraffic &&
        !controller.usesDynamicTraffic &&
        controller.selectedScenario?.closed == true) {
      for (final segment in service.trafficSegments(
        controller.selectedScenario,
      )) {
        final point = segment.points[segment.points.length ~/ 2];
        final segmentLabel = resolver != null
            ? resolver.segmentNameForEdgeId(segment.edgeId)
            : 'Segmen perjalanan';

        markers.add(
          _marker(
            point: point,
            color: _trafficColor,
            icon: Icons.block,
            label: 'Segmen perjalanan ditutup: $segmentLabel',
            size: 30,
          ),
        );
      }
    }

    final origin = service.locationPoint(controller.originId ?? '');

    final destination = service.locationPoint(controller.destinationId ?? '');

    if (origin != null) {
      markers.add(
        _marker(
          point: origin,
          color: Colors.green,
          icon: Icons.trip_origin,
          label: controller.selectedOrigin != null
              ? RouteDisplayResolver.normalizeLocationName(
                  controller.selectedOrigin!.name,
                )
              : 'Lokasi asal',
        ),
      );
    }

    if (destination != null) {
      markers.add(
        _marker(
          point: destination,
          color: Colors.red,
          icon: Icons.location_on,
          label: controller.selectedDestination != null
              ? RouteDisplayResolver.normalizeLocationName(
                  controller.selectedDestination!.name,
                )
              : 'Lokasi tujuan',
        ),
      );
    }

    _markerCacheKey = key;
    _cachedMarkers = markers;
    return markers;
  }

  Widget _buildMapSimulationHud() {
    final plan = _simulationPlan;
    if (plan == null || !plan.isValid) {
      return const SizedBox.shrink();
    }

    if (_simPlaybackState == SimulationPlaybackState.idle) {
      return Material(
        key: const Key('sim_map_hud'),
        color: Colors.white.withValues(alpha: 0.94),
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Simulasi ${plan.algorithm}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF172554),
                      ),
                    ),
                    Text(
                      '${plan.originName} → ${plan.destinationName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('sim_map_start_button'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(fontSize: 11.5),
                ),
                onPressed: _startSimulation,
                icon: const Icon(Icons.play_arrow, size: 16),
                label: const Text('Simulasi'),
              ),
            ],
          ),
        ),
      );
    }

    return ValueListenableBuilder<SimulationSnapshot?>(
      valueListenable: _simSnapshot,
      builder: (context, snapshot, _) {
        final active = snapshot ?? plan.snapshotAt(0);
        final isPlaying = _simPlaybackState == SimulationPlaybackState.playing;
        final isPaused = _simPlaybackState == SimulationPlaybackState.paused;
        final isCompleted =
            _simPlaybackState == SimulationPlaybackState.completed ||
            active.isArrived;

        final badgeColor = isCompleted
            ? const Color(0xFF16A34A)
            : (active.markerMode == SimulationMarkerMode.walking
                  ? const Color(0xFF0F172A)
                  : active.activeColor);
        final badgeIcon = isCompleted
            ? Icons.check_rounded
            : (active.markerMode == SimulationMarkerMode.walking
                  ? Icons.directions_walk_rounded
                  : Icons.directions_bus_rounded);

        return Material(
          key: const Key('sim_map_hud'),
          color: Colors.white.withValues(alpha: 0.95),
          elevation: 3,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(badgeIcon, color: Colors.white, size: 17),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active.statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        '${formatIndoNumber(active.progressPercent)}% • '
                        '${active.currentLocation}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (isPlaying)
                  IconButton(
                    key: const Key('sim_map_pause_button'),
                    tooltip: 'Jeda',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: _pauseSimulation,
                    icon: const Icon(Icons.pause_rounded),
                  ),
                if (isPaused)
                  IconButton(
                    key: const Key('sim_map_resume_button'),
                    tooltip: 'Lanjutkan',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: _resumeSimulation,
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                if (isCompleted)
                  IconButton(
                    key: const Key('sim_map_restart_button'),
                    tooltip: 'Ulangi',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: _restartSimulation,
                    icon: const Icon(Icons.replay_rounded),
                  ),
                IconButton(
                  key: const Key('sim_map_stop_button'),
                  tooltip: 'Hentikan',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: _stopSimulation,
                  icon: const Icon(Icons.stop_rounded),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _legendItem(
    String label,
    Color color,
    bool selected,
    ValueChanged<bool> onChanged,
  ) {
    return FilterChip(
      avatar: CircleAvatar(backgroundColor: color, radius: 6),
      label: Text(label),
      selected: selected,
      onSelected: onChanged,
    );
  }

  void _zoom(double delta) {
    if (!_mapReady) {
      return;
    }

    final camera = _mapController.camera;

    _mapController.move(
      camera.center,
      (camera.zoom + delta).clamp(3.0, 19.0).toDouble(),
    );
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    _simController.dispose();
    _simSnapshot.dispose();
    _mapController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          Text(
            'Peta perjalanan',
            style: Theme.of(context).textTheme.titleLarge,
          ),

          if (controller.isLoading) const LinearProgressIndicator(),

          if (controller.repository == null && controller.error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                controller.error!,
                style: const TextStyle(color: Colors.red),
              ),
            ),

          if (geometry != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                geometry!.usesNetworkGeometry
                    ? 'Dataset ${geometry!.repository.datasetVersion} | OSMnx Network'
                    : 'Dataset ${geometry!.repository.datasetVersion} | Legacy',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

          const SizedBox(height: 8),

          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _legendItem('UCS', _ucsColor, _showUcs, (value) {
                controller.setShowUcsLayer(value);
              }),
              _legendItem('Greedy', _greedyColor, _showGreedy, (value) {
                controller.setShowGreedyLayer(value);
              }),
              _legendItem('Jalan kaki', _walkingColor, _showWalking, (value) {
                controller.setShowWalkingLayer(value);
              }),
              _legendItem('Konektor', _connectorColor, _showConnectors, (
                value,
              ) {
                controller.setShowConnectorsLayer(value);
              }),
              _legendItem('Kemacetan', _activeTrafficColor, _showTraffic, (
                value,
              ) {
                controller.setShowTrafficLayer(value);
              }),
              if (controller.previewedAlternative != null)
                InputChip(
                  key: const Key('preview_alternative_chip'),
                  avatar: const CircleAvatar(
                    backgroundColor: _alternativeColor,
                    radius: 6,
                  ),
                  label: Text(
                    'Pratinjau Yen: '
                    '${controller.previewedAlternative!.routeIds.join(" -> ")}',
                  ),
                  onDeleted: controller.clearAlternativePreview,
                ),
            ],
          ),

          const SizedBox(height: 12),
        ] else ...[
          if (controller.isLoading) const LinearProgressIndicator(),
          if (controller.repository == null && controller.error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                controller.error!,
                style: const TextStyle(color: Colors.red),
              ),
            ),
        ],

        SizedBox(
          height: 500,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _serangCenter,
                    initialZoom: 12,
                    minZoom: 3,
                    maxZoom: 19,
                    onMapReady: () {
                      _mapReady = true;
                      _fitRoutes();
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName:
                          'com.example.transit_route_optimizer',
                    ),
                    PolylineLayer(polylines: _buildPolylines()),
                    MarkerLayer(markers: _buildMarkers()),
                    ValueListenableBuilder<SimulationSnapshot?>(
                      valueListenable: _simSnapshot,
                      builder: (context, snapshot, _) {
                        if (snapshot == null) {
                          return const SizedBox.shrink();
                        }
                        return MarkerLayer(
                          markers: [
                            Marker(
                              point: snapshot.position,
                              width: 52,
                              height: 52,
                              child: JourneySimulationMarker(
                                snapshot: snapshot,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        color: Colors.white,
                        child: const Text(
                          '© OpenStreetMap contributors',
                          style: TextStyle(fontSize: 10, color: Colors.black87),
                        ),
                      ),
                    ),
                  ],
                ),

                Positioned(
                  left: 12,
                  top: 12,
                  right: 72,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: _buildMapSimulationHud(),
                    ),
                  ),
                ),

                Positioned(
                  right: 12,
                  top: 12,
                  child: Card(
                    child: Column(
                      children: [
                        IconButton(
                          tooltip: 'Perbesar',
                          onPressed: () => _zoom(1),
                          icon: const Icon(Icons.add),
                        ),
                        IconButton(
                          tooltip: 'Perkecil',
                          onPressed: () => _zoom(-1),
                          icon: const Icon(Icons.remove),
                        ),
                        IconButton(
                          tooltip: 'Fokus pada rute',
                          onPressed: _fitRoutes,
                          icon: const Icon(Icons.center_focus_strong),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        const Text(
          'Marker ungu: perpindahan angkot. '
          'Garis kemacetan putus-putus: segmen simulasi. '
          'Garis lebih tebal: segmen utama.',
          style: TextStyle(fontSize: 12),
        ),

        JourneySimulationPanel(
          plan: _simulationPlan,
          snapshotListenable: _simSnapshot,
          playbackState: _simPlaybackState,
          speedMultiplier: _simSpeed,
          followCamera: _followCamera,
          geometryMode: _simGeometryMode,
          hasOsrmGeometry:
              (_resolveActiveSimulationRoute() != null
                  ? controller
                        .osrmEstimateFor(_resolveActiveSimulationRoute()!)
                        ?.hasAnyGeometry
                  : null) ==
              true,
          onGeometryModeChanged: _changeSimulationGeometryMode,
          selectedAlgorithm: _simAlgorithm,
          hasUcs: controller.ucsResult?.found == true,
          hasGreedy: controller.greedyResult?.found == true,
          onAlgorithmChanged: _changeSimulationAlgorithm,
          onStart: _startSimulation,
          onPause: _pauseSimulation,
          onResume: _resumeSimulation,
          onRestart: _restartSimulation,
          onStop: _stopSimulation,
          onSpeedChanged: _changeSimulationSpeed,
          onFollowCameraChanged: (value) {
            setState(() => _followCamera = value);
          },
        ),

        if (controller.usesDynamicTraffic) _dynamicTrafficSummary(),

        const SizedBox(height: 6),

        Text(
          geometry?.usesNetworkGeometry == true
              ? 'Jalur angkot dan jalan kaki mengikuti geometri '
                    'jaringan OpenStreetMap yang diolah dengan OSMnx. '
                    'Konektor hijau putus-putus belum diverifikasi '
                    'di lapangan. Kemacetan merupakan simulasi.'
              : 'Dataset lama menggunakan garis penghubung '
                    'antar-node. Kemacetan merupakan simulasi.',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
  }
}
