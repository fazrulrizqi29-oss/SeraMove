import 'package:flutter/material.dart';

import '../algorithms/history_store.dart';
import '../transport/controllers/route_search_controller.dart';
import '../transport/models/algorithm_calculation_trace.dart';
import '../transport/models/graph_edge.dart';
import '../transport/models/route_result.dart';
import '../transport/services/osrm_routing_service.dart';
import '../transport/services/route_display_resolver.dart';
import '../transport/widgets/algorithm_calculation_panel.dart';
import '../transport/widgets/alternative_routes_panel.dart';
import '../transport/widgets/location_selection_panel.dart';
import '../transport/widgets/transport_map_view.dart';

class SeraMoveScreen extends StatefulWidget {
  const SeraMoveScreen({super.key});

  @override
  State<SeraMoveScreen> createState() => _SeraMoveScreenState();
}

class _SeraMoveScreenState extends State<SeraMoveScreen> {
  final controller = RouteSearchController(
    assetDirectory: 'assets/data_v1_2_0',
  );

  List<Map<String, dynamic>> history = [];
  RouteResult? lastSaved;
  bool replaying = false;
  bool saving = false;
  Object? _lastScreenSnapshot;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onChanged);
    HistoryStore.version.addListener(_loadHistory);
    controller.initialize();
    _loadHistory();
  }

  @override
  void dispose() {
    HistoryStore.version.removeListener(_loadHistory);
    controller.removeListener(_onChanged);
    controller.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final data = await HistoryStore.getAll();

    if (!mounted) return;

    setState(() {
      history = data
          .where((item) => item['datasetVersion'] == '1.2.0')
          .toList();
    });
  }

  void _onChanged() {
    if (!mounted) return;

    final snapshot = (
      controller.isReady,
      controller.isSearching,
      controller.isEstimatingOsrm,
      controller.error,
      controller.ucsResult,
      controller.greedyResult,
      controller.ucsOsrmEstimate,
      controller.greedyOsrmEstimate,
      controller.mode,
      controller.objective,
      controller.scenarioId,
      controller.passengerType,
      controller.showUcsLayer,
      controller.showGreedyLayer,
      controller.showWalkingLayer,
      controller.showConnectorsLayer,
      controller.showTrafficLayer,
      controller.previewedAlternative,
    );

    if (snapshot != _lastScreenSnapshot) {
      _lastScreenSnapshot = snapshot;
      setState(() {});
    }

    if (controller.isSearching || replaying || saving) {
      return;
    }

    if (controller.error != null) return;

    final ucs = controller.ucsResult;
    final greedy = controller.greedyResult;

    final route = ucs?.found == true ? ucs : greedy;

    if (route == null || !route.found || identical(route, lastSaved)) {
      return;
    }

    lastSaved = route;
    _saveHistory(route);
  }

  Future<void> _saveHistory(RouteResult route) async {
    saving = true;

    try {
      await HistoryStore.saveIfEnabled(
        origin: controller.selectedOrigin?.name ?? route.originId,
        destination:
            controller.selectedDestination?.name ?? route.destinationId,
        algorithm: controller.mode.name,
        distance: route.distanceKm,
        metadata: {
          'datasetVersion': '1.2.0',
          'originId': route.originId,
          'destinationId': route.destinationId,
          'objective': controller.objective.name,
          'scenarioId': controller.scenarioId,
          'passengerType': controller.passengerType.name,
          'mode': controller.mode.name,
          'ucsResult': controller.ucsResult?.toJson(),
          'greedyResult': controller.greedyResult?.toJson(),
          'timeMinutes': route.timeMinutes,
          'fare': controller.displayedFare(route),
          'routeIds': route.routeIds,
          'transferCount': route.transferCount,
        },
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Riwayat gagal disimpan: $error')),
        );
      }
    } finally {
      saving = false;
    }
  }

  Future<void> _replay(Map<String, dynamic> item) async {
    if (controller.isSearching || !controller.isReady || saving) {
      return;
    }

    replaying = true;

    try {
      controller.setOrigin(item['originId'] as String);
      controller.setDestination(item['destinationId'] as String);

      controller.setObjective(
        OptimizationObjective.values.byName(item['objective'] as String),
      );

      controller.setMode(SearchMode.values.byName(item['mode'] as String));

      controller.setPassengerType(
        PassengerType.values.byName(item['passengerType'] as String),
      );

      controller.setScenario(item['scenarioId'] as String);

      await controller.search(includeAlternatives: false);

      lastSaved = controller.ucsResult?.found == true
          ? controller.ucsResult
          : controller.greedyResult;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Riwayat tidak dapat dibuka: $error')),
        );
      }
    } finally {
      replaying = false;
    }
  }

  Widget _section(String title, Widget child) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF172554),
              ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _osrmBadge(OsrmRouteEstimate estimate) {
    final isLive = estimate.isLive;
    final bgColor = isLive ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7);
    final fgColor = isLive ? const Color(0xFF166534) : const Color(0xFF92400E);

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isLive ? Icons.verified_outlined : Icons.info_outline,
                size: 15,
                color: fgColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  estimate.sourceLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ),
            ],
          ),
          if (estimate.legs.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              'Rincian segmen perjalanan:',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 3),
            for (final leg in estimate.legs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      leg.isWalking
                          ? Icons.directions_walk_rounded
                          : Icons.directions_bus_rounded,
                      size: 13,
                      color: leg.isWalking
                          ? const Color(0xFF475569)
                          : const Color(0xFF2563EB),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        leg.label,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${formatIndoNumber(leg.distanceKm)} km · '
                      '${formatIndoNumber(leg.durationMinutes)} mnt',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            if (estimate.trafficDelayMinutes > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 13,
                      color: Color(0xFF9A3412),
                    ),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text(
                        'Tambahan kemacetan',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                    ),
                    Text(
                      '+${formatIndoNumber(estimate.trafficDelayMinutes)} mnt',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF9A3412),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _trafficWeightBadge(RouteResult route) {
    final delay = controller.selectedTrafficDelayMinutes;
    final scenarioName = controller.selectedScenario?.name ?? '';
    final eval = route.algorithm == 'Greedy'
        ? controller.greedyRerouting
        : controller.ucsRerouting;
    final isClosureBlocked = eval?.normalPathBlocked == true;
    final isClosureActive = controller.isClosureScenario && route.found;

    if (delay <= 0 && !isClosureBlocked && !isClosureActive) {
      return const SizedBox.shrink();
    }

    final Color bgColor;
    final Color fgColor;
    final IconData icon;
    final String message;

    if (isClosureBlocked) {
      bgColor = const Color(0xFFFEE2E2);
      fgColor = const Color(0xFF991B1B);
      icon = Icons.alt_route_rounded;
      message =
          'Jalan ditutup — rute dialihkan ke jalur alternatif yang tersedia.';
    } else if (delay > 0) {
      bgColor = delay >= 15 ? const Color(0xFFFEE2E2) : const Color(0xFFFFEDD5);
      fgColor = delay >= 15 ? const Color(0xFF991B1B) : const Color(0xFF9A3412);
      icon = Icons.warning_amber_rounded;
      message =
          'Bobot bertambah: +$delay menit ($scenarioName). '
          'Waktu tempuh sudah mencakup tambahan kemacetan.';
    } else {
      bgColor = const Color(0xFFFEF3C7);
      fgColor = const Color(0xFF92400E);
      icon = Icons.block_rounded;
      message =
          'Penutupan jalan aktif — rute dipilih menghindari segmen tertutup.';
    }

    return Container(
      key: Key('traffic_weight_badge_${route.algorithm.toLowerCase()}'),
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: fgColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: fgColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _routeMetrics(RouteResult route) {
    if (!route.found) {
      return Text(route.failureReason ?? 'Rute tidak ditemukan');
    }

    final estimate = controller.osrmEstimateFor(route);
    final displayedDistance = estimate?.distanceKm ?? route.distanceKm;
    final displayedTime =
        estimate?.timeMinutes ?? controller.displayedTimeMinutes(route);
    final displayedWalking =
        estimate?.walkingDistanceKm ?? route.walkingDistanceKm;
    final displayedCost = switch (route.objective) {
      OptimizationObjective.distance => displayedDistance,
      OptimizationObjective.time => displayedTime,
      OptimizationObjective.fare => route.totalCost,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _trafficWeightBadge(route),
        _metric('Trayek', route.routeIds.join(' -> ')),
        _metric('Jarak', '${formatIndoNumber(displayedDistance)} km'),
        _metric('Waktu', '${formatIndoNumber(displayedTime)} menit'),
        _metric('Tarif', formatIndoRupiah(controller.displayedFare(route))),
        _metric('Perpindahan', '${route.transferCount} kali'),
        _metric('Jalan kaki', '${formatIndoNumber(displayedWalking)} km'),
        _metric(
          'Biaya objektif',
          formatObjectiveValue(displayedCost, route.objective),
        ),
        if (controller.isEstimatingOsrm && estimate == null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Menghitung estimasi jarak & waktu OSRM...',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          )
        else if (estimate != null)
          _osrmBadge(estimate),
      ],
    );
  }

  AlgorithmCalculationTrace? _traceFor(RouteResult? route) {
    final repo = controller.repository;
    if (route == null || !route.found || repo == null) {
      return null;
    }

    return CalculationTraceBuilder.build(
      route: route,
      repository: repo,
      passengerType: controller.passengerType,
      trafficPlan: controller.dynamicTrafficPlan,
      scenarioName: controller.selectedScenario?.name,
    );
  }

  Widget _result(RouteResult route) {
    return _section(
      route.algorithm == 'Greedy'
          ? 'GREEDY BEST-FIRST SEARCH'
          : 'UNIFORM COST SEARCH (UCS)',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _routeMetrics(route),
          _metric('Simpul diekspansi', '${route.expandedNodes} simpul'),
          _metric(
            'Waktu eksekusi',
            '${formatIndoNumber(route.executionTimeMs)} ms',
          ),
        ],
      ),
    );
  }

  Widget _calculationSection() {
    final ucsTrace = _traceFor(controller.ucsResult);
    final greedyTrace = _traceFor(controller.greedyResult);

    if (ucsTrace == null && greedyTrace == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ucsTrace != null) AlgorithmCalculationPanel(trace: ucsTrace),
        if (greedyTrace != null) AlgorithmCalculationPanel(trace: greedyTrace),
        if (ucsTrace != null && greedyTrace != null)
          AlgorithmComparisonSummaryCard(
            ucsTrace: ucsTrace,
            greedyTrace: greedyTrace,
            ucsOsrmEstimate: controller.ucsOsrmEstimate,
            greedyOsrmEstimate: controller.greedyOsrmEstimate,
          ),
      ],
    );
  }

  Widget _comparison() {
    final ucs = controller.ucsResult;
    final greedy = controller.greedyResult;

    if (ucs == null || greedy == null || !ucs.found || !greedy.found) {
      return const SizedBox.shrink();
    }

    final ucsCost = controller.displayedObjectiveCost(ucs);
    final greedyCost = controller.displayedObjectiveCost(greedy);
    final difference = greedyCost - ucsCost;
    final equal = difference.abs() < 0.000001;

    final gap = ucsCost > 0 ? difference / ucsCost * 100 : null;
    final trafficDelay = controller.selectedTrafficDelayMinutes;

    return _section(
      'Perbandingan algoritma',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _metric('Objektif', objectiveIndonesianLabel(controller.objective)),
          if (trafficDelay > 0)
            _metric('Tambahan kemacetan', '+$trafficDelay menit'),
          _metric('UCS', formatObjectiveValue(ucsCost, ucs.objective)),
          _metric('Greedy', formatObjectiveValue(greedyCost, greedy.objective)),
          if (gap != null)
            _metric('Gap Greedy', '${formatIndoNumber(gap, decimals: 2)}%'),
          const Divider(),
          Text(
            equal
                ? 'Kedua algoritma menghasilkan bobot yang sama.'
                : difference > 0
                ? 'UCS menghasilkan bobot lebih rendah.'
                : 'Greedy menghasilkan bobot lebih rendah. '
                      'Hasil perlu diperiksa.',
          ),
        ],
      ),
    );
  }

  Widget _alternatives() {
    if (!controller.isReady) {
      return const SizedBox.shrink();
    }

    return AlternativeRoutesPanel(controller: controller);
  }

  Widget _history() {
    return _section(
      'Riwayat pencarian',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (history.isEmpty) const Text('Belum ada riwayat dataset v1.2.0.'),
          for (final item in history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${RouteDisplayResolver.normalizeLocationName(item['origin']?.toString() ?? '')}'
                ' → '
                '${RouteDisplayResolver.normalizeLocationName(item['destination']?.toString() ?? '')}',
              ),
              subtitle: Text(
                '${item['algorithm']} | ${item['objective']}\n'
                '${item['scenarioId']} | ${item['date']}',
              ),
              trailing: IconButton(
                tooltip: 'Cari ulang',
                icon: const Icon(Icons.replay),
                onPressed: controller.isSearching || saving
                    ? null
                    : () => _replay(item),
              ),
            ),
        ],
      ),
    );
  }

  Widget _layerLegendChip(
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

  Widget _mapVisualizationSidebarCard() {
    final geometry = controller.geometryService;
    return _section(
      'Visualisasi jaringan transportasi',
      Column(
        key: const Key('sidebar_map_legend_card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Peta perjalanan',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          if (geometry != null)
            Text(
              geometry.usesNetworkGeometry
                  ? 'Dataset ${geometry.repository.datasetVersion} | OSMnx Network'
                  : 'Dataset ${geometry.repository.datasetVersion} | Legacy',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _layerLegendChip(
                'UCS',
                const Color(0xFF2563EB),
                controller.showUcsLayer,
                controller.setShowUcsLayer,
              ),
              _layerLegendChip(
                'Greedy',
                const Color(0xFFEA580C),
                controller.showGreedyLayer,
                controller.setShowGreedyLayer,
              ),
              _layerLegendChip(
                'Jalan kaki',
                const Color(0xFF64748B),
                controller.showWalkingLayer,
                controller.setShowWalkingLayer,
              ),
              _layerLegendChip(
                'Konektor',
                const Color(0xFF0D9488),
                controller.showConnectorsLayer,
                controller.setShowConnectorsLayer,
              ),
              _layerLegendChip(
                'Kemacetan',
                const Color(0xFFDC2626),
                controller.showTrafficLayer,
                controller.setShowTrafficLayer,
              ),
              if (controller.previewedAlternative != null)
                InputChip(
                  key: const Key('preview_alternative_chip'),
                  avatar: const CircleAvatar(
                    backgroundColor: Color(0xFF7C3AED),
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
        ],
      ),
    );
  }

  Widget _settings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section(
          'Pengaturan perjalanan',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LocationSelectionPanel(controller: controller),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: controller.isSearching ? null : controller.reset,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset'),
              ),
            ],
          ),
        ),
        _mapVisualizationSidebarCard(),
        _history(),
      ],
    );
  }

  Widget _map() {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TransportMapView(controller: controller, showHeader: false),
            const SizedBox(height: 8),
            Text(
              'Dataset v1.2.0 | '
              '${controller.locations.length} lokasi terlayani',
              style: const TextStyle(fontSize: 12),
            ),
            const Text(
              'Data jaringan dan geometri berasal dari OpenStreetMap. '
              'Konektor belum diverifikasi di lapangan. '
              'Kondisi kemacetan merupakan simulasi.',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.isSearching) const LinearProgressIndicator(),
        if (controller.ucsResult != null) _result(controller.ucsResult!),
        if (controller.greedyResult != null) _result(controller.greedyResult!),
        _comparison(),
        _calculationSection(),
        _alternatives(),
        if (controller.ucsResult == null &&
            controller.greedyResult == null &&
            !controller.isSearching)
          _section(
            'Hasil pencarian',
            const Text('Pilih lokasi dan mulai pencarian rute.'),
          ),
      ],
    );
  }

  Widget _scroll(Widget child) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1200) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 320, child: _scroll(_settings())),
              Expanded(child: _scroll(_map())),
              SizedBox(width: 370, child: _scroll(_results())),
            ],
          );
        }

        if (constraints.maxWidth >= 850) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 310, child: _scroll(_settings())),
              Expanded(child: _scroll(Column(children: [_map(), _results()]))),
            ],
          );
        }

        return _scroll(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_settings(), _map(), _results()],
          ),
        );
      },
    );
  }
}
