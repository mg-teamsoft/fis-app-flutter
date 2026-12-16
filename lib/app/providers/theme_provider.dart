import 'package:material_ui/material_ui.dart';

class ThemeProvider extends ChangeNotifier {
  factory ThemeProvider() => _instance;
  ThemeProvider._internal();
  static final ThemeProvider _instance = ThemeProvider._internal();

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;

  bool get isDarkMode => _themeMode == ThemeMode.dark;

  void toggleTheme() {
    _themeMode = isDarkMode ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
  }
}
