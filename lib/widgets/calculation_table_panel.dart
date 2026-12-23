import 'package:flutter/material.dart';

import '../algorithms/route_engine.dart';
import '../app.dart';
import 'transit_map_view.dart';

String _formatCost(double value) {
  return value.toStringAsFixed(2);
}

/// Right-sidebar panel displaying real-time algorithm calculation tables
/// for UCS, Greedy, or both in Compare mode.
class CalculationTablePanel extends StatelessWidget {
  final String mode; // 'UCS', 'Greedy', or 'Compare'
  final bool hasStarted;
  final RouteResult ucsRoute;
  final SearchStep? ucsStep;
  final bool ucsDone;
  final RouteResult greedyRoute;
  final SearchStep? greedyStep;
  final bool greedyDone;
  final Widget? comparisonSummary;

  const CalculationTablePanel({
    super.key,
    required this.mode,
    required this.hasStarted,
    required this.ucsRoute,
    required this.ucsStep,
    required this.ucsDone,
    required this.greedyRoute,
    required this.greedyStep,
    required this.greedyDone,
    this.comparisonSummary,
  });

  @override
  Widget build(BuildContext context) {
    final isCompare = mode == 'Compare';

    return Container(
      color: Colors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: primaryBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Icon(
                    Icons.table_chart_outlined,
                    size: 16,
                    color: primaryBlue,
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Tabel Perhitungan Algoritma',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Nilai evaluasi node diperbarui secara langsung di setiap langkah.',
              style: TextStyle(fontSize: 11.5, color: Colors.blueGrey),
            ),
            const SizedBox(height: 3),
            const Text(
              RouteEngine.weightDisclaimer,
              style: TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: Colors.blueGrey,
              ),
            ),
            const SizedBox(height: 14),
            if (isCompare) ...[
              _AlgorithmTableCard(
                title: 'Tabel Perhitungan UCS',
                thirdColumnLabel: 'f(n)',
                isUcs: true,
                accentColor: ucsRouteGreen,
                hasStarted: hasStarted,
                route: ucsRoute,
                step: ucsStep,
                isDone: ucsDone,
              ),
              const SizedBox(height: 14),
              _AlgorithmTableCard(
                title: 'Tabel Perhitungan Greedy',
                thirdColumnLabel: 'h(n)',
                isUcs: false,
                accentColor: greedyRoutePurple,
                hasStarted: hasStarted,
                route: greedyRoute,
                step: greedyStep,
                isDone: greedyDone,
              ),
            ] else if (mode == 'Greedy')
              _AlgorithmTableCard(
                title: 'Tabel Perhitungan Greedy',
                thirdColumnLabel: 'h(n)',
                isUcs: false,
                accentColor: greedyRoutePurple,
                hasStarted: hasStarted,
                route: greedyRoute,
                step: greedyStep,
                isDone: greedyDone,
              )
            else
              _AlgorithmTableCard(
                title: 'Tabel Perhitungan UCS',
                thirdColumnLabel: 'f(n)',
                isUcs: true,
                accentColor: ucsRouteGreen,
                hasStarted: hasStarted,
                route: ucsRoute,
                step: ucsStep,
                isDone: ucsDone,
              ),
            if (comparisonSummary != null) ...[
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),
              comparisonSummary!,
            ],
          ],
        ),
      ),
    );
  }
}

class _AlgorithmTableCard extends StatelessWidget {
  final String title;
  final String thirdColumnLabel;
  final bool isUcs;
  final Color accentColor;
  final bool hasStarted;
  final RouteResult route;
  final SearchStep? step;
  final bool isDone;

  const _AlgorithmTableCard({
    required this.title,
    required this.thirdColumnLabel,
    required this.isUcs,
    required this.accentColor,
    required this.hasStarted,
    required this.route,
    required this.step,
    required this.isDone,
  });

  Widget _statusChip(NodeStepStatus effectiveStatus) {
    final Color bg;
    final Color fg;
    final String text;

    switch (effectiveStatus) {
      case NodeStepStatus.processing:
        bg = Colors.orange.shade100;
        fg = Colors.orange.shade900;
        text = 'Sedang Diproses';
      case NodeStepStatus.frontier:
        bg = greedyRoutePurple.withValues(alpha: 0.14);
        fg = greedyRoutePurple;
        text = 'Frontier';
      case NodeStepStatus.visited:
        bg = Colors.lightBlue.shade50;
        fg = graphNormalBlue;
        text = 'Visited';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = hasStarted && step != null
        ? step!.tableRows
        : const <NodeCalculationRow>[];

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: pageBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
                if (hasStarted && isDone && route.found)
                  Text(
                    'Total: ${formatDistanceKm(route.totalDistance)}\nWaktu: ${route.travelTimeLabel}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
              ],
            ),
          ),
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Colors.grey.shade200),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 24,
                  child: Text(
                    'No',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 4,
                  child: Text(
                    'Node',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'g(n)',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    thirdColumnLabel,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  flex: 4,
                  child: Text(
                    'Status',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: darkNavy,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!hasStarted || rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Belum ada data perhitungan. Tekan Mulai Pencarian atau Langkah Berikutnya.',
                style: TextStyle(fontSize: 11.5, color: Colors.blueGrey),
              ),
            )
          else
            // Table rows
            ...rows.asMap().entries.map((entry) {
              final index = entry.key;
              final row = entry.value;
              final effectiveStatus =
                  (isDone && row.status == NodeStepStatus.processing)
                      ? NodeStepStatus.visited
                      : row.status;
              final isProcessing =
                  effectiveStatus == NodeStepStatus.processing;
              final thirdVal = isUcs
                  ? _formatCost(row.fCost)
                  : row.hCost.toStringAsFixed(2);

              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: isProcessing
                      ? Colors.orange.shade50
                      : (index.isEven
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.65)),
                  border: Border(
                    bottom: BorderSide(color: Colors.grey.shade200),
                    left: isProcessing
                        ? BorderSide(color: Colors.orange.shade600, width: 3)
                        : BorderSide.none,
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isProcessing
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: darkNavy,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Text(
                        row.nodeName,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isProcessing
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: isProcessing
                              ? Colors.orange.shade900
                              : darkNavy,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        _formatCost(row.gCost),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          color: darkNavy,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        thirdVal,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: darkNavy,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: _statusChip(effectiveStatus),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
