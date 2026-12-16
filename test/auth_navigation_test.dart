import 'dart:async';

import 'package:fis_app_flutter/app/services/auth_navigation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Observer extends NavigatorObserver {
  int logins = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == '/login') logins++;
    super.didPush(route, previousRoute);
  }
}

class _ExpiredPage extends StatefulWidget {
  const _ExpiredPage();
  @override
  State<_ExpiredPage> createState() => _ExpiredPageState();
}

class _ExpiredPageState extends State<_ExpiredPage> {
  @override
  void initState() {
    super.initState();
    unawaited(AuthNavigation.redirectToLogin());
    unawaited(AuthNavigation.redirectToLogin());
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('Expired'));
}

void main() {
  testWidgets('coalesces redirects triggered while a route builds', (
    tester,
  ) async {
    final observer = _Observer();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: AuthNavigation.navigatorKey,
        scaffoldMessengerKey: AuthNavigation.scaffoldMessengerKey,
        navigatorObservers: [observer],
        home: const _ExpiredPage(),
        routes: {'/login': (_) => const Scaffold(body: Text('Login'))},
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(observer.logins, 1);
    expect(find.text('Login'), findsOneWidget);

    var completed = false;
    unawaited(
      AuthNavigation.redirectToLogin().then((_) {
        completed = true;
      }),
    );
    await tester.pump();
    expect(completed, isTrue);
    expect(observer.logins, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('redirect future releases API handlers before login is closed', (
    tester,
  ) async {
    final observer = _Observer();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: AuthNavigation.navigatorKey,
        navigatorObservers: [observer],
        home: const Scaffold(body: Text('Home')),
        routes: {'/login': (_) => const Scaffold(body: Text('Login'))},
      ),
    );
    var completed = false;
    unawaited(
      AuthNavigation.redirectToLogin().then((_) {
        completed = true;
      }),
    );
    unawaited(AuthNavigation.redirectToLogin());
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(observer.logins, 1);
    expect(AuthNavigation.navigatorKey.currentState!.canPop(), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
