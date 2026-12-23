import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/algorithm_calculation_trace.dart';
import '../models/journey_simulation.dart';

class JourneySimulationPanel extends StatelessWidget {
  final JourneySimulationPlan? plan;
  final ValueListenable<SimulationSnapshot?> snapshotListenable;
  final SimulationPlaybackState playbackState;
  final double speedMultiplier;
  final bool followCamera;
  final SimulationGeometryMode geometryMode;
  final bool hasOsrmGeometry;
  final ValueChanged<SimulationGeometryMode>? onGeometryModeChanged;
  final String selectedAlgorithm;
  final bool hasUcs;
  final bool hasGreedy;
  final ValueChanged<String> onAlgorithmChanged;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRestart;
  final VoidCallback onStop;
  final ValueChanged<double> onSpeedChanged;
  final ValueChanged<bool> onFollowCameraChanged;

  const JourneySimulationPanel({
    super.key,
    required this.plan,
    required this.snapshotListenable,
    required this.playbackState,
    required this.speedMultiplier,
    required this.followCamera,
    this.geometryMode = SimulationGeometryMode.osmNetwork,
    this.hasOsrmGeometry = false,
    this.onGeometryModeChanged,
    required this.selectedAlgorithm,
    required this.hasUcs,
    required this.hasGreedy,
    required this.onAlgorithmChanged,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onRestart,
    required this.onStop,
    required this.onSpeedChanged,
    required this.onFollowCameraChanged,
  });

  static const List<double> speedOptions = [0.5, 1.0, 2.0, 4.0];

