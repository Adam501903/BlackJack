import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:playing_cards/playing_cards.dart' as playing_cards;

import '../audio/table_sounds.dart';
import '../host/game_host.dart';
import '../models/card_view.dart';
import '../models/game_launch_config.dart';
import '../models/game_snapshot.dart';
import '../models/player_chips.dart';
import '../state/game_controller.dart';
import '../widgets/chip_stacks.dart';

class BlackjackScreen extends StatefulWidget {
  const BlackjackScreen({
    super.key,
    required this.launch,
    required this.host,
    @visibleForTesting this.controller,
  });

  final GameLaunchConfig launch;
  final GameHost host;

  /// Tests inject a pre-filled controller so the table can be rendered without a server.
  final GameController? controller;

  @override
  State<BlackjackScreen> createState() => _BlackjackScreenState();
}

class _BlackjackScreenState extends State<BlackjackScreen> {
  late final GameController _controller;
  final _sounds = TableSounds();
  late bool _soundOn = widget.launch.soundEnabled;

  /// The last snapshot whose sounds and chip moves were handled.
  GameSnapshot? _heard;

  /// Each player's actual chips, by player ID.
  final Map<String, PlayerChips> _chips = {};
  int _selectedBet = 100;
  bool _spectating = false;
  late final Timer _countdown;

  static const _background = Color(0xFF090B0E);
  static const _surface = Color(0xFF11161B);
  static const _felt = Color(0xFF123D35);
  static const _red = Color(0xFFD52B3E);
  static const _gold = Color(0xFFE5BD76);

