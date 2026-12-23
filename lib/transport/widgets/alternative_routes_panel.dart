import 'package:flutter/material.dart';

import '../controllers/route_search_controller.dart';
import '../models/algorithm_calculation_trace.dart';
import '../models/route_result.dart';
import '../services/route_display_resolver.dart';

class AlternativeRoutesPanel extends StatefulWidget {
  final RouteSearchController controller;

  const AlternativeRoutesPanel({super.key, required this.controller});

  @override
  State<AlternativeRoutesPanel> createState() => _AlternativeRoutesPanelState();
}

class _AlternativeRoutesPanelState extends State<AlternativeRoutesPanel> {
  int? _selectedIndex;

  RouteSearchController get controller => widget.controller;

  String _formatTotalCost(RouteResult route) {
    return formatObjectiveValue(route.totalCost, route.objective);
  }

  String _closureStatus(RouteResult route) {
    final plan = controller.dynamicTrafficPlan;
    final hasClosure =
        plan?.isClosure == true || controller.selectedScenario?.closed == true;

    if (!hasClosure) {
      return 'Tidak ada penutupan';
    }

    return controller.alternativeViolatesClosure(route)
        ? 'Melanggar penutupan'
        : 'Aman dari penutupan';
  }

  List<int> _kOptions() {
    final options = <int>{2, 3, 5, 8, controller.maxAlternatives}.toList()
      ..sort();
    return options;
  }

  Widget _detailCard(RouteResult route, int rank) {
    final isValid = controller.isAlternativeValid(route);
    final violatesClosure = controller.alternativeViolatesClosure(route);
    final isPreviewed = identical(controller.previewedAlternative, route);

    return Container(
      key: Key('alternative_detail_$rank'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isPreviewed
              ? const Color(0xFF7C3AED)
              : Theme.of(context).dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Detail Alternatif #$rank: ${route.routeIds.join(' -> ')}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Validitas perjalanan: ${isValid ? 'Valid' : 'Tidak valid'}',
            style: TextStyle(
              color: isValid ? Colors.green.shade800 : Colors.red,
            ),
          ),
          Text(
            'Status penutupan: ${_closureStatus(route)}',
            style: TextStyle(
              color: violatesClosure ? Colors.red : Colors.grey.shade800,
            ),
          ),
          Text(
            'Total bobot (${objectiveIndonesianLabel(route.objective)}): ${_formatTotalCost(route)}',
          ),
          Text('Jarak: ${formatIndoNumber(route.distanceKm)} km'),
          Text('Waktu: ${formatIndoNumber(route.timeMinutes)} menit'),
          Text('Jalan kaki: ${formatIndoNumber(route.walkingDistanceKm)} km'),
          Text(
            'Tarif umum: ${formatIndoRupiah(route.fareGeneralIdr)} | '
            'Tarif pelajar: ${formatIndoRupiah(route.fareStudentIdr)}',
          ),
          Text(
            'Naik angkot: ${route.boardingCount} kali | '
            'Perpindahan: ${route.transferCount} kali | '
            'Segmen angkot: ${route.rideEdgeCount}',
          ),
          const SizedBox(height: 6),
          const Text(
            'Urutan segmen perjalanan:',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          ..._buildSegmentSequence(route),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: Key('preview_alternative_button_$rank'),
                onPressed: () {
                  controller.selectAlternativeForPreview(
                    isPreviewed ? null : route,
                  );
                },
                icon: Icon(isPreviewed ? Icons.visibility_off : Icons.map),
                label: Text(
                  isPreviewed ? 'Tutup pratinjau peta' : 'Lihat di peta',
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _selectedIndex = null),
                child: const Text('Tutup detail'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSegmentSequence(RouteResult route) {
    final repository = controller.repository;
    if (repository == null) {
      return const [];
    }

    final resolver = RouteDisplayResolver(repository);
    final labels = resolver.journeySegmentLabels(route.edges);
    return [
      for (var i = 0; i < labels.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            '${i + 1}. ${labels[i]}',
            softWrap: true,
            style: const TextStyle(fontSize: 11.5, color: Colors.black54),
          ),
        ),
    ];
  }

  Widget _headerCell(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: Color(0xFF172554),
        ),
      ),
    );
  }

