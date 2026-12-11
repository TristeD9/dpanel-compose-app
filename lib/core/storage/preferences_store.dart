import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesStore {
  static const _themeModeKey = 'pref_theme_mode';
  static const _editorFontSizeKey = 'pref_editor_font_size';
  static const _clipboardAutoDetectKey = 'pref_clipboard_auto_detect';

  Future<ThemeMode> loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_themeModeKey);
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  Future<double> loadEditorFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_editorFontSizeKey) ?? 13.5;
  }

  Future<void> saveEditorFontSize(double size) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_editorFontSizeKey, size);
  }

  Future<bool> loadClipboardAutoDetect() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_clipboardAutoDetectKey) ?? true;
  }

  Future<void> saveClipboardAutoDetect(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_clipboardAutoDetectKey, enabled);
  }
}
