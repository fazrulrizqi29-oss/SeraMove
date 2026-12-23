import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';

import '../algorithms/history_store.dart';
import '../algorithms/route_engine.dart';
import '../app.dart';
import '../widgets/calculation_table_panel.dart';
import '../widgets/transit_map_view.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final MapController mapController = MapController();

  late final AnimationController _ucsBusController;
  late final AnimationController _greedyBusController;
  late final AnimationController _pulseController;
  Timer? _ucsTimer;
  Timer? _greedyTimer;

  String selectedMode = 'UCS'; // 'UCS', 'Greedy', or 'Compare'
  String selectedOrigin = RouteEngine.nodes.first.name; // Serang
  String selectedDestination = RouteEngine.nodes.last.name; // Banjarsari

  late RouteResult ucsCompareRoute;
  late RouteResult greedyCompareRoute;

  int _ucsStepIndex = 0;
  int _greedyStepIndex = 0;
  bool _ucsDone = false;
  bool _greedyDone = false;

  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.5, 2.0];
  static const List<int> _stepDelaysMs = [2000, 1500, 1000, 700, 500];
  static const List<String> _speedLabels = ['0.5x', '0.75x', '1.0x', '1.5x', '2.0x'];

  bool _hasStarted = false;
  bool _isPaused = false;
  bool _pendingSaveHistory = false;
  int _speedIndex = 0; // Default 0.5x (2 detik per langkah)

  double get _animationSpeed => _speedOptions[_speedIndex];

  List<Map<String, dynamic>> _historyItems = [];
  bool _loadingHistory = true;

  bool get _isCompareMode => selectedMode == 'Compare';

  bool get _isUcsEnabled => selectedMode == 'UCS' || _isCompareMode;
  bool get _isGreedyEnabled => selectedMode == 'Greedy' || _isCompareMode;

  bool get _isSearching {
    if (!_hasStarted) return false;
    final ucsActive = _isUcsEnabled && !_ucsDone;
    final greedyActive = _isGreedyEnabled && !_greedyDone;
    return ucsActive || greedyActive;
  }

  @override
  void initState() {
    super.initState();

    ucsCompareRoute = RouteEngine.runUcs(selectedOrigin, selectedDestination);
    greedyCompareRoute =
        RouteEngine.runGreedy(selectedOrigin, selectedDestination);

    _ucsBusController = AnimationController(
      vsync: this,
      duration: _busDuration(),
    );
    _greedyBusController = AnimationController(
      vsync: this,
      duration: _busDuration(),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _loadHistory();
    HistoryStore.version.addListener(_loadHistory);
  }

  @override
  void dispose() {
    HistoryStore.version.removeListener(_loadHistory);
    _ucsTimer?.cancel();
    _greedyTimer?.cancel();
    _ucsBusController.dispose();
    _greedyBusController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Duration _stepInterval() {
    return Duration(milliseconds: _stepDelaysMs[_speedIndex]);
  }

  Duration _busDuration() {
    return Duration(milliseconds: (12000 / _animationSpeed).round());
  }

  Future<void> _loadHistory() async {
    final data = await HistoryStore.getAll();
    if (!mounted) return;
    setState(() {
      _historyItems = data;
      _loadingHistory = false;
    });
  }

  void _cancelTimers() {
    _ucsTimer?.cancel();
    _ucsTimer = null;
    _greedyTimer?.cancel();
    _greedyTimer = null;
  }

  void startSearchVisualization({bool saveHistory = true}) {
    if (selectedOrigin == selectedDestination) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lokasi awal dan tujuan tidak boleh sama.'),
        ),
      );
      return;
    }

    _cancelTimers();
    _ucsBusController.stop();
    _ucsBusController.reset();
    _greedyBusController.stop();
    _greedyBusController.reset();

    final ucs = RouteEngine.runUcs(selectedOrigin, selectedDestination);
    final greedy = RouteEngine.runGreedy(selectedOrigin, selectedDestination);

    setState(() {
      ucsCompareRoute = ucs;
      greedyCompareRoute = greedy;

      _hasStarted = true;
      _isPaused = false;
      _pendingSaveHistory = saveHistory;
      _ucsStepIndex = 0;
      _greedyStepIndex = 0;
      _ucsDone = !_isUcsEnabled || ucs.steps.isEmpty;
      _greedyDone = !_isGreedyEnabled || greedy.steps.isEmpty;
    });

    if (_isSearching) {
      _pulseController.repeat();
    }

    TransitMapView.focusCameraOnGraph(mapController);

    if (_isUcsEnabled) {
      if (_ucsDone) {
        _onUcsFinished();
      } else {
        _startUcsTimer();
      }
    }

    if (_isGreedyEnabled) {
      if (_greedyDone) {
        _onGreedyFinished();
      } else {
        _startGreedyTimer();
      }
    }

    _checkAllSearchesCompleted();
  }

  void _startUcsTimer() {
    _ucsTimer?.cancel();
    if (_ucsDone) return;

    _ucsTimer = Timer.periodic(_stepInterval(), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_ucsStepIndex + 1 < ucsCompareRoute.steps.length) {
        setState(() {
          _ucsStepIndex++;
        });
      } else {
        timer.cancel();
        _ucsTimer = null;
        _onUcsFinished();
        _checkAllSearchesCompleted();
      }
    });
  }

  void _startGreedyTimer() {
    _greedyTimer?.cancel();
    if (_greedyDone) return;

    _greedyTimer = Timer.periodic(_stepInterval(), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_greedyStepIndex + 1 < greedyCompareRoute.steps.length) {
        setState(() {
          _greedyStepIndex++;
        });
      } else {
        timer.cancel();
        _greedyTimer = null;
        _onGreedyFinished();
        _checkAllSearchesCompleted();
      }
    });
  }

  void _onUcsFinished() {
    setState(() {
      _ucsDone = true;
      if (ucsCompareRoute.steps.isNotEmpty) {
        _ucsStepIndex = ucsCompareRoute.steps.length - 1;
      }
    });

    if (ucsCompareRoute.found && !_ucsBusController.isAnimating) {
      _ucsBusController.duration = _busDuration();
      _ucsBusController
        ..reset()
        ..repeat();
    }
  }

  void _onGreedyFinished() {
    setState(() {
      _greedyDone = true;
      if (greedyCompareRoute.steps.isNotEmpty) {
        _greedyStepIndex = greedyCompareRoute.steps.length - 1;
      }
    });

    if (greedyCompareRoute.found && !_greedyBusController.isAnimating) {
      _greedyBusController.duration = _busDuration();
      _greedyBusController
        ..reset()
        ..repeat();
    }
  }

  void _checkAllSearchesCompleted() {
    final ucsComplete = !_isUcsEnabled || _ucsDone;
    final greedyComplete = !_isGreedyEnabled || _greedyDone;
    if (!ucsComplete || !greedyComplete) return;

    _pulseController.stop();
    _pulseController.reset();

    final shouldSave = _pendingSaveHistory;
    setState(() {
      _isPaused = false;
      _pendingSaveHistory = false;
    });

    if (!shouldSave) return;

    if (_isCompareMode) {
      HistoryStore.saveIfEnabled(
        origin: selectedOrigin,
        destination: selectedDestination,
        algorithm: 'Compare',
        distance: ucsCompareRoute.totalDistance,
        metadata: {
          'mode': 'Compare',
          'ucsDistance': ucsCompareRoute.totalDistance,
          'greedyDistance': greedyCompareRoute.totalDistance,
          'ucsVisited': ucsCompareRoute.visitedCount,
          'greedyVisited': greedyCompareRoute.visitedCount,
          'ucsMicros': ucsCompareRoute.executionTimeMicros,
          'greedyMicros': greedyCompareRoute.executionTimeMicros,
          'ucsOrder': ucsCompareRoute.searchOrder
              .map((id) => RouteEngine.findNodeById(id).name)
              .toList(),
          'greedyOrder': greedyCompareRoute.searchOrder
              .map((id) => RouteEngine.findNodeById(id).name)
              .toList(),
          'ucsPath': ucsCompareRoute.path.map((n) => n.name).toList(),
          'greedyPath': greedyCompareRoute.path.map((n) => n.name).toList(),
        },
      );
    } else {
      final activeRoute =
          selectedMode == 'Greedy' ? greedyCompareRoute : ucsCompareRoute;
      HistoryStore.saveIfEnabled(
        origin: selectedOrigin,
        destination: selectedDestination,
        algorithm: selectedMode,
        distance: activeRoute.totalDistance,
        metadata: {
          'mode': selectedMode,
          'visitedCount': activeRoute.visitedCount,
          'executionMicros': activeRoute.executionTimeMicros,
          'searchOrder': activeRoute.searchOrder
              .map((id) => RouteEngine.findNodeById(id).name)
              .toList(),
          'path': activeRoute.path.map((n) => n.name).toList(),
        },
      );
    }
  }

  void pauseVisualization() {
    if (_isPaused) return;
    final anyAnimating = _isSearching ||
        (_hasStarted &&
            (_ucsBusController.isAnimating ||
                _greedyBusController.isAnimating));
    if (!anyAnimating) return;

    _cancelTimers();
    _pulseController.stop();
    if (_ucsBusController.isAnimating) {
      _ucsBusController.stop();
    }
    if (_greedyBusController.isAnimating) {
      _greedyBusController.stop();
    }
    setState(() => _isPaused = true);
  }

  void resumeVisualization() {
    if (!_isPaused) return;
    setState(() => _isPaused = false);

    if (_isSearching) {
      _pulseController.repeat();
      if (_isUcsEnabled && !_ucsDone) {
        _startUcsTimer();
      }
      if (_isGreedyEnabled && !_greedyDone) {
        _startGreedyTimer();
      }
    }

    if (_hasStarted) {
      if (_isUcsEnabled && _ucsDone && ucsCompareRoute.found) {
        _ucsBusController.duration = _busDuration();
        _ucsBusController.repeat();
      }
      if (_isGreedyEnabled && _greedyDone && greedyCompareRoute.found) {
        _greedyBusController.duration = _busDuration();
        _greedyBusController.repeat();
      }
    }
  }

  void stepForward() {
    if (selectedOrigin == selectedDestination) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lokasi awal dan tujuan tidak boleh sama.'),
        ),
      );
      return;
    }

    _cancelTimers();
    _pulseController.stop();

    if (!_hasStarted) {
      _ucsBusController.stop();
      _ucsBusController.reset();
      _greedyBusController.stop();
      _greedyBusController.reset();

      final ucs = RouteEngine.runUcs(selectedOrigin, selectedDestination);
      final greedy = RouteEngine.runGreedy(selectedOrigin, selectedDestination);

      setState(() {
        ucsCompareRoute = ucs;
        greedyCompareRoute = greedy;
        _hasStarted = true;
        _isPaused = true;
        _pendingSaveHistory = true;
        _ucsStepIndex = 0;
        _greedyStepIndex = 0;
        _ucsDone = !_isUcsEnabled || ucs.steps.isEmpty;
        _greedyDone = !_isGreedyEnabled || greedy.steps.isEmpty;
      });

      TransitMapView.focusCameraOnGraph(mapController);

      if (_isUcsEnabled && _ucsDone) _onUcsFinished();
      if (_isGreedyEnabled && _greedyDone) _onGreedyFinished();
      _checkAllSearchesCompleted();
      return;
    }

    if (!_isSearching) return;

    setState(() => _isPaused = true);

    if (_isUcsEnabled && !_ucsDone) {
      if (_ucsStepIndex + 1 < ucsCompareRoute.steps.length) {
        setState(() {
          _ucsStepIndex++;
        });
      } else {
        _onUcsFinished();
      }
    }

    if (_isGreedyEnabled && !_greedyDone) {
      if (_greedyStepIndex + 1 < greedyCompareRoute.steps.length) {
        setState(() {
          _greedyStepIndex++;
        });
      } else {
        _onGreedyFinished();
      }
    }

    _checkAllSearchesCompleted();
  }

  void resetVisualization() {
    _cancelTimers();
    _pulseController.stop();
    _pulseController.reset();
    _ucsBusController.stop();
    _ucsBusController.reset();
    _greedyBusController.stop();
    _greedyBusController.reset();

    final ucs = RouteEngine.runUcs(selectedOrigin, selectedDestination);
    final greedy = RouteEngine.runGreedy(selectedOrigin, selectedDestination);

    setState(() {
      ucsCompareRoute = ucs;
      greedyCompareRoute = greedy;
      _hasStarted = false;
      _isPaused = false;
      _pendingSaveHistory = false;
      _ucsStepIndex = 0;
      _greedyStepIndex = 0;
      _ucsDone = false;
      _greedyDone = false;
    });
  }

  void _rescheduleBusController(
    AnimationController controller,
    bool shouldRepeat,
  ) {
    if (controller.isAnimating) {
      final currentValue = controller.value;
      controller.duration = _busDuration();
      controller.forward(from: currentValue).whenComplete(() {
        if (mounted && !_isPaused && shouldRepeat) {
          controller.repeat();
        }
      });
    } else {
      controller.duration = _busDuration();
    }
  }

  void _updateSpeedIndex(int newIndex) {
    final clamped = newIndex.clamp(0, _speedOptions.length - 1);
    setState(() {
      _speedIndex = clamped;
    });

    if (_isSearching && !_isPaused) {
      if (_isUcsEnabled && !_ucsDone) {
        _startUcsTimer();
      }
      if (_isGreedyEnabled && !_greedyDone) {
        _startGreedyTimer();
      }
    }

    _rescheduleBusController(
      _ucsBusController,
      _isUcsEnabled && _ucsDone && ucsCompareRoute.found,
    );
    _rescheduleBusController(
      _greedyBusController,
      _isGreedyEnabled && _greedyDone && greedyCompareRoute.found,
    );
  }

  SearchStep? _stepFor(RouteResult route, int index) {
    if (!_hasStarted || route.steps.isEmpty) return null;
    final clamped = index.clamp(0, route.steps.length - 1);
    return route.steps[clamped];
  }

  void _showNodeInfo(GraphNode node) {
    final connectedEdges = RouteEngine.edges.where(
      (edge) => edge.from == node.id || edge.to == node.id,
    );

    final activeStep = selectedMode == 'Greedy'
        ? _stepFor(greedyCompareRoute, _greedyStepIndex)
        : _stepFor(ucsCompareRoute, _ucsStepIndex);
    String status = 'Belum diperiksa';
    if (node.name == selectedOrigin) {
      status = 'Titik Awal';
    } else if (node.name == selectedDestination) {
      status = 'Titik Tujuan';
    } else if (activeStep != null) {
      if (_isSearching && activeStep.currentNodeId == node.id) {
        status = 'Sedang diperiksa';
      } else if (activeStep.visitedIds.contains(node.id)) {
        status = 'Sudah dikunjungi';
      } else if (activeStep.frontierIds.contains(node.id)) {
        status = 'Dalam frontier';
      }
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: primaryBlue.withValues(alpha: 0.12),
                  child: Icon(iconForNode(node.id), color: primaryBlue),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        node.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: darkNavy,
                        ),
                      ),
                      Text(
                        node.description,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.blueGrey,
                        ),
                      ),
                      Text(
                        'Status: $status',
                        style: const TextStyle(
                          fontSize: 12,
                          color: primaryBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Koordinat geografis: ${node.latitude.toStringAsFixed(6)}, '
              '${node.longitude.toStringAsFixed(6)}',
              style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            const SizedBox(height: 12),
            const Text(
              'Jalur terhubung (estimasi jarak jalan):',
              style: TextStyle(fontWeight: FontWeight.bold, color: darkNavy),
            ),
            const SizedBox(height: 6),
            ...connectedEdges.map((edge) {
              final targetId = edge.from == node.id ? edge.to : edge.from;
              final target = RouteEngine.findNodeById(targetId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${target.name} (${formatDistanceKm(edge.distance)})',
                  style: const TextStyle(fontSize: 13),
                ),
              );
            }),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  void _showHistoryDetail(
    Map<String, dynamic> item, {
    required bool closeDrawerOnReplay,
  }) {
    final origin = (item['origin'] as String?) ?? selectedOrigin;
    final destination = (item['destination'] as String?) ?? selectedDestination;
    final mode =
        (item['mode'] as String?) ?? (item['algorithm'] as String?) ?? 'UCS';
    final distance = (item['distance'] as num?)?.toDouble() ?? 0.0;
    final dateText = _formatDate(item['date'] as String?);

    final ucs = RouteEngine.runUcs(origin, destination);
    final greedy = RouteEngine.runGreedy(origin, destination);

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Detail Riwayat ($mode)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Asal: $origin'),
              const SizedBox(height: 4),
              Text('Tujuan: $destination'),
              if (dateText.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Waktu: $dateText'),
              ],
              const Divider(height: 18),
              if (mode == 'Compare') ...[
                const Text(
                  'Hasil Perbandingan:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'UCS: ${formatDistanceKm((item['ucsDistance'] as num?)?.toDouble() ?? ucs.totalDistance)} '
                  '(${item['ucsVisited'] ?? ucs.visitedCount} node, '
                  '${formatDurationMicros((item['ucsMicros'] as num?)?.toInt() ?? ucs.executionTimeMicros)})',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Greedy: ${formatDistanceKm((item['greedyDistance'] as num?)?.toDouble() ?? greedy.totalDistance)} '
                  '(${item['greedyVisited'] ?? greedy.visitedCount} node, '
                  '${formatDurationMicros((item['greedyMicros'] as num?)?.toInt() ?? greedy.executionTimeMicros)})',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  'Rute UCS: ${ucs.path.map((n) => n.name).join(' → ')}',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Rute Greedy: ${greedy.path.map((n) => n.name).join(' → ')}',
                  style: const TextStyle(fontSize: 12),
                ),
              ] else ...[
                Text('Total jarak: ${formatDistanceKm(distance)}'),
                const SizedBox(height: 6),
                const Text(
                  'Urutan pencarian:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  (mode == 'Greedy' ? greedy : ucs)
                      .searchOrder
                      .map((id) => RouteEngine.findNodeById(id).name)
                      .join(' → '),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Hasil rute:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  (mode == 'Greedy' ? greedy : ucs)
                      .path
                      .map((n) => n.name)
                      .join(' → '),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Tutup'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryBlue,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _replayHistoryRoute(
                origin,
                destination,
                mode,
                closeDrawer: closeDrawerOnReplay,
              );
            },
            icon: const Icon(Icons.play_arrow, size: 18),
            label: const Text('Tampilkan di Peta'),
          ),
        ],
      ),
    );
  }

  void _replayHistoryRoute(
    String origin,
    String destination,
    String mode, {
    required bool closeDrawer,
  }) {
    if (closeDrawer && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }

    if (RouteEngine.findNode(origin) == null ||
        RouteEngine.findNode(destination) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lokasi pada riwayat ini tidak lagi tersedia.'),
        ),
      );
      return;
    }

    setState(() {
      selectedOrigin = origin;
      selectedDestination = destination;
      selectedMode =
          mode == 'Compare' || mode == 'Greedy' ? mode : 'UCS';
    });
    startSearchVisualization(saveHistory: false);
  }

  String _formatDate(String? rawDate) {
    if (rawDate == null || rawDate.isEmpty) return '';
    final parsed = DateTime.tryParse(rawDate);
    if (parsed == null) return rawDate;
    return DateFormat('dd MMM yyyy, HH:mm').format(parsed.toLocal());
  }

  Widget _sectionHeader(String letter, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primaryBlue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              letter,
              style: const TextStyle(
                color: primaryBlue,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: darkNavy,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationDropdown({
    required String label,
    required String value,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: darkNavy,
          ),
        ),
        const SizedBox(height: 5),
        DropdownButtonFormField<String>(
          key: ValueKey('map-$label-$value'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            filled: true,
            fillColor: pageBackground,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
          ),
          items: RouteEngine.nodes.map((node) {
            return DropdownMenuItem<String>(
              value: node.name,
              child: Row(
                children: [
                  Icon(iconForNode(node.id), size: 16, color: primaryBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      node.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _algorithmStepBlock({
    required String label,
    required Color color,
    required RouteResult route,
    required SearchStep? step,
    required int stepIndex,
    required bool isDone,
  }) {
    final totalSteps = route.steps.length;
    final stepNumber =
        _hasStarted && totalSteps > 0 ? (stepIndex + 1).clamp(1, totalSteps) : 0;
    final currentNodeName = step == null
        ? '-'
        : RouteEngine.findNodeById(step.currentNodeId).name;
    final visitedNames = step == null || step.visitedIds.isEmpty
        ? '-'
        : step.visitedIds
            .map((id) => RouteEngine.findNodeById(id).name)
            .join(' → ');
    final frontierNames = step == null || step.frontierIds.isEmpty
        ? '-'
        : step.frontierIds
            .map((id) => RouteEngine.findNodeById(id).name)
            .join(', ');
    final finalPathNames = isDone && route.found
        ? route.path.map((n) => n.name).join(' → ')
        : '-';

    final stepStatusText = !_hasStarted
        ? 'Belum dimulai'
        : isDone
            ? 'Selesai ($totalSteps langkah)'
            : '${_isPaused ? 'Dijeda • ' : ''}Langkah $stepNumber / $totalSteps';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pageBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  stepStatusText,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: darkNavy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Sedang diperiksa: $currentNodeName',
            style: const TextStyle(fontSize: 11.5, color: darkNavy),
          ),
          const SizedBox(height: 3),
          Text(
            'Jarak sementara: ${step != null ? formatDistanceKm(step.currentCost) : '-'}'
            '${route.algorithm == 'Greedy' && step != null ? ' • h=${step.heuristicValue.toStringAsFixed(2)}' : ''}',
            style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey),
          ),
          const SizedBox(height: 3),
          Text(
            'Frontier: $frontierNames',
            style: const TextStyle(fontSize: 11, color: greedyRoutePurple),
          ),
          const SizedBox(height: 3),
          Text(
            'Dikunjungi (${step?.visitedIds.length ?? 0}): $visitedNames',
            style: const TextStyle(fontSize: 11, color: Colors.blueGrey),
          ),
          if (isDone && route.found) ...[
            const SizedBox(height: 4),
            Text(
              'Rute akhir (${formatDistanceKm(route.totalDistance)}): $finalPathNames',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProcessSection() {
    final ucsStep = _stepFor(ucsCompareRoute, _ucsStepIndex);
    final greedyStep = _stepFor(greedyCompareRoute, _greedyStepIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('C', 'Proses Algoritma'),
        if (_isCompareMode) ...[
          _algorithmStepBlock(
            label: 'UCS',
            color: ucsRouteGreen,
            route: ucsCompareRoute,
            step: ucsStep,
            stepIndex: _ucsStepIndex,
            isDone: _ucsDone,
          ),
          const SizedBox(height: 8),
          _algorithmStepBlock(
            label: 'Greedy',
            color: greedyRoutePurple,
            route: greedyCompareRoute,
            step: greedyStep,
            stepIndex: _greedyStepIndex,
            isDone: _greedyDone,
          ),
        ] else if (selectedMode == 'Greedy')
          _algorithmStepBlock(
            label: 'Greedy',
            color: greedyRoutePurple,
            route: greedyCompareRoute,
            step: greedyStep,
            stepIndex: _greedyStepIndex,
            isDone: _greedyDone,
          )
        else
          _algorithmStepBlock(
            label: 'UCS',
            color: ucsRouteGreen,
            route: ucsCompareRoute,
            step: ucsStep,
            stepIndex: _ucsStepIndex,
            isDone: _ucsDone,
          ),
        const SizedBox(height: 10),
        SearchLegend(isCompareMode: _isCompareMode),
      ],
    );
  }

  Widget _compareMetricRow(String label, String ucsVal, String greedyVal) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              ucsVal,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: primaryBlue,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              greedyVal,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: greedyRoutePurple,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonSection() {
    final ucs = ucsCompareRoute;
    final greedy = greedyCompareRoute;

    String conclusion;
    if (ucs.totalDistance < greedy.totalDistance) {
      conclusion = 'UCS menghasilkan jarak total lebih pendek.';
    } else if (ucs.totalDistance > greedy.totalDistance) {
      conclusion = 'Greedy menghasilkan jarak total lebih pendek.';
    } else {
      conclusion = 'Keduanya menghasilkan jarak total yang sama.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('D', 'Hasil Perbandingan'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pageBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Metrik',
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
                      'UCS',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: primaryBlue,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'Greedy',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: greedyRoutePurple,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 12),
              _compareMetricRow(
                'Total jarak',
                formatDistanceKm(ucs.totalDistance),
                formatDistanceKm(greedy.totalDistance),
              ),
              _compareMetricRow(
                'Node diperiksa',
                '${ucs.visitedCount} node',
                '${greedy.visitedCount} node',
              ),
              _compareMetricRow(
                'Estimasi waktu perjalanan',
                ucs.travelTimeLabel,
                greedy.travelTimeLabel,
              ),
              const Divider(height: 14),
              Text(
                conclusion,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: darkNavy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistorySection({required bool isDrawer}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _sectionHeader('E', 'Riwayat Pencarian')),
            if (_historyItems.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await HistoryStore.clear();
                },
                style: TextButton.styleFrom(
                  foregroundColor: Colors.red,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Hapus', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        if (_loadingHistory)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_historyItems.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pageBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Belum ada riwayat pencarian. Mulai pencarian untuk menyimpan.',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
          )
        else
          ..._historyItems.map((item) {
            final origin = (item['origin'] as String?) ?? '-';
            final destination = (item['destination'] as String?) ?? '-';
            final mode = (item['mode'] as String?) ??
                (item['algorithm'] as String?) ??
                'UCS';
            final distance = (item['distance'] as num?)?.toDouble() ?? 0.0;
            final dateText = _formatDate(item['date'] as String?);
            final badgeColor = mode == 'Compare'
                ? Colors.teal
                : (mode == 'Greedy' ? greedyRoutePurple : ucsRouteGreen);

            final subtitleDistance = mode == 'Compare' &&
                    item['ucsDistance'] != null &&
                    item['greedyDistance'] != null
                ? 'UCS ${formatDistanceKm((item['ucsDistance'] as num).toDouble())} | '
                    'Greedy ${formatDistanceKm((item['greedyDistance'] as num).toDouble())}'
                : formatDistanceKm(distance);

            return Card(
              color: pageBackground,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                onTap: () => _showHistoryDetail(
                  item,
                  closeDrawerOnReplay: isDrawer,
                ),
                leading: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    mode,
                    style: TextStyle(
                      color: badgeColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 10.5,
                    ),
                  ),
                ),
                title: Text(
                  '$origin → $destination',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: darkNavy,
                  ),
                ),
                subtitle: Text(
                  '$subtitleDistance'
                  '${dateText.isNotEmpty ? ' • $dateText' : ''}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.blueGrey),
                ),
                trailing: IconButton(
                  tooltip: 'Tampilkan ulang di peta',
                  icon: const Icon(
                    Icons.play_circle_outline,
                    color: primaryBlue,
                    size: 20,
                  ),
                  onPressed: () => _replayHistoryRoute(
                    origin,
                    destination,
                    mode,
                    closeDrawer: isDrawer,
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSidebar({required bool isDrawer}) {
    final canPause = !_isPaused &&
        (_isSearching ||
            (_hasStarted &&
                (_ucsBusController.isAnimating ||
                    _greedyBusController.isAnimating)));
    final canResume = _isPaused &&
        (_isSearching ||
            (_hasStarted &&
                ((_isUcsEnabled && ucsCompareRoute.found) ||
                    (_isGreedyEnabled && greedyCompareRoute.found))));
    final canStepForward = !_hasStarted || _isSearching;

    return Container(
      color: Colors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeader('A', 'Pengaturan Rute'),
            _locationDropdown(
              label: 'Lokasi Awal',
              value: selectedOrigin,
              onChanged: (value) {
                if (value != null) {
                  setState(() => selectedOrigin = value);
                }
              },
            ),
            const SizedBox(height: 10),
            _locationDropdown(
              label: 'Lokasi Tujuan',
              value: selectedDestination,
              onChanged: (value) {
                if (value != null) {
                  setState(() => selectedDestination = value);
                }
              },
            ),
            const SizedBox(height: 12),
            const Text(
              'Mode Pencarian',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
                color: darkNavy,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'UCS', label: Text('UCS')),
                  ButtonSegment(value: 'Greedy', label: Text('Greedy')),
                  ButtonSegment(value: 'Compare', label: Text('Compare')),
                ],
                selected: {selectedMode},
                onSelectionChanged: (selection) {
                  setState(() {
                    selectedMode = selection.first;
                  });
                  resetVisualization();
                },
              ),
            ),
            const Divider(height: 28),
            _sectionHeader('B', 'Kontrol Pencarian'),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton.icon(
                onPressed: () {
                  if (isDrawer && Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                  startSearchVisualization();
                },
                icon: const Icon(Icons.play_arrow),
                label: const Text('Mulai Pencarian'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryBlue,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: canPause ? pauseVisualization : null,
                  icon: const Icon(Icons.pause, size: 15),
                  label: const Text('Pause', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: canResume ? resumeVisualization : null,
                  icon: const Icon(Icons.play_circle_outline, size: 15),
                  label: const Text('Lanjutkan', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: canStepForward ? stepForward : null,
                  icon: const Icon(Icons.skip_next, size: 15),
                  label: const Text(
                    'Langkah Berikutnya',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: resetVisualization,
                  icon: const Icon(Icons.restart_alt, size: 15),
                  label: const Text('Reset', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'Kecepatan Animasi',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: darkNavy,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: _speedIndex.toDouble(),
                    min: 0,
                    max: (_speedOptions.length - 1).toDouble(),
                    divisions: _speedOptions.length - 1,
                    label: _speedLabels[_speedIndex],
                    onChanged: (value) => _updateSpeedIndex(value.round()),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 44,
                  child: Text(
                    _speedLabels[_speedIndex],
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: primaryBlue,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            _buildProcessSection(),
            const Divider(height: 28),
            _buildHistorySection(isDrawer: isDrawer),
          ],
        ),
      ),
    );
  }

  Widget _buildRightSidebar() {
    final ucsStep = _stepFor(ucsCompareRoute, _ucsStepIndex);
    final greedyStep = _stepFor(greedyCompareRoute, _greedyStepIndex);

    return CalculationTablePanel(
      mode: selectedMode,
      hasStarted: _hasStarted,
      ucsRoute: ucsCompareRoute,
      ucsStep: ucsStep,
      ucsDone: _ucsDone,
      greedyRoute: greedyCompareRoute,
      greedyStep: greedyStep,
      greedyDone: _greedyDone,
      comparisonSummary: _buildComparisonSection(),
    );
  }

  Widget _buildMapPanel() {
    final ucsStep = _stepFor(ucsCompareRoute, _ucsStepIndex);
    final greedyStep = _stepFor(greedyCompareRoute, _greedyStepIndex);

    return AnimatedBuilder(
      animation: Listenable.merge([
        _ucsBusController,
        _greedyBusController,
        _pulseController,
      ]),
      builder: (context, child) {
        if (_isCompareMode) {
          return TransitMapView(
            mapController: mapController,
            isCompareMode: true,
            originName: selectedOrigin,
            destinationName: selectedDestination,
            primaryRoute: ucsCompareRoute,
            primaryStep: ucsStep,
            primarySearching: _hasStarted && !_ucsDone,
            primaryShowFinal: _hasStarted && _ucsDone,
            secondaryRoute: greedyCompareRoute,
            secondaryStep: greedyStep,
            secondarySearching: _hasStarted && !_greedyDone,
            secondaryShowFinal: _hasStarted && _greedyDone,
            busProgress: _ucsBusController.value,
            secondaryBusProgress: _greedyBusController.value,
            pulseProgress: _pulseController.value,
            onNodeTap: _showNodeInfo,
          );
        }

        final isGreedy = selectedMode == 'Greedy';
        return TransitMapView(
          mapController: mapController,
          isCompareMode: false,
          originName: selectedOrigin,
          destinationName: selectedDestination,
          primaryRoute: isGreedy ? greedyCompareRoute : ucsCompareRoute,
          primaryStep: isGreedy ? greedyStep : ucsStep,
          primarySearching: _hasStarted && !(isGreedy ? _greedyDone : _ucsDone),
          primaryShowFinal: _hasStarted && (isGreedy ? _greedyDone : _ucsDone),
          busProgress: isGreedy
              ? _greedyBusController.value
              : _ucsBusController.value,
          pulseProgress: _pulseController.value,
          onNodeTap: _showNodeInfo,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isThreeColumn = constraints.maxWidth >= 1060;
        final isTabletTwoColumn =
            constraints.maxWidth >= 820 && !isThreeColumn;

        if (isThreeColumn) {
          return Row(
            children: [
              SizedBox(
                width: 320,
                height: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      right: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                  child: _buildSidebar(isDrawer: false),
                ),
              ),
              Expanded(child: _buildMapPanel()),
              SizedBox(
                width: 370,
                height: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      left: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                  child: _buildRightSidebar(),
                ),
              ),
            ],
          );
        }

        if (isTabletTwoColumn) {
          return Scaffold(
            endDrawer: Drawer(
              width: 370,
              child: SafeArea(child: _buildRightSidebar()),
            ),
            body: Row(
              children: [
                SizedBox(
                  width: 310,
                  height: double.infinity,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        right: BorderSide(color: Colors.grey.shade200),
                      ),
                    ),
                    child: _buildSidebar(isDrawer: false),
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      _buildMapPanel(),
                      Positioned(
                        top: 12,
                        left: 12,
                        child: Builder(
                          builder: (scaffoldContext) => ElevatedButton.icon(
                            onPressed: () =>
                                Scaffold.of(scaffoldContext).openEndDrawer(),
                            icon: const Icon(Icons.table_chart_outlined),
                            label: const Text('Tabel Perhitungan'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: darkNavy,
                              elevation: 3,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          drawer: Drawer(
            width: 330,
            child: SafeArea(child: _buildSidebar(isDrawer: true)),
          ),
          endDrawer: Drawer(
            width: 350,
            child: SafeArea(child: _buildRightSidebar()),
          ),
          body: Stack(
            children: [
              _buildMapPanel(),
              Positioned(
                top: 12,
                left: 12,
                child: Builder(
                  builder: (scaffoldContext) => ElevatedButton.icon(
                    onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
                    icon: const Icon(Icons.menu),
                    label: const Text('Kontrol & Riwayat'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: darkNavy,
                      elevation: 3,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 62,
                left: 12,
                child: Builder(
                  builder: (scaffoldContext) => ElevatedButton.icon(
                    onPressed: () =>
                        Scaffold.of(scaffoldContext).openEndDrawer(),
                    icon: const Icon(Icons.table_chart_outlined),
                    label: const Text('Tabel Perhitungan'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: darkNavy,
                      elevation: 3,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