  Widget _bodyCell(String text, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Text(
        text,
        softWrap: true,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildWideAlternativesTable(
    List<RouteResult> alternatives,
    int? activeIndex,
  ) {
    return Table(
      key: const Key('yen_alternatives_table'),
      columnWidths: const {
        0: FixedColumnWidth(34),
        1: FlexColumnWidth(1.5),
        2: FlexColumnWidth(0.9),
        3: FlexColumnWidth(0.95),
        4: FlexColumnWidth(1.0),
        5: FlexColumnWidth(0.85),
        6: FlexColumnWidth(1.0),
        7: FixedColumnWidth(48),
      },
      border: TableBorder.all(color: const Color(0xFFE2E8F0)),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
          children: [
            _headerCell('No.'),
            _headerCell('Alternatif Rute'),
            _headerCell('Jarak'),
            _headerCell('Waktu'),
            _headerCell('Tarif'),
            _headerCell('Transfer'),
            _headerCell('Total Cost'),
            _headerCell('Aksi'),
          ],
        ),
        for (var i = 0; i < alternatives.length; i++)
          TableRow(
            decoration: BoxDecoration(
              color: activeIndex == i
                  ? const Color(0xFF7C3AED).withValues(alpha: 0.08)
                  : Colors.white,
            ),
            children: [
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell('${i + 1}'),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell(
                  'Trayek ${alternatives[i].routeIds.join(' -> ')}',
                  bold: true,
                ),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell(
                  '${formatIndoNumber(alternatives[i].distanceKm)} km',
                ),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell(
                  '${formatIndoNumber(alternatives[i].timeMinutes)} mnt',
                ),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell(
                  formatIndoRupiah(controller.displayedFare(alternatives[i])),
                ),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell('${alternatives[i].transferCount} kali'),
              ),
              InkWell(
                onTap: () => _toggleSelected(activeIndex, i),
                child: _bodyCell(_formatTotalCost(alternatives[i]), bold: true),
              ),
              Center(
                child: IconButton(
                  key: Key('map_preview_icon_${i + 1}'),
                  tooltip:
                      identical(
                        controller.previewedAlternative,
                        alternatives[i],
                      )
                      ? 'Tutup pratinjau peta'
                      : 'Lihat di peta',
                  icon: Icon(
                    identical(controller.previewedAlternative, alternatives[i])
                        ? Icons.visibility_off
                        : Icons.map_outlined,
                    color: const Color(0xFF7C3AED),
                  ),
                  onPressed: () {
                    final route = alternatives[i];
                    controller.selectAlternativeForPreview(
                      identical(controller.previewedAlternative, route)
                          ? null
                          : route,
                    );
                    setState(() => _selectedIndex = i);
                  },
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildVerticalAlternativesCards(
    List<RouteResult> alternatives,
    int? activeIndex,
  ) {
    return Column(
      key: const Key('yen_alternatives_table'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < alternatives.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _toggleSelected(activeIndex, i),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: activeIndex == i
                      ? const Color(0xFF7C3AED).withValues(alpha: 0.08)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: activeIndex == i
                        ? const Color(0xFF7C3AED)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '${i + 1}. Trayek ${alternatives[i].routeIds.join(' -> ')}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF172554),
                            ),
                          ),
                        ),
                        IconButton(
                          key: Key('map_preview_icon_${i + 1}'),
                          constraints: const BoxConstraints(),
                          padding: const EdgeInsets.only(left: 6),
                          tooltip:
                              identical(
                                controller.previewedAlternative,
                                alternatives[i],
                              )
                              ? 'Tutup pratinjau peta'
                              : 'Lihat di peta',
                          icon: Icon(
                            identical(
                                  controller.previewedAlternative,
                                  alternatives[i],
                                )
                                ? Icons.visibility_off
                                : Icons.map_outlined,
                            color: const Color(0xFF7C3AED),
                            size: 20,
                          ),
                          onPressed: () {
                            final route = alternatives[i];
                            controller.selectAlternativeForPreview(
                              identical(controller.previewedAlternative, route)
                                  ? null
                                  : route,
                            );
                            setState(() => _selectedIndex = i);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Jarak: ${formatIndoNumber(alternatives[i].distanceKm)} km  •  '
                      'Waktu: ${formatIndoNumber(alternatives[i].timeMinutes)} menit',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tarif: ${formatIndoRupiah(controller.displayedFare(alternatives[i]))}  •  '
                      'Transfer: ${alternatives[i].transferCount} kali',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total Cost: ${_formatTotalCost(alternatives[i])}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _toggleSelected(int? activeIndex, int index) {
    setState(() {
      _selectedIndex = activeIndex == index ? null : index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        final alternatives = controller.alternatives;
        final isAnalyzing = controller.isAnalyzingAlternatives;
        final error = controller.alternativesError;
        final activeIndex =
            _selectedIndex != null && _selectedIndex! < alternatives.length
            ? _selectedIndex
            : null;

        final validCount = alternatives
            .where(controller.isAlternativeValid)
            .length;
        final violationCount = alternatives
            .where(controller.alternativeViolatesClosure)
            .length;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  "Analisis Alternatif Rute — Yen's K-Shortest Paths",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF172554),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Dijalankan terpisah dari pencarian utama UCS/Greedy. '
                  'Menampilkan hingga K lintasan sederhana terpendek '
                  'berdasarkan bobot objective aktif.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 145,
                      child: DropdownButtonFormField<int>(
                        key: const Key('yen_k_selector'),
                        initialValue: controller.maxAlternatives,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Jumlah K',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _kOptions()
                            .map(
                              (k) => DropdownMenuItem<int>(
                                value: k,
                                child: Text('$k rute'),
                              ),
                            )
                            .toList(),
                        onChanged: isAnalyzing || controller.isSearching
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() => _selectedIndex = null);
                                  controller.setMaxAlternatives(value);
                                }
                              },
                      ),
                    ),
                    FilledButton.icon(
                      key: const Key('analyze_alternatives_button'),
                      onPressed: controller.canAnalyzeAlternatives
                          ? () {
                              setState(() => _selectedIndex = null);
                              controller.analyzeAlternatives();
                            }
                          : null,
                      icon: isAnalyzing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.alt_route),
                      label: Text(
                        isAnalyzing
                            ? 'Menganalisis alternatif...'
                            : 'Analisis alternatif',
                      ),
                    ),
                  ],
                ),
                if (isAnalyzing)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: LinearProgressIndicator(),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                if (!controller.hasAlternativesAnalysis &&
                    !isAnalyzing &&
                    error == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Tekan "Analisis alternatif" untuk menghitung '
                      'alternatif rute dengan algoritma Yen.',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
                if (controller.hasAlternativesAnalysis && !isAnalyzing) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Ditemukan ${alternatives.length} alternatif '
                    '(K=${controller.maxAlternatives}) | '
                    'Valid: $validCount/${alternatives.length} | '
                    'Pelanggaran penutupan: $violationCount',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (controller.paretoResult != null &&
                      alternatives.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Pareto (dari kandidat Yen): '
                        '${controller.recommendedRoutes.length} utama, '
                        '${controller.backupRoutes.length} cadangan.',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (alternatives.isEmpty)
                    const Text(
                      'Tidak ada alternatif rute valid yang ditemukan '
                      'untuk kondisi saat ini.',
                    )
                  else ...[
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 680) {
                          return _buildWideAlternativesTable(
                            alternatives,
                            activeIndex,
                          );
                        }
                        return _buildVerticalAlternativesCards(
                          alternatives,
                          activeIndex,
                        );
                      },
                    ),
                    if (activeIndex != null)
                      _detailCard(alternatives[activeIndex], activeIndex + 1),
                    const SizedBox(height: 8),
                    const Text(
                      'Catatan: Yen menghasilkan hingga K jalur terpendek '
                      'berbeda berdasarkan bobot yang diberikan, bukan '
                      'jaminan seluruh jalur optimal global bila K terbatas. '
                      'Pratinjau peta tidak mengganti hasil UCS/Greedy.',
                      style: TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