  String _formatSpeed(double speed) {
    if (speed == speed.roundToDouble()) {
      return '${speed.toInt()}×';
    }
    return '${formatIndoNumber(speed, decimals: 1)}×';
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              softWrap: true,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArrivalBanner(JourneySimulationPlan activePlan) {
    return Container(
      key: const Key('sim_arrival_banner'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFDCFCE7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF86EFAC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.3, end: 1.0),
                duration: const Duration(milliseconds: 450),
                curve: Curves.elasticOut,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF15803D),
                  size: 26,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Anda telah sampai di tujuan',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF14532D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _infoRow(
            'Total jarak',
            '${formatIndoNumber(activePlan.totalDistanceKm)} km',
          ),
          _infoRow(
            'Total waktu perjalanan',
            '${formatIndoNumber(activePlan.totalTimeMinutes)} menit',
          ),
          _infoRow('Tarif', formatIndoRupiah(activePlan.totalFareIdr)),
          _infoRow('Jumlah perpindahan', '${activePlan.totalTransfers} kali'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activePlan = plan;
    if (activePlan == null || !activePlan.isValid) {
      return const SizedBox.shrink();
    }

    final isIdle = playbackState == SimulationPlaybackState.idle;
    final isPlaying = playbackState == SimulationPlaybackState.playing;
    final isPaused = playbackState == SimulationPlaybackState.paused;
    final isCompleted = playbackState == SimulationPlaybackState.completed;

    return Card(
      key: const Key('journey_simulation_panel'),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Simulasi Perjalanan',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF172554),
                  ),
                ),
                if (hasUcs && hasGreedy)
                  SegmentedButton<String>(
                    key: const Key('sim_algorithm_selector'),
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11.5),
                    ),
                    segments: const [
                      ButtonSegment(value: 'UCS', label: Text('UCS')),
                      ButtonSegment(value: 'Greedy', label: Text('Greedy')),
                    ],
                    selected: {selectedAlgorithm},
                    onSelectionChanged: (values) {
                      if (values.isNotEmpty) {
                        onAlgorithmChanged(values.first);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (isIdle || isCompleted)
                  FilledButton.icon(
                    key: const Key('sim_start_button'),
                    onPressed: onStart,
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Mulai Simulasi'),
                  ),
                if (isPlaying)
                  FilledButton.tonalIcon(
                    key: const Key('sim_pause_button'),
                    onPressed: onPause,
                    icon: const Icon(Icons.pause, size: 18),
                    label: const Text('Jeda'),
                  ),
                if (isPaused)
                  FilledButton.icon(
                    key: const Key('sim_resume_button'),
                    onPressed: onResume,
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Lanjutkan'),
                  ),
                if (!isIdle)
                  OutlinedButton.icon(
                    key: const Key('sim_restart_button'),
                    onPressed: onRestart,
                    icon: const Icon(Icons.replay, size: 17),
                    label: const Text('Ulangi'),
                  ),
                if (!isIdle)
                  OutlinedButton.icon(
                    key: const Key('sim_stop_button'),
                    onPressed: onStop,
                    icon: const Icon(Icons.stop, size: 17),
                    label: const Text('Hentikan'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Kecepatan:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                for (final speed in speedOptions)
                  ChoiceChip(
                    key: Key('sim_speed_$speed'),
                    label: Text(_formatSpeed(speed)),
                    selected: (speedMultiplier - speed).abs() < 0.01,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onSpeedChanged(speed),
                  ),
                FilterChip(
                  key: const Key('sim_follow_camera_toggle'),
                  label: const Text('Ikuti kendaraan'),
                  selected: followCamera,
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    followCamera ? Icons.my_location : Icons.location_searching,
                    size: 15,
                  ),
                  onSelected: onFollowCameraChanged,
                ),
                if (hasOsrmGeometry && onGeometryModeChanged != null) ...[
                  ChoiceChip(
                    key: const Key('sim_geometry_osm'),
                    label: const Text('Jalur OSM'),
                    selected: geometryMode == SimulationGeometryMode.osmNetwork,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onGeometryModeChanged!(
                      SimulationGeometryMode.osmNetwork,
                    ),
                  ),
                  ChoiceChip(
                    key: const Key('sim_geometry_osrm'),
                    label: const Text('Jalur OSRM'),
                    selected: geometryMode == SimulationGeometryMode.osrmRoute,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onGeometryModeChanged!(
                      SimulationGeometryMode.osrmRoute,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<SimulationSnapshot?>(
              valueListenable: snapshotListenable,
              builder: (context, snapshot, _) {
                final active = snapshot ?? activePlan.snapshotAt(0);
                final effectiveProgress = isIdle ? 0.0 : active.progress;
                final routeLabel =
                    active.activeRouteId != null &&
                        active.activeRouteId!.isNotEmpty
                    ? 'Trayek ${active.activeRouteId}'
                    : (active.markerMode == SimulationMarkerMode.walking
                          ? 'Berjalan kaki'
                          : '-');

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            key: const Key('sim_progress_bar'),
                            value: effectiveProgress,
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${formatIndoNumber(effectiveProgress * 100)}%',
                          key: const Key('sim_progress_percent'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF172554),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _infoRow(
                            'Aktivitas',
                            isIdle
                                ? 'Siap memulai simulasi (${activePlan.algorithm})'
                                : active.statusText,
                          ),
                          _infoRow('Lokasi saat ini', active.currentLocation),
                          _infoRow('Lokasi berikutnya', active.nextLocation),
                          _infoRow('Trayek', routeLabel),
                          _infoRow(
                            'Jarak ditempuh',
                            '${formatIndoNumber(isIdle ? 0 : active.distanceTraveledKm)} km',
                          ),
                          _infoRow(
                            'Sisa jarak',
                            '${formatIndoNumber(isIdle ? activePlan.totalDistanceKm : active.remainingDistanceKm)} km',
                          ),
                          _infoRow(
                            'Estimasi waktu tersisa',
                            '${formatIndoNumber(isIdle ? activePlan.totalTimeMinutes : active.remainingTimeMinutes)} menit',
                          ),
                          _infoRow(
                            'Jumlah perpindahan',
                            '${isIdle ? 0 : active.completedTransfers} / ${activePlan.totalTransfers} kali',
                          ),
                          const Divider(height: 12),
                          Text(
                            'Durasi animasi: '
                            '${formatIndoNumber(activePlan.totalAnimationSeconds / speedMultiplier)} detik '
                            '(kecepatan ${_formatSpeed(speedMultiplier)}) • '
                            'Waktu perjalanan sebenarnya: '
                            '${formatIndoNumber(activePlan.totalTimeMinutes)} menit.',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                          ),
                          Text(
                            activePlan.geometryMode ==
                                        SimulationGeometryMode.osrmRoute &&
                                    activePlan.usesAnyOsrmGeometry
                                ? 'Lintasan animasi mengikuti geometri pencarian OSRM (fallback OSM pada segmen tanpa respons OSRM).'
                                : hasOsrmGeometry
                                ? 'Lintasan animasi selaras dengan jalur jaringan OSM yang digambar pada peta (estimasi jarak/waktu tetap dari OSRM).'
                                : 'Lintasan animasi selaras dengan jalur jaringan OSM dataset (OSRM tidak tersedia — mode fallback).',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCompleted) _buildArrivalBanner(activePlan),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
