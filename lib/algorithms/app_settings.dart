import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and broadcasts user preferences for the application.
class AppSettings {
  static const String _notificationsKey = 'settings_notifications';
  static const String _saveHistoryKey = 'settings_save_history';

  static final ValueNotifier<bool> notifications = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> saveHistory = ValueNotifier<bool>(true);

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    notifications.value = prefs.getBool(_notificationsKey) ?? true;
    saveHistory.value = prefs.getBool(_saveHistoryKey) ?? true;
    _loaded = true;
  }

  static Future<void> setNotifications(bool value) async {
    notifications.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notificationsKey, value);
  }

  static Future<void> setSaveHistory(bool value) async {
    saveHistory.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_saveHistoryKey, value);
  }

  static Future<bool> isSaveHistoryEnabled() async {
    await load();
    return saveHistory.value;
  }
}
