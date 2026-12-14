import 'package:blackjack_game/blackjack_game.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:blackjack_example_host/main.dart';

// Localizations.override changes only the locale, as a host app running in Arabic would.
Widget _screenIn(Locale locale) => MaterialApp(
      home: Builder(
        builder: (context) => Localizations.override(
          context: context,
          locale: locale,
          child: BlackjackScreen(
            launch: GameLaunchConfig(
              gameId: 'g-1',
              backendOrigin: Uri.parse('http://localhost:1'),
              viewerId: 'alice',
              viewerName: 'Alice',
              role: GameViewerRole.player,
            ),
            host: ExampleHost(token: null),
          ),
        ),
      ),
    );

void main() {
  testWidgets('the screen follows the host locale', (tester) async {
    final rtl = find.byWidgetPredicate((widget) =>
        widget is Directionality && widget.textDirection == TextDirection.rtl);

    await tester.pumpWidget(_screenIn(const Locale('ar')));
    expect(rtl, findsWidgets);
    expect(find.text('EN'), findsOneWidget);

    await tester.pumpWidget(_screenIn(const Locale('en')));
    expect(find.text('عربي'), findsOneWidget);
  });
}
