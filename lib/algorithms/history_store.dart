
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

class HistoryStore {
  static const String _key = 'transit_route_history';
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static Future<void> saveIfEnabled({
    required String origin,
    required String destination,
    required String algorithm,
    required double distance,
    Map<String, dynamic>? metadata,
  }) async {
    if (!await AppSettings.isSaveHistoryEnabled()) return;
    await save(
      origin: origin,
      destination: destination,
      algorithm: algorithm,
      distance: distance,
      metadata: metadata,
    );
  }

  static Future<void> save({
    required String origin,
    required String destination,
    required String algorithm,
    required double distance,
    Map<String, dynamic>? metadata,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final history = await getAll();

    history.insert(0, {
      'origin': origin,
      'destination': destination,
      'algorithm': algorithm,
      'distance': distance,
      'date': DateTime.now().toIso8601String(),
      ...?metadata,
    });

    if (history.length > 100) {
      history.removeRange(100, history.length);
    }

    await prefs.setString(_key, jsonEncode(history));
    version.value++;
  }

  static Future<List<Map<String, dynamic>>> getAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);

    if (raw == null) return [];

    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    version.value++;
  }
}

