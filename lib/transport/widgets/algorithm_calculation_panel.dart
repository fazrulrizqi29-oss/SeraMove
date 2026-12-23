import 'package:flutter/material.dart';

import '../models/algorithm_calculation_trace.dart';
import '../models/graph_edge.dart';
import '../services/osrm_routing_service.dart';

class AlgorithmCalculationPanel extends StatefulWidget {
  final AlgorithmCalculationTrace trace;

  const AlgorithmCalculationPanel({super.key, required this.trace});

  @override
  State<AlgorithmCalculationPanel> createState() =>
      _AlgorithmCalculationPanelState();
}

class _AlgorithmCalculationPanelState extends State<AlgorithmCalculationPanel> {
  int? _expandedStepNumber;

  AlgorithmCalculationTrace get trace => widget.trace;

  Color get _accentColor =>
      trace.isGreedy ? const Color(0xFFEA580C) : const Color(0xFF2563EB);

  String _formatFValue(CalculationStep step) {
    if (trace.objective == OptimizationObjective.fare) {
      return formatIndoRupiah(step.fValue);
    }
    return formatIndoNumber(step.fValue);
  }

  String _formatHValue(CalculationStep step) {
    final h = step.hValue ?? 0;
    if (trace.objective == OptimizationObjective.fare) {
      return formatIndoRupiah(h);
    }
    return formatIndoNumber(h);
  }

