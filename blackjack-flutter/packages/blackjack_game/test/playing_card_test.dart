// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playing_cards/playing_cards.dart';

import 'package:blackjack_game/src/models/card_view.dart';

void main() {
  testWidgets('renders package card faces and backs', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 300,
          height: 150,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  SizedBox(
                    height: 110,
                    child: PlayingCardView(
                      card: const CardView(rank: 'Q', suit: 'hearts')
                          .toPlayingCard(),
                    ),
                  ),
                  SizedBox(
                    height: 110,
                    child: PlayingCardView(
                      card: PlayingCard(Suit.spades, CardValue.ace),
                      showBack: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlayingCardView), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
