import 'package:playing_cards/playing_cards.dart' as playing_cards;

class CardView {
  const CardView({required this.rank, required this.suit});

  final String rank;
  final String suit;

  factory CardView.fromJson(Map<String, Object?> json) {
    final rank = json['rank'];
    final suit = json['suit'];
    if (rank is! String || suit is! String) {
      throw const FormatException('Card data is malformed');
    }
    return CardView(rank: rank, suit: suit);
  }

  String get symbol => switch (suit) {
        'hearts' => '♥',
        'diamonds' => '♦',
        'clubs' => '♣',
        'spades' => '♠',
        _ => throw FormatException('Unknown card suit: $suit'),
      };

  bool get isRed => suit == 'hearts' || suit == 'diamonds';

  playing_cards.PlayingCard toPlayingCard() {
    final cardSuit = switch (suit) {
      'spades' => playing_cards.Suit.spades,
      'hearts' => playing_cards.Suit.hearts,
      'diamonds' => playing_cards.Suit.diamonds,
      'clubs' => playing_cards.Suit.clubs,
      _ => throw FormatException('Unknown card suit: $suit'),
    };
    final cardValue = switch (rank) {
      'A' => playing_cards.CardValue.ace,
      '2' => playing_cards.CardValue.two,
      '3' => playing_cards.CardValue.three,
      '4' => playing_cards.CardValue.four,
      '5' => playing_cards.CardValue.five,
      '6' => playing_cards.CardValue.six,
      '7' => playing_cards.CardValue.seven,
      '8' => playing_cards.CardValue.eight,
      '9' => playing_cards.CardValue.nine,
      '10' => playing_cards.CardValue.ten,
      'J' => playing_cards.CardValue.jack,
      'Q' => playing_cards.CardValue.queen,
      'K' => playing_cards.CardValue.king,
      _ => throw FormatException('Unknown card rank: $rank'),
    };
    return playing_cards.PlayingCard(cardSuit, cardValue);
  }
}
