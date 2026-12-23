class PriorityEntry<T> {
  final T value;
  final double priority;
  final int sequence;

  const PriorityEntry({
    required this.value,
    required this.priority,
    required this.sequence,
  });
}

class MinPriorityQueue<T> {
  final List<PriorityEntry<T>> _heap = [];
  int _sequence = 0;

  bool get isEmpty => _heap.isEmpty;
  bool get isNotEmpty => _heap.isNotEmpty;
  int get length => _heap.length;

  bool _less(PriorityEntry<T> a, PriorityEntry<T> b) {
    if (a.priority == b.priority) {
      return a.sequence < b.sequence;
    }

    return a.priority < b.priority;
  }

  void add(T value, double priority) {
    if (!priority.isFinite) {
      throw ArgumentError('Priority must be finite.');
    }

    _heap.add(
      PriorityEntry<T>(value: value, priority: priority, sequence: _sequence++),
    );

    var index = _heap.length - 1;

    while (index > 0) {
      final parent = (index - 1) ~/ 2;

      if (!_less(_heap[index], _heap[parent])) {
        break;
      }

      final temp = _heap[index];
      _heap[index] = _heap[parent];
      _heap[parent] = temp;

      index = parent;
    }
  }

  PriorityEntry<T> removeMin() {
    if (_heap.isEmpty) {
      throw StateError('Priority queue is empty.');
    }

    final result = _heap.first;
    final last = _heap.removeLast();

    if (_heap.isEmpty) {
      return result;
    }

    _heap[0] = last;

    var index = 0;

    while (true) {
      final left = index * 2 + 1;
      final right = index * 2 + 2;

      var smallest = index;

      if (left < _heap.length && _less(_heap[left], _heap[smallest])) {
        smallest = left;
      }

      if (right < _heap.length && _less(_heap[right], _heap[smallest])) {
        smallest = right;
      }

      if (smallest == index) {
        break;
      }

      final temp = _heap[index];
      _heap[index] = _heap[smallest];
      _heap[smallest] = temp;

      index = smallest;
    }

    return result;
  }
}
