import 'package:blackjack_standalone/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('standalone launcher shows lobby creation and discovery',
      (tester) async {
    await tester.pumpWidget(const BlackjackStandaloneApp());

    expect(find.text('Create public lobby'), findsOneWidget);
    expect(find.text('OPEN LOBBIES'), findsOneWidget);

    await tester.tap(find.text('Private'));
    await tester.pump();
    expect(find.text('Create private lobby'), findsOneWidget);
    expect(find.text('Your player ID'), findsOneWidget);
    expect(find.textContaining('ElBat7a does not encourage gambling'),
        findsOneWidget);
    expect(find.textContaining('practice chips only'), findsOneWidget);
  });
}
