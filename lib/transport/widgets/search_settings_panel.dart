import 'package:flutter/material.dart';

import '../controllers/route_search_controller.dart';
import '../models/graph_edge.dart';

class SearchSettingsPanel extends StatelessWidget {
  final RouteSearchController controller;

  const SearchSettingsPanel({super.key, required this.controller});

  Widget _field<T>({
    required String label,
    required IconData icon,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T>? onChanged,
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: options.entries.map((entry) {
            return DropdownMenuItem<T>(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: onChanged == null
              ? null
              : (selected) {
                  if (selected != null) {
                    onChanged(selected);
                  }
                },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        if (!controller.isReady) {
          return const SizedBox.shrink();
        }

        final enabled = !controller.isSearching;
        final scenario = controller.selectedScenario;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Pengaturan perjalanan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),

            _field<OptimizationObjective>(
              label: 'Kriteria optimasi',
              icon: Icons.route_outlined,
              value: controller.objective,
              options: const {
                OptimizationObjective.distance: 'Jarak terpendek',
                OptimizationObjective.time: 'Waktu tercepat',
                OptimizationObjective.fare: 'Tarif termurah',
              },
              onChanged: enabled ? controller.setObjective : null,
            ),

            const SizedBox(height: 16),

            _field<SearchMode>(
              label: 'Algoritma pencarian',
              icon: Icons.account_tree_outlined,
              value: controller.mode,
              options: const {
                SearchMode.ucs: 'Uniform Cost Search',
                SearchMode.greedy: 'Greedy Best-First Search',
                SearchMode.compare: 'Compare UCS dan Greedy',
              },
              onChanged: enabled ? controller.setMode : null,
            ),

            const SizedBox(height: 16),

            _field<PassengerType>(
              label: 'Jenis penumpang',
              icon: Icons.person_outline,
              value: controller.passengerType,
              options: const {
                PassengerType.general: 'Umum',
                PassengerType.student: 'Pelajar',
              },
              onChanged: enabled ? controller.setPassengerType : null,
            ),

            const SizedBox(height: 8),

            Text(
              controller.passengerType == PassengerType.student
                  ? 'Tarif pelajar: Rp${controller.repository!.config.fareStudentIdr} per naik angkot'
                  : 'Tarif umum: Rp${controller.repository!.config.fareGeneralIdr} per naik angkot',
              style: Theme.of(context).textTheme.bodySmall,
            ),

            if (controller.objective == OptimizationObjective.fare &&
                controller.passengerType == PassengerType.student)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Optimasi menggunakan bobot tarif umum. '
                  'Hasil tarif ditampilkan sesuai tarif pelajar.',
                  style: TextStyle(fontSize: 12),
                ),
              ),

            const SizedBox(height: 16),

            _field<String>(
              label: 'Kondisi lalu lintas',
              icon: Icons.traffic_outlined,
              value: controller.scenarioId,
              options: {
                for (final item in controller.scenarios) item.id: item.name,
              },
              onChanged: enabled ? controller.setScenario : null,
            ),

            const SizedBox(height: 12),

            if (scenario != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      scenario.closed
                          ? 'Status: jalan ditutup (mencari jalan lain)'
                          : RouteSearchController.trafficDelayMinutesForScenario(
                                  scenario.id,
                                ) >
                                0
                          ? 'Tambahan waktu: +${RouteSearchController.trafficDelayMinutesForScenario(scenario.id)} menit'
                          : 'Tambahan waktu: +0 menit (Normal)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      controller.usesDynamicTraffic
                          ? controller.dynamicTrafficPlan == null
                                ? scenario.closed ||
                                          RouteSearchController.trafficDelayMinutesForScenario(
                                                scenario.id,
                                              ) >
                                              0
                                      ? 'Segmen terdampak ditentukan setelah '
                                            'pencarian rute'
                                      : 'Tidak ada penambahan bobot waktu'
                                : controller.dynamicTrafficPlan!.isNormal
                                ? 'Tidak ada penambahan bobot waktu'
                                : 'Segmen terdampak: '
                                      '${controller.affectedTrafficEdgeCount}'
                          : scenario.closed ||
                                RouteSearchController.trafficDelayMinutesForScenario(
                                      scenario.id,
                                    ) >
                                    0
                          ? 'Segmen terdampak: '
                                '${scenario.affectedEdgeIds.length}'
                          : 'Tidak ada penambahan bobot waktu',
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Simulasi kemacetan: ringan +5 mnt, sedang +10 mnt, '
                      'berat +15 mnt, sangat berat +20 mnt. '
                      'Bukan lalu lintas real-time.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
