import 'dart:async';

import 'package:material_ui/material_ui.dart';

class AuthNavigation {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static Future<void>? _pendingRedirect;
  static bool _loginRouteActive = false;
  static NavigatorState? _loginNavigator;

  /// Completes when the redirect is issued, rather than when login is popped.
  static Future<void> redirectToLogin({String? message}) {
    if (_loginRouteActive &&
        identical(_loginNavigator, navigatorKey.currentState)) {
      return Future<void>.value();
    }
    final pending = _pendingRedirect;
    if (pending != null) return pending;

    final completed = Completer<void>();
    _pendingRedirect = completed.future;
    // API failures can arrive while a route is building or being removed.
    // Coalesce concurrent 401s and navigate after the current frame releases it.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        try {
          final nav = navigatorKey.currentState;
          if (nav == null || !nav.mounted) return;
          _loginRouteActive = true;
          _loginNavigator = nav;
          unawaited(
            nav.pushNamedAndRemoveUntil<void>('/login', (_) => false).then((_) {
              if (identical(_loginNavigator, nav)) {
                _loginRouteActive = false;
              }
            }),
          );
          if (message != null && message.isNotEmpty) {
            scaffoldMessengerKey.currentState?.showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        } finally {
          _pendingRedirect = null;
          completed.complete();
        }
      })
      ..ensureVisualUpdate();
    return completed.future;
  }
}
