import 'package:blackjack_standalone/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('standalone launcher shows play-money disclaimer and join form',
      (tester) async {
    await tester.pumpWidget(const BlackjackStandaloneApp());

    expect(find.text('Create practice table'), findsOneWidget);
    expect(find.text('Join existing table'), findsOneWidget);
    expect(find.textContaining('ElBat7a does not encourage gambling'),
        findsOneWidget);
    expect(find.textContaining('no cash or prizes'), findsOneWidget);
  });
}
