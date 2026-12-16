import 'package:material_ui/material_ui.dart';

final class AppLocalization {
  static const Iterable<LocalizationsDelegate<dynamic>> _delegates =
      GlobalMaterialLocalizations.delegates;

  static final List<Locale> _supportedLocales = [
    const Locale('en'),
    const Locale('tr'),
    const Locale('tr', 'TR'),
  ];

  // GET Function
  Iterable<LocalizationsDelegate<dynamic>> get delegate => _delegates;
  List<Locale> get supportLocales => _supportedLocales;
}