  Widget _badge(String text, {Color? bg, Color? fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg ?? _accentColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: fg ?? _accentColor,
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Colors.black87),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepDetailCard(CalculationStep step) {
    final hDetail = step.heuristicDetail;

    return Container(
      key: Key('calc_detail_${trace.algorithm.toLowerCase()}_${step.number}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _accentColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Detail Simpul #${step.number}: ${step.nodeName}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _accentColor,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _expandedStepNumber = null),
                child: const Text('Tutup'),
              ),
            ],
          ),
          Text(
            'Aktivitas: ${step.activityLabel}'
            '${step.secondaryActivityLabel != null ? ' (${step.secondaryActivityLabel})' : ''}',
            style: const TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Text(
            'Substitusi g(n): ${step.gFormulaText}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          if (!step.isStart) ...[
            const SizedBox(height: 4),
            if (step.isBoardingOrAlighting && step.distanceKm == 0)
              const Text(
                'Dampak jarak: Tidak menambah jarak',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              )
            else if (step.distanceKm > 0)
              Text(
                'Jarak segmen perjalanan: ${formatIndoNumber(step.distanceKm)} km',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            Text(
              'Waktu segmen perjalanan: ${formatIndoNumber(step.timeMinutes)} menit'
              '${step.congestionFactor > 1.0 ? ' (faktor kemacetan ${formatIndoNumber(step.congestionFactor, decimals: 2)}×)' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (step.fareGeneralIdr > 0 || step.fareStudentIdr > 0)
              Text(
                'Tarif segmen perjalanan — Umum: ${formatIndoRupiah(step.fareGeneralIdr)} | Pelajar: ${formatIndoRupiah(step.fareStudentIdr)}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
          ],
          if (trace.isGreedy && hDetail != null) ...[
            const Divider(height: 18),
            Text(
              'Detail Perhitungan Estimasi h(n) — '
              '${trace.objective == OptimizationObjective.fare ? 'Heuristic Tarif' : 'Rumus Haversine'}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            for (final line in hDetail.formulaLines())
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  line,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            const SizedBox(height: 4),
            const Text(
              'Catatan: F(n) = h(n) digunakan sebagai prioritas Greedy (bukan g(n) + h(n)).',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ] else ...[
            const Divider(height: 18),
            const Text(
              'Prioritas UCS: F(n) = g(n). Algoritma UCS tidak menggunakan heuristic h(n).',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
          if (step.segmentLabel != null && step.segmentLabel!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Segmen perjalanan: ${step.segmentLabel}'
              '${step.routeId != null && step.routeId!.isNotEmpty ? ' | Trayek ${step.routeId}' : ''}',
              style: const TextStyle(fontSize: 11.5, color: Colors.black54),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tableHeaderCell(String text) {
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

  Widget _tableBodyCell(
    String text, {
    bool bold = false,
    TextAlign align = TextAlign.left,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Text(
        text,
        textAlign: align,
        softWrap: true,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
          color: Colors.black87,
        ),
      ),
    );
  }

  Widget _buildWideTable(CalculationStep? activeStep) {
    final columnWidths = trace.isGreedy
        ? const <int, TableColumnWidth>{
            0: FixedColumnWidth(34),
            1: FlexColumnWidth(1.4),
            2: FlexColumnWidth(1.4),
            3: FlexColumnWidth(1.8),
            4: FlexColumnWidth(0.9),
            5: FlexColumnWidth(0.95),
          }
        : const <int, TableColumnWidth>{
            0: FixedColumnWidth(34),
            1: FlexColumnWidth(1.5),
            2: FlexColumnWidth(1.5),
            3: FlexColumnWidth(2.0),
            4: FlexColumnWidth(1.0),
          };

    return Table(
      key: Key('calc_table_${trace.algorithm.toLowerCase()}'),
      columnWidths: columnWidths,
      border: TableBorder.all(color: const Color(0xFFE2E8F0)),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
          children: [
            _tableHeaderCell('No.'),
            _tableHeaderCell('Nama simpul'),
            _tableHeaderCell('Aktivitas'),
            _tableHeaderCell('Perhitungan g(n)'),
            if (trace.isGreedy) _tableHeaderCell('h(n)'),
            _tableHeaderCell(trace.isGreedy ? 'F(n) = h(n)' : 'F(n) = g(n)'),
          ],
        ),
        for (final step in trace.steps)
          TableRow(
            decoration: BoxDecoration(
              color: activeStep?.number == step.number
                  ? _accentColor.withValues(alpha: 0.08)
                  : Colors.white,
            ),
            children: [
              InkWell(
                onTap: () => _toggleStep(step.number),
                child: _tableBodyCell('${step.number}'),
              ),
              InkWell(
                onTap: () => _toggleStep(step.number),
                child: _tableBodyCell(step.nodeName, bold: true),
              ),
              InkWell(
                onTap: () => _toggleStep(step.number),
                child: _tableBodyCell(step.activityLabel),
              ),
              InkWell(
                onTap: () => _toggleStep(step.number),
                child: _tableBodyCell(step.gFormulaText),
              ),
              if (trace.isGreedy)
                InkWell(
                  onTap: () => _toggleStep(step.number),
                  child: _tableBodyCell(_formatHValue(step)),
                ),
              InkWell(
                onTap: () => _toggleStep(step.number),
                child: _tableBodyCell(_formatFValue(step), bold: true),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildVerticalCards(CalculationStep? activeStep) {
    return Column(
      key: Key('calc_table_${trace.algorithm.toLowerCase()}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final step in trace.steps)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _toggleStep(step.number),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: activeStep?.number == step.number
                      ? _accentColor.withValues(alpha: 0.08)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: activeStep?.number == step.number
                        ? _accentColor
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
                            '${step.number}. ${step.nodeName}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF172554),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _accentColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'F(n): ${_formatFValue(step)}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _accentColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aktivitas: ${step.activityLabel}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'g(n): ${step.gFormulaText}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black87,
                      ),
                    ),
                    if (trace.isGreedy) ...[
                      const SizedBox(height: 2),
                      Text(
                        'h(n): ${_formatHValue(step)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black87,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _toggleStep(int number) {
    setState(() {
      _expandedStepNumber = _expandedStepNumber == number ? null : number;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeStep = _expandedStepNumber == null
        ? null
        : trace.steps.cast<CalculationStep?>().firstWhere(
            (s) => s?.number == _expandedStepNumber,
            orElse: () => null,
          );

    return Card(
      key: Key('calculation_panel_${trace.algorithm.toLowerCase()}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Tabel Perhitungan ${trace.algorithmFullName} (${trace.algorithm})',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF172554),
                  ),
                ),
                _badge(
                  'Kriteria: ${trace.objectiveLabel} (${trace.unitLabel})',
                ),
                _badge(
                  trace.priorityFormulaLabel,
                  bg: const Color(0xFFEEF2FF),
                  fg: const Color(0xFF172554),
                ),
                if (trace.scenarioName != null &&
                    trace.scenarioName!.isNotEmpty)
                  _badge(
                    'Lalu lintas: ${trace.scenarioName}',
                    bg: const Color(0xFFF1F5F9),
                    fg: const Color(0xFF334155),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Perhitungan pada lintasan akhir terpilih, bukan seluruh riwayat eksplorasi simpul algoritma. '
              'Ketuk simpul untuk membuka detail rumus dan rincian segmen perjalanan.',
              style: TextStyle(fontSize: 11.5, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            Text(
              trace.ruleSummary,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: _accentColor,
              ),
            ),
            if (trace.objective == OptimizationObjective.fare)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Catatan tarif: objective algoritma menggunakan bobot tarif umum per naik kendaraan; '
                  'tarif pelajar ditampilkan sebagai informasi penumpang.',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 560) {
                  return _buildWideTable(activeStep);
                }
                return _buildVerticalCards(activeStep);
              },
            ),
            if (activeStep != null) _stepDetailCard(activeStep),
            const Divider(height: 22),
            const Text(
              'Ringkasan Hasil Perhitungan',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF172554),
              ),
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final items = [
                  _summaryRow(
                    'Total jarak',
                    '${formatIndoNumber(trace.totalDistanceKm)} km',
                  ),
                  _summaryRow(
                    'Total waktu tempuh',
                    '${formatIndoNumber(trace.totalTimeMinutes)} menit',
                  ),
                  _summaryRow(
                    'Tarif umum',
                    formatIndoRupiah(trace.totalFareGeneralIdr),
                  ),
                  _summaryRow(
                    'Tarif pelajar',
                    formatIndoRupiah(trace.totalFareStudentIdr),
                  ),
                  _summaryRow(
                    'Jumlah perpindahan kendaraan',
                    '${trace.transferCount} kali',
                  ),
                  _summaryRow(
                    'Jumlah simpul pada lintasan akhir',
                    '${trace.finalPathNodeCount} simpul',
                  ),
                  _summaryRow(
                    'Jumlah simpul yang diekspansi',
                    '${trace.expandedNodes} simpul',
                  ),
                  _summaryRow(
                    'Waktu eksekusi algoritma',
                    '${formatIndoNumber(trace.executionTimeMs)} ms',
                  ),
                ];

                if (constraints.maxWidth >= 680) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(children: items.sublist(0, 4))),
                      const SizedBox(width: 24),
                      Expanded(child: Column(children: items.sublist(4))),
                    ],
                  );
                }

                return Column(children: items);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class AlgorithmComparisonSummaryCard extends StatelessWidget {
  final AlgorithmCalculationTrace ucsTrace;
  final AlgorithmCalculationTrace greedyTrace;
  final OsrmRouteEstimate? ucsOsrmEstimate;
  final OsrmRouteEstimate? greedyOsrmEstimate;

  const AlgorithmComparisonSummaryCard({
    super.key,
    required this.ucsTrace,
    required this.greedyTrace,
    this.ucsOsrmEstimate,
    this.greedyOsrmEstimate,
  });

  Widget _cell(String text, {bool header = false, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      child: Text(
        text,
        softWrap: true,
        style: TextStyle(
          fontSize: header ? 11.5 : 11.5,
          fontWeight: header
              ? FontWeight.bold
              : (bold ? FontWeight.w600 : FontWeight.normal),
          color: header ? const Color(0xFF172554) : Colors.black87,
        ),
      ),
    );
  }

  Widget _verticalRow(String metric, String ucsVal, String greedyVal) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            metric,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF172554),
            ),
          ),
          const SizedBox(height: 3),
          Text('UCS (F = g): $ucsVal', style: const TextStyle(fontSize: 12)),
          Text(
            'Greedy (F = h): $greedyVal',
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final objective = ucsTrace.objective;
    final diff = greedyTrace.totalCost - ucsTrace.totalCost;
    final equal = diff.abs() < 1e-6;
    final gapPercent = ucsTrace.totalCost > 0
        ? (diff / ucsTrace.totalCost) * 100
        : null;

    final diffText = objective == OptimizationObjective.fare
        ? formatIndoRupiah(diff)
        : '${diff >= 0 ? '+' : ''}${formatIndoNumber(diff)} ${objectiveUnitLabel(objective)}';

    final ucsDist = ucsOsrmEstimate?.distanceKm ?? ucsTrace.totalDistanceKm;
    final greedyDist =
        greedyOsrmEstimate?.distanceKm ?? greedyTrace.totalDistanceKm;
    final ucsTime = ucsOsrmEstimate?.timeMinutes ?? ucsTrace.totalTimeMinutes;
    final greedyTime =
        greedyOsrmEstimate?.timeMinutes ?? greedyTrace.totalTimeMinutes;

    final osrmSourceNote =
        (ucsOsrmEstimate != null || greedyOsrmEstimate != null)
        ? (ucsOsrmEstimate?.isLive == true &&
                  greedyOsrmEstimate?.isLive == true)
              ? 'Jarak & waktu berasal dari OSRM (Open Source Routing Machine).'
              : 'OSRM tidak dapat diakses; jarak & waktu menggunakan estimasi lokal (fallback jaringan dataset).'
        : null;

    final explanation = equal
        ? 'Pada pencarian ini, kedua algoritma menghasilkan total biaya ${objectiveIndonesianLabel(objective).toLowerCase()} yang sama. '
              'UCS selalu menjamin biaya minimum karena memilih g(n) terkecil, sedangkan Greedy memilih h(n) terkecil sehingga tidak selalu optimal pada seluruh kondisi graf.'
        : diff > 0
        ? 'UCS menghasilkan biaya ${objectiveIndonesianLabel(objective).toLowerCase()} lebih rendah sebesar $diffText dibanding Greedy '
              '${gapPercent != null ? '(${formatIndoNumber(gapPercent, decimals: 2)}%)' : ''}. '
              'Hal ini sesuai karakteristik Greedy yang hanya mempertimbangkan estimasi h(n) tanpa akumulasi biaya g(n).'
        : 'Selisih biaya (Greedy − UCS) adalah $diffText. Nilai ini perlu diperiksa karena UCS secara teoritis mencari biaya g(n) minimum.';

    final rows = <(String, String, String)>[
      (
        'Total jarak',
        '${formatIndoNumber(ucsDist)} km',
        '${formatIndoNumber(greedyDist)} km',
      ),
      (
        'Total waktu',
        '${formatIndoNumber(ucsTime)} menit',
        '${formatIndoNumber(greedyTime)} menit',
      ),
      (
        'Tarif umum',
        formatIndoRupiah(ucsTrace.totalFareGeneralIdr),
        formatIndoRupiah(greedyTrace.totalFareGeneralIdr),
      ),
      (
        'Tarif pelajar',
        formatIndoRupiah(ucsTrace.totalFareStudentIdr),
        formatIndoRupiah(greedyTrace.totalFareStudentIdr),
      ),
      (
        'Total biaya (${ucsTrace.objectiveLabel})',
        formatObjectiveValue(ucsTrace.totalCost, objective),
        formatObjectiveValue(greedyTrace.totalCost, objective),
      ),
      (
        'Simpul lintasan akhir',
        '${ucsTrace.finalPathNodeCount} simpul',
        '${greedyTrace.finalPathNodeCount} simpul',
      ),
      (
        'Simpul diekspansi',
        '${ucsTrace.expandedNodes} simpul',
        '${greedyTrace.expandedNodes} simpul',
      ),
      (
        'Waktu eksekusi',
        '${formatIndoNumber(ucsTrace.executionTimeMs)} ms',
        '${formatIndoNumber(greedyTrace.executionTimeMs)} ms',
      ),
    ];

    return Card(
      key: const Key('algorithm_comparison_summary'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Ringkasan Perbandingan UCS dan Greedy',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFF172554),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kriteria optimasi: ${ucsTrace.objectiveLabel} (${ucsTrace.unitLabel})',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (osrmSourceNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  osrmSourceNote,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color:
                        (ucsOsrmEstimate?.isLive == true &&
                            greedyOsrmEstimate?.isLive == true)
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB45309),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 290) {
                  return Table(
                    columnWidths: const {
                      0: FlexColumnWidth(1.25),
                      1: FlexColumnWidth(1.0),
                      2: FlexColumnWidth(1.0),
                    },
                    border: TableBorder.all(color: const Color(0xFFE2E8F0)),
                    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(
                          color: Color(0xFFF1F5F9),
                        ),
                        children: [
                          _cell('Metrik', header: true),
                          _cell('UCS\n(F = g)', header: true),
                          _cell('Greedy\n(F = h)', header: true),
                        ],
                      ),
                      for (final row in rows)
                        TableRow(
                          children: [
                            _cell(row.$1, bold: true),
                            _cell(row.$2),
                            _cell(row.$3),
                          ],
                        ),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final row in rows)
                      _verticalRow(row.$1, row.$2, row.$3),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Selisih biaya (Greedy − UCS): $diffText'
              '${gapPercent != null && !equal ? ' (${formatIndoNumber(gapPercent, decimals: 2)}%)' : ''}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              explanation,
              style: const TextStyle(fontSize: 12, color: Colors.black87),
            ),
          ],
        ),
      ),
    );
  }
}