  @override
  void initState() {
    super.initState();
    final injected = widget.controller;
    _controller = (injected ??
        GameController(launch: widget.launch, host: widget.host))
      ..addListener(_onTableChanged);
    _heard = _controller.snapshot;
    if (_heard case final snapshot?) _moveChips(snapshot);
    if (injected == null) _controller.connect();
    // Repaint the AFK countdown each second while the table is waiting on someone.
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_controller.snapshot?.turnDeadlineMs != null) _refresh();
    });
  }

  @override
  void dispose() {
    _countdown.cancel();
    _controller.removeListener(_onTableChanged);
    _sounds.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _onTableChanged() {
    final snapshot = _controller.snapshot;
    if (snapshot != null && !identical(snapshot, _heard)) {
      _moveChips(snapshot);
      if (_soundOn) _sounds.play(soundCues(_heard, snapshot));
      _heard = snapshot;
    }
    _refresh();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _text(String key) {
    const english = {
      'table': 'THE TABLE',
      'practice': 'PRACTICE HAND',
      'dealer': 'DEALER',
      'you': 'YOU',
      'chips': 'PRACTICE CHIPS',
      'bet': 'CHOOSE YOUR BET',
      'placeBet': 'PLACE BET',
      'yourTurn': 'YOUR TURN',
      'waiting': 'Waiting for other players',
      'connect': 'Connecting to the table…',
      'reconnecting': 'Reconnecting… your hand is safe.',
      'finished': 'HAND COMPLETE',
      'continue': 'CONTINUE',
      'restart': 'RESTART',
      'broke': 'Not enough chips to bet',
      'hit': 'HIT',
      'stand': 'STAND',
      'double': 'DOUBLE',
      'split': 'SPLIT',
      'leave': 'Leave table',
      'mute': 'Mute sounds',
      'unmute': 'Turn sounds on',
      'retry': 'Try again',
      'disclaimer':
          'ElBat7a does not encourage gambling. Any chips won are for in-game play only and have no real-world monetary value.',
      'dealerTurn': 'Dealer turn',
      'error': 'Table connection',
      'round': 'PRACTICE TABLE',
      'bustedOut':
          'You are out of chips. Watch the rest of the game or leave the lobby.',
      'gameOver': 'GAME OVER',
      'outBusted': 'OUT',
      'outLeft': 'LEFT',
      'winnerIs': 'The winner is',
      'winnerYou': 'you!',
      'theDealer': 'the dealer',
      'restartGame': 'RESTART',
      'readyUp': 'READY',
      'leaveTable': 'LEAVE TABLE',
      'offline': 'OFFLINE',
      'kickedAfk': 'You were removed from the table for inactivity.',
      'kickedLeft': 'You left the table.',
      'back': 'BACK',
      'playOrder': 'PLAY ORDER',
      'bust': 'BUST',
      'betLabel': 'BET',
      'result.Win': 'Win',
      'result.Lose': 'Lose',
      'result.Push': 'Push',
      'result.Bust': 'Bust',
      'result.Blackjack': 'Blackjack',
      'result.Dealer blackjack': 'Dealer blackjack',
      'spectate': 'WATCH AS SPECTATOR',
      'spectating': 'You are out of chips and watching the rest of the game.',
      'leaveLobby': 'LEAVE LOBBY',
      'readyWaiting': 'READY · WAITING FOR PLAYERS',
      'ready': 'Ready',
    };
    return english[key] ?? key;
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _controller.snapshot;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Stack(
            children: [
              const Positioned.fill(child: _AmbientBackground()),
              Column(
                children: [
                  _header(),
                  Expanded(
                    child: _controller.kickedReason != null
                        ? _kickedState()
                        : snapshot == null
                            ? _connectionState()
                            : _table(snapshot),
                  ),
                  _disclaimer(),
                ],
              ),
              if (snapshot != null &&
                  snapshot.gameOver &&
                  _controller.kickedReason == null)
                Positioned.fill(child: _gameOverPopup(snapshot)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _red.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: _red.withValues(alpha: 0.4)),
            ),
            child: const Icon(Icons.style_rounded, color: _red, size: 21),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _text('table'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _text('round'),
                  style: const TextStyle(
                    color: Color(0xFF8A939B),
                    fontSize: 10,
                    letterSpacing: 1.4,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _text(_soundOn ? 'mute' : 'unmute'),
            onPressed: () => setState(() => _soundOn = !_soundOn),
            icon: Icon(
                _soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: _gold),
          ),
          IconButton(
            tooltip: _text('leave'),
            onPressed: () => _controller.leave(),
            icon: const Icon(Icons.close_rounded, color: Color(0xFFADB4BA)),
          ),
        ],
      ),
    );
  }

  Widget _connectionState() {
    final message = _controller.errorMessage ??
        switch (_controller.connectionPhase) {
          ConnectionPhase.connecting => _text('connect'),
          ConnectionPhase.reconnecting => _text('reconnecting'),
          ConnectionPhase.connected => _text('connect'),
          ConnectionPhase.failed => _text('error'),
        };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_controller.connectionPhase != ConnectionPhase.failed)
              const CircularProgressIndicator(color: _red),
            const SizedBox(height: 18),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
            if (_controller.connectionPhase == ConnectionPhase.failed) ...[
              const SizedBox(height: 14),
              if (_controller.canRetry)
                FilledButton(
                  onPressed: _controller.connect,
                  style: FilledButton.styleFrom(backgroundColor: _red),
                  child: Text(_text('retry')),
                ),
              TextButton(
                onPressed: _controller.leave,
                child: Text(_text('back')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kickedState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.timer_off_outlined, color: _gold, size: 40),
            const SizedBox(height: 14),
            Text(
              _text(_controller.kickedReason == 'AFK_KICK'
                  ? 'kickedAfk'
                  : 'kickedLeft'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _controller.leave,
              style: FilledButton.styleFrom(backgroundColor: _red),
              child: Text(_text('back')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _table(GameSnapshot snapshot) {
    final self = snapshot.self;
    final selfHandIndex = snapshot.currentPlayerId == widget.launch.viewerId
        ? snapshot.currentHandIndex
        : null;
    final currentHand = self != null &&
            selfHandIndex != null &&
            selfHandIndex < self.hands.length
        ? self.hands[selfHandIndex]
        : null;
    final isYourTurn = snapshot.currentPlayerId == widget.launch.viewerId;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: constraints.maxHeight > 26
                    ? constraints.maxHeight - 26
                    : 0),
            child: Column(
              children: [
                _phasePill(snapshot),
                const SizedBox(height: 10),
                _roundTable(snapshot),
                const SizedBox(height: 14),
                _actionPanel(snapshot, self, currentHand, isYourTurn),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _phasePill(GameSnapshot snapshot) {
    final label = switch (snapshot.phase) {
      _ when snapshot.gameOver => _text('gameOver'),
      'BETTING' => _text('bet'),
      'PLAYING' when snapshot.currentPlayerId == widget.launch.viewerId =>
        _text('yourTurn'),
      'PLAYING' => _text('waiting'),
      'DEALER' => _text('dealerTurn'),
      _ => _text('finished'),
    };
    final secondsLeft =
        snapshot.gameOver ? null : _controller.secondsToDeadline;
    final pillText = secondsLeft == null ? label : '$label · ${secondsLeft}s';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: _gold.withValues(alpha: 0.25)),
      ),
      child: Text(
        pillText,
        style: const TextStyle(
            color: _gold,
            fontWeight: FontWeight.w700,
            fontSize: 11,
            letterSpacing: 1),
      ),
    );
  }

  // The table is laid out at this logical size and scaled down to fit, so seats never overlap on small screens.
  static const _tableSize = Size(620, 560);
  static const _seatSize = Size(156, 176);
  static const _dealerSize = Size(210, 150);

  /// Round table with the dealer at the top and this player always at the bottom. Play goes anticlockwise:
  /// the players who act after you sit up the right side, the players who act before you come down the left.
  Widget _roundTable(GameSnapshot snapshot) {
    final players = snapshot.players;
    final center = Offset(_tableSize.width / 2, _tableSize.height / 2);
    final radiusX = _tableSize.width / 2 - _seatSize.width / 2 - 6;
    final radiusY = _tableSize.height / 2 - _seatSize.height / 2 - 6;
    final selfIndex = math.max(
        0, players.indexWhere((player) => player.id == widget.launch.viewerId));
    final afterYou = (players.length - 1) ~/ 2;
    Offset slot(int index) {
      // 0 = you, 1.. = after you in play order (wrapping around the seat list).
      final offset = (index - selfIndex) % players.length;
      // Seats are 60° apart; screen y points down, so a smaller angle is further anticlockwise.
      final steps = offset <= afterYou ? offset : offset - players.length;
      final angle = math.pi / 2 - steps * math.pi / 3;
      return center +
          Offset(radiusX * math.cos(angle), radiusY * math.sin(angle));
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _tableSize.width),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox.fromSize(
          size: _tableSize,
          child: Stack(
            children: [
              Positioned.fill(
                left: 52,
                right: 52,
                top: 62,
                bottom: 62,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: OvalBorder(
                      side:
                          BorderSide(color: const Color(0xFF6B4A2B), width: 14),
                    ),
                    gradient: const RadialGradient(
                      colors: [Color(0xFF1B5A4B), _felt, Color(0xFF0B2B25)],
                      stops: [0, 0.65, 1],
                    ),
                    shadows: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 30,
                          offset: const Offset(0, 14)),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: center.dx - 60,
                top: center.dy - 18,
                width: 120,
                child: Column(
                  children: [
                    Icon(Icons.rotate_left_rounded,
                        color: Colors.white.withValues(alpha: 0.28), size: 22),
                    Text(_text('playOrder'),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.28),
                            fontSize: 9,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Positioned(
                left: center.dx - _dealerSize.width / 2,
                top: 4,
                width: _dealerSize.width,
                height: _dealerSize.height,
                child: _dealerSeat(snapshot),
              ),
              for (var index = 0; index < players.length; index++)
                Positioned(
                  key: ValueKey('seat-${players[index].id}'),
                  left: slot(index).dx - _seatSize.width / 2,
                  top: slot(index).dy - _seatSize.height / 2,
                  width: _seatSize.width,
                  height: _seatSize.height,
                  child: _seat(snapshot, players[index]),
                ),
              for (var index = 0; index < players.length; index++)
                _wagerOnFelt(snapshot, players[index], slot(index), center),
            ],
          ),
        ),
      ),
    );
  }

  bool _isChoosing(GameSnapshot snapshot, PlayerView player) =>
      snapshot.phase == 'BETTING' &&
      player.id == widget.launch.viewerId &&
      !player.betPlaced &&
      player.out == null &&
      _selectedBet <= player.chips;

  int _wagered(GameSnapshot snapshot, PlayerView player) =>
      snapshot.phase == 'COMPLETE'
          ? 0
          : player.hands.fold(0, (sum, hand) => sum + hand.wager);

  void _moveChips(GameSnapshot snapshot) {
    for (final player in snapshot.players) {
      final wagered = _wagered(snapshot, player);
      final chips = _chips[player.id];
      chips == null
          ? _chips[player.id] = PlayerChips(player.chips, wagered)
          : chips.update(player.chips, wagered);
    }
  }

  /// What to show on the felt and at the seat. A bet still being chosen is already taken out of the player's pile.
  ({Chips felt, Chips seat}) _shownChips(
      GameSnapshot snapshot, PlayerView player) {
    final chips = _chips[player.id]!;
    if (!_isChoosing(snapshot, player)) {
      return (felt: chips.felt, seat: chips.seat);
    }
    final bet = takeChips(chips.seat, _selectedBet);
    return (felt: bet.taken, seat: bet.left);
  }

  static const _wagerSize = Size(70, 52);

  /// The player's chips in play, on the felt between their seat and the middle. They leave it when the hand is settled.
  /// While this player is still choosing, their selected bet shows there faded.
  Widget _wagerOnFelt(
      GameSnapshot snapshot, PlayerView player, Offset seat, Offset center) {
    final choosing = _isChoosing(snapshot, player);
    final wager = choosing ? _selectedBet : _wagered(snapshot, player);
    final side = (seat.dx - center.dx).abs() < 1
        ? 0
        : seat.dx > center.dx
            ? 1
            : -1;
    final spot = side == 0
        ? Offset(
            seat.dx, seat.dy - _seatSize.height / 2 - _wagerSize.height / 2 - 4)
        : Offset(
            seat.dx - side * (_seatSize.width / 2 + _wagerSize.width / 2 + 4),
            // The lower side seats are level with the top of yours, so their bets move up clear of it.
            seat.dy > center.dy ? seat.dy - 36 : seat.dy);
    return Positioned(
      key: ValueKey('wager-${player.id}'),
      left: spot.dx - _wagerSize.width / 2,
      top: spot.dy - _wagerSize.height / 2,
      width: _wagerSize.width,
      height: _wagerSize.height,
      child: wager == 0
          ? const SizedBox.shrink()
          : Opacity(
              opacity: choosing ? 0.5 : 1,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                      child: ChipStacks(
                          chips: _shownChips(snapshot, player).felt,
                          chipSize: 26)),
                  const SizedBox(height: 2),
                  Text('$wager',
                      style: const TextStyle(
                          color: _gold,
                          fontSize: 11,
                          height: 1.2,
                          fontWeight: FontWeight.w800)),
                ],
              ),
            ),
    );
  }

  Widget _dealerSeat(GameSnapshot snapshot) {
    final dealer = snapshot.dealer;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: snapshot.phase == 'DEALER'
                ? _gold.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_text('dealer'),
                  style: const TextStyle(
                      color: Color(0xFFB4C9BE),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                      fontSize: 11)),
              if (dealer.cards.isNotEmpty) ...[
                const SizedBox(width: 8),
                dealer.holeCardHidden || dealer.total == null
                    // Only the up-card is known: show its value and that one card is still hidden.
                    ? _scoreBadge(_visibleTotal(dealer.cards).$1,
                        _visibleTotal(dealer.cards).$2,
                        hidden: dealer.holeCardHidden)
                    : _scoreBadge(dealer.total!, dealer.soft == true),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Center(
              child: _cardRow(dealer.cards,
                  hiddenCard: dealer.holeCardHidden, cardHeight: 92),
            ),
          ),
        ],
      ),
    );
  }

  Widget _seat(GameSnapshot snapshot, PlayerView player) {
    final isSelf = player.id == widget.launch.viewerId;
    final isCurrent = player.id == snapshot.currentPlayerId;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCurrent
              ? _gold.withValues(alpha: 0.85)
              : isSelf
                  ? _red.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.08),
          width: isCurrent ? 2 : 1,
        ),
        boxShadow: isCurrent
            ? [BoxShadow(color: _gold.withValues(alpha: 0.25), blurRadius: 14)]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 22,
                child: ClipOval(
                    child: widget.host.buildAvatar(context, player.id, null)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isSelf ? '${player.name} · ${_text('you')}' : player.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: isSelf ? Colors.white : const Color(0xFFC3C8CC),
                      fontSize: 10,
                      fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                  switch (player.out) {
                    'busted' => _text('outBusted'),
                    'left' => _text('outLeft'),
                    _ when _controller.offlinePlayerIds.contains(player.id) =>
                      _text('offline'),
                    _ => '${player.chips}',
                  },
                  style: const TextStyle(
                      color: _gold, fontWeight: FontWeight.w700, fontSize: 10)),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 18,
            child: ChipStacks(
                chips: _shownChips(snapshot, player).seat,
                chipSize: 18,
                sideways: true),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: player.hands.isEmpty
                ? Center(
                    child: Text(
                      player.betPlaced || player.ready ? _text('ready') : '…',
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  )
                // Every hand stays in view: after a split they shrink together when the seat is too narrow.
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: Row(
                      spacing: 5,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (handIndex, hand) in player.hands.indexed)
                          Container(
                            padding: const EdgeInsets.fromLTRB(5, 3, 5, 2),
                            decoration: BoxDecoration(
                              color: isCurrent &&
                                      snapshot.currentHandIndex == handIndex
                                  ? const Color(0xFF263A33)
                                  : const Color(0xFF171D22),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              children: [
                                Text('${_text('betLabel')} ${hand.wager}',
                                    style: const TextStyle(
                                        color: _gold,
                                        fontSize: 8,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                _cardRow(hand.cards,
                                    cardHeight: 52, overlap: true),
                                const SizedBox(height: 3),
                                if (hand.cards.isNotEmpty)
                                  _scoreBadge(hand.total, hand.soft),
                                if (hand.result != null)
                                  Text(
                                    // The server sends stable English result codes; map them to display text.
                                    _text('result.${hand.result}'),
                                    style: TextStyle(
                                        color: hand.result == 'Win' ||
                                                hand.result == 'Blackjack'
                                            ? const Color(0xFF8DD3AA)
                                            : hand.result == 'Push'
                                                ? Colors.white70
                                                : const Color(0xFFFF8790),
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _actionPanel(
    GameSnapshot snapshot,
    PlayerView? self,
    HandView? currentHand,
    bool isYourTurn,
  ) {
    // The game-over popup covers the table and holds all the choices.
    if (snapshot.gameOver) return const SizedBox.shrink();

    if (self?.out == 'busted') {
      return _spectating
          ? _exitPanel(Icons.visibility_outlined, _text('spectating'))
          : _exitPanel(
              Icons.account_balance_wallet_outlined,
              _text('bustedOut'),
              primaryLabel: _text('spectate'),
              onPrimary: () => setState(() => _spectating = true),
            );
    }

    if (snapshot.phase == 'BETTING') {
      final hasBet = self?.betPlaced ?? false;
      if (snapshot.practiceMode && (self?.chips ?? 0) < 10 && !hasBet) {
        return _practiceRoundPanel(self, canContinue: false);
      }
      return _panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeading(
                _text('bet'), '${self?.chips ?? 0} ${_text('chips')}'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [10, 20, 50, 100, 200, 500].map((amount) {
                final enabled = !hasBet && amount <= (self?.chips ?? 0);
                final selected = _selectedBet == amount;
                return ChoiceChip(
                  label: Text('$amount'),
                  selected: selected,
                  onSelected: enabled
                      ? (_) => setState(() => _selectedBet = amount)
                      : null,
                  selectedColor: _red,
                  backgroundColor: const Color(0xFF1C242A),
                  labelStyle: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontWeight: FontWeight.w700),
                  side: BorderSide(color: selected ? _red : Colors.white12),
                );
              }).toList(),
            ),
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: hasBet || (_selectedBet > (self?.chips ?? 0))
                    ? null
                    : () => _controller.placeBet(_selectedBet),
                style: FilledButton.styleFrom(
                    backgroundColor: _red,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: Text(hasBet ? _text('waiting') : _text('placeBet'),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, letterSpacing: 1)),
              ),
            ),
          ],
        ),
      );
    }

    if (snapshot.phase == 'PLAYING' && isYourTurn && currentHand != null) {
      return _panel(
        child: Column(
          children: [
            _panelHeading(_text('yourTurn'), '${currentHand.total}'),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 9,
              runSpacing: 8,
              children: [
                for (final action in snapshot.legalActions)
                  _actionButton(action),
              ],
            ),
          ],
        ),
      );
    }

    if (snapshot.phase == 'COMPLETE' && snapshot.practiceMode) {
      final active = snapshot.players.where((player) => player.out == null);
      final readyCount = active.where((player) => player.ready).length;
      return _practiceRoundPanel(
        self,
        canContinue: (self?.chips ?? 0) >= 10,
        waiting: (self?.ready ?? false)
            ? '${_text('readyWaiting')} $readyCount/${active.length}'
            : null,
      );
    }

    return _panel(
      child: Row(
        children: [
          Icon(
            snapshot.phase == 'COMPLETE'
                ? Icons.emoji_events_outlined
                : Icons.hourglass_bottom_rounded,
            color: _gold,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              snapshot.phase == 'COMPLETE'
                  ? _text('finished')
                  : snapshot.phase == 'DEALER'
                      ? _text('dealerTurn')
                      : _text('waiting'),
              style: const TextStyle(
                  color: Colors.white70, fontWeight: FontWeight.w700),
            ),
          ),
          if (snapshot.phase == 'COMPLETE')
            Text(
              (self?.roundNet ?? 0) >= 0
                  ? '+${self?.roundNet ?? 0}'
                  : '${self?.roundNet ?? 0}',
              style: TextStyle(
                color: (self?.roundNet ?? 0) >= 0
                    ? const Color(0xFF8DD3AA)
                    : const Color(0xFFFF8790),
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
        ],
      ),
    );
  }

  Widget _gameOverPopup(GameSnapshot snapshot) {
    final winner = snapshot.players
        .where((player) => player.id == snapshot.winnerId)
        .firstOrNull;
    final winnerName = winner == null
        ? _text('theDealer')
        : winner.id == widget.launch.viewerId
            ? _text('winnerYou')
            : winner.name;
    final ownerId = snapshot.ownerId;
    final isOwner = ownerId == widget.launch.viewerId;
    Widget button(String label, VoidCallback onPressed, Color color) =>
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: color,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(label,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, letterSpacing: 1)),
          ),
        );
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.6),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF141A1F),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _gold.withValues(alpha: 0.35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.emoji_events_rounded, color: _gold, size: 44),
              const SizedBox(height: 10),
              Text(_text('gameOver'),
                  style: const TextStyle(
                      color: _gold,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5)),
              const SizedBox(height: 8),
              Text(
                '${_text('winnerIs')} $winnerName',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800),
              ),
              if (_controller.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(_controller.errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Color(0xFFFF8790), fontSize: 12)),
              ],
              const SizedBox(height: 18),
              // Only lobby games can be replayed; the owner restarts the lobby, others ready up for it.
              if (ownerId != null) ...[
                button(_text(isOwner ? 'restartGame' : 'readyUp'),
                    _controller.rematch, _red),
                const SizedBox(height: 8),
              ],
              button(_text('leaveTable'), _controller.leave,
                  const Color(0xFF273139)),
            ],
          ),
        ),
      ),
    );
  }

  /// Busted players: watch as a spectator, or leave.
  Widget _exitPanel(IconData icon, String message,
      {String? primaryLabel, VoidCallback? onPrimary}) {
    final hasPrimary = primaryLabel != null;
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _gold),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (hasPrimary) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onPrimary,
                style: FilledButton.styleFrom(
                  backgroundColor: _red,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(
                  primaryLabel,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, letterSpacing: 1),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _controller.leave,
              style: FilledButton.styleFrom(
                backgroundColor: hasPrimary ? const Color(0xFF273139) : _red,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                _text('leaveLobby'),
                style: const TextStyle(
                    fontWeight: FontWeight.w800, letterSpacing: 1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _practiceRoundPanel(PlayerView? self,
      {required bool canContinue, String? waiting}) {
    // This hand's result, not the running total since the game started.
    final netPoints = self?.roundNet ?? 0;
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                canContinue
                    ? Icons.emoji_events_outlined
                    : Icons.account_balance_wallet_outlined,
                color: _gold,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  canContinue ? _text('finished') : _text('broke'),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                netPoints >= 0 ? '+$netPoints' : '$netPoints',
                style: TextStyle(
                  color: netPoints >= 0
                      ? const Color(0xFF8DD3AA)
                      : const Color(0xFFFF8790),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: waiting != null
                  ? null
                  : canContinue
                      ? _controller.continuePractice
                      : _controller.restartPractice,
              style: FilledButton.styleFrom(
                backgroundColor: _red,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                waiting ?? (canContinue ? _text('continue') : _text('restart')),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton(String action) {
    final emphasized = action == 'hit' || action == 'stand';
    return SizedBox(
      width: emphasized ? 126 : 108,
      child: FilledButton(
        onPressed: () => _controller.act(action),
        style: FilledButton.styleFrom(
          backgroundColor: action == 'hit' ? _red : const Color(0xFF273139),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
        child: Text(_text(action),
            style:
                const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
      ),
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_controller.errorMessage != null) ...[
            Text(_controller.errorMessage!,
                style: const TextStyle(color: Color(0xFFFF9A9F), fontSize: 12)),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }

  Widget _panelHeading(String title, String trailing) {
    return Row(
      children: [
        Expanded(
            child: Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1))),
        Text(trailing,
            style: const TextStyle(
                color: _gold, fontSize: 11, fontWeight: FontWeight.w700)),
      ],
    );
  }

  /// The hand's score, readable at a glance: soft hands as "7/17", 21 in gold, busts in red.
  Widget _scoreBadge(int total, bool soft, {bool hidden = false}) {
    final bust = total > 21;
    final label = hidden
        ? '${soft ? '${total - 10}/$total' : '$total'} + ?'
        : bust
            ? '$total ${_text('bust')}'
            : soft && total < 21
                ? '${total - 10}/$total'
                : '$total';
    final color = bust
        ? const Color(0xFFE0465A)
        : total == 21 && !hidden
            ? _gold
            : const Color(0xFF0B0F12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: bust ? color : _gold.withValues(alpha: 0.7)),
      ),
      child: Text(label,
          style: TextStyle(
              color:
                  total == 21 && !hidden && !bust ? Colors.black : Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w900)),
    );
  }

  /// Blackjack value of the cards a player can see, with soft aces.
  (int, bool) _visibleTotal(List<CardView> cards) {
    var total = 0;
    var aces = 0;
    for (final card in cards) {
      if (card.rank == 'A') {
        total += 11;
        aces += 1;
      } else {
        total += int.tryParse(card.rank) ?? 10;
      }
    }
    while (total > 21 && aces > 0) {
      total -= 10;
      aces -= 1;
    }
    return (total, aces > 0);
  }

  Widget _cardRow(List<CardView> cards,
      {required double cardHeight,
      bool hiddenCard = false,
      bool overlap = false}) {
    final allCards = <Widget>[
      for (final card in cards) _PlayingCard(card: card, height: cardHeight),
      if (hiddenCard) _PlayingCard.back(height: cardHeight),
    ];
    if (allCards.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: cardHeight,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < allCards.length; index++)
                overlap && index > 0
                    // Takes up only the part that shows, and covers the card before it.
                    ? Align(
                        alignment: Alignment.centerRight,
                        widthFactor: 0.47,
                        child: allCards[index],
                      )
                    : Padding(
                        padding: EdgeInsets.only(left: index == 0 ? 0 : 6),
                        child: allCards[index]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _disclaimer() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF281317).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _red.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              color: Color(0xFFF17882), size: 16),
          const SizedBox(width: 8),
          Expanded(
              child: Text(_text('disclaimer'),
                  style: const TextStyle(
                      color: Color(0xFFE3C6C9), fontSize: 10, height: 1.35))),
        ],
      ),
    );
  }
}

class _PlayingCard extends StatelessWidget {
  const _PlayingCard({required this.card, required this.height})
      : isBack = false;

  const _PlayingCard.back({required this.height})
      : card = null,
        isBack = true;

  final CardView? card;
  final double height;
  final bool isBack;

  @override
  Widget build(BuildContext context) {
    final playingCard = card == null
        ? playing_cards.PlayingCard(
            playing_cards.Suit.spades,
            playing_cards.CardValue.ace,
          )
        : card!.toPlayingCard();
    return SizedBox(
      height: height,
      child: playing_cards.PlayingCardView(
        card: playingCard,
        showBack: isBack,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: Color(0xFFD8D1C2), width: 0.5),
        ),
      ),
    );
  }
}

class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.82, -0.85),
          radius: 1.3,
          colors: [Color(0xFF241418), Color(0xFF111317), Color(0xFF090B0E)],
          stops: [0, 0.44, 1],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}
