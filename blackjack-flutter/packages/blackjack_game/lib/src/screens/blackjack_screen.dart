import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../audio/table_sounds.dart';
import '../host/game_host.dart';
import '../models/card_view.dart';
import '../models/game_launch_config.dart';
import '../models/game_snapshot.dart';
import '../models/player_chips.dart';
import '../state/game_controller.dart';
import '../widgets/bet_picker.dart';
import '../widgets/chip_stacks.dart';
import '../widgets/table_felt.dart';
import '../widgets/table_motion.dart';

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
  int _wheelBet = 100;
  bool _betByChips = false;

  /// How long the current wait was when it was first seen, for the timer's bar.
  ({int deadlineMs, int totalMs})? _wait;
  bool _spectating = false;

  // Motion. The server sends whole tables, so what moved is worked out from one snapshot to the next.
  final _canvasKey = GlobalKey();
  final Map<String, GlobalKey> _cardKeys = {};

  /// When each newly dealt card leaves the deck, by card ID.
  final Map<String, int> _cardDelays = {};
  final List<TableFlight> _flights = [];
  final List<Timer> _motionTimers = [];

  /// What each player has in the pot while chips are still on their way, by player ID.
  final Map<String, Chips> _feltShown = {};

  /// Places on the canvas, refreshed by each layout.
  final Map<String, Offset> _pileSpots = {};
  Offset _potSpot = Offset.zero;

  /// Where the pot waits while this player is still choosing a bet below it.
  Offset _potSpotWhileBetting = Offset.zero;
  Offset _dealerSpot = Offset.zero;
  Offset _pickerSpot = Offset.zero;
  Offset _deckSpot = Offset.zero;
  int _shuffles = 0;

  /// Cards are still being dealt or the dealer is still drawing: results and choices wait.
  bool _revealing = false;

  /// The hand itself is being dealt, so its scores wait too.
  bool _dealing = false;

  /// The bets are still on their way to whoever won them.
  bool _paying = false;
  late final Timer _countdown;

  static const _background = Color(0xFF090B0E);
  static const _red = Color(0xFFD52B3E);
  static const _gold = Color(0xFFE5BD76);
  static const _green = Color(0xFF5BD68A);

  @override
  void initState() {
    super.initState();
    final injected = widget.controller;
    _controller = (injected ??
        GameController(launch: widget.launch, host: widget.host))
      ..addListener(_onTableChanged);
    _heard = _controller.snapshot;
    if (_heard case final snapshot?) _follow(snapshot, null);
    if (injected == null) _controller.connect();
    // Repaint the AFK countdown each second while the table is waiting on someone.
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_controller.snapshot?.turnDeadlineMs != null) _refresh();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    preloadCards(context);
  }

  @override
  void dispose() {
    _countdown.cancel();
    for (final timer in _motionTimers) {
      timer.cancel();
    }
    _controller.removeListener(_onTableChanged);
    _sounds.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _onTableChanged() {
    final snapshot = _controller.snapshot;
    if (snapshot != null && !identical(snapshot, _heard)) {
      _follow(snapshot, _heard);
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
      'dealer': 'DEALER',
      'you': 'YOU',
      'bet': 'Place your bet',
      'yourTurn': 'Your move',
      'waiting': 'Waiting for other players',
      'connect': 'Connecting to the table…',
      'reconnecting': 'Reconnecting… your hand is safe.',
      'finished': 'Hand complete',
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
      'away': 'AWAY',
      'suspended':
          'You were away, so your turns are being skipped. Your seat and chips are safe.',
      'resume': 'RESUME PLAYING',
      'everyone': 'Players',
      'kickedLeft': 'You left the table.',
      'back': 'BACK',
      'bust': 'BUST',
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
                  !_revealing &&
                  !_paying &&
                  _controller.kickedReason == null)
                Positioned.fill(child: _gameOverPopup(snapshot)),
            ],
          ),
        ),
      ),
    );
  }

  /// What is happening, whose clock is running, and the table's two buttons.
  Widget _header() {
    final snapshot =
        _controller.kickedReason == null ? _controller.snapshot : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              snapshot == null ? '' : _status(snapshot),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700),
            ),
          ),
          if (snapshot != null) _timer(snapshot),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: _text(_soundOn ? 'mute' : 'unmute'),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 40, height: 40),
                  style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => setState(() => _soundOn = !_soundOn),
                  icon: Icon(
                      _soundOn
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: _gold),
                ),
                IconButton(
                  tooltip: _text('leave'),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 40, height: 40),
                  style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => _controller.leave(),
                  icon:
                      const Icon(Icons.close_rounded, color: Color(0xFFADB4BA)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _status(GameSnapshot snapshot) => switch (snapshot.phase) {
        'COMPLETE' when _revealing => _text('dealerTurn'),
        _ when snapshot.gameOver => _text('gameOver'),
        _ when snapshot.self?.suspended ?? false => _text('away'),
        'BETTING' when _canBet(snapshot) => _text('bet'),
        'PLAYING' when snapshot.currentPlayerId == widget.launch.viewerId =>
          _text('yourTurn'),
        'BETTING' || 'PLAYING' => _text('waiting'),
        'DEALER' => _text('dealerTurn'),
        _ => _text('finished'),
      };

  Widget _timer(GameSnapshot snapshot) {
    final seconds = snapshot.gameOver ? null : _controller.secondsToDeadline;
    final total = _wait?.totalMs;
    if (seconds == null || total == null || total <= 0) {
      return const SizedBox.shrink();
    }
    final color = seconds <= 10 ? const Color(0xFFFF6B76) : _green;
    // Betting and continuing are timed for everyone at once, so only a turn has a name.
    final name = snapshot.players
            .where((player) => player.id == snapshot.currentPlayerId)
            .firstOrNull
            ?.name ??
        _text('everyone');
    return Container(
      key: const ValueKey('timer'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          Icon(Icons.timer_outlined, color: color, size: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 72),
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
          ),
          SizedBox(
            width: 34,
            child: LinearProgressIndicator(
              value: (seconds * 1000 / total).clamp(0.0, 1.0),
              color: color,
              backgroundColor: Colors.white12,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Text('${seconds}s',
              style: TextStyle(
                  color: color, fontSize: 14, fontWeight: FontWeight.w800)),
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
              _text('kickedLeft'),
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

  static const _seatSize = Size(204, 160);
  static const _selfHeight = 190.0;
  static const _deckHeight = 68.0;

  /// The table fills the space it gets. It is laid out on a canvas of that shape but never smaller than the seats
  /// need, then scaled to fit. Dealer at the top, this player at the bottom, and play goes anticlockwise: the players
  /// who act after you sit up the right side, the players who act before you come down the left.
  Widget _table(GameSnapshot snapshot) {
    return LayoutBuilder(builder: (context, constraints) {
      // On a very low screen the table scrolls instead of shrinking until it can't be read.
      final space =
          Size(constraints.maxWidth, math.max(constraints.maxHeight, 400));
      final tall = space.width < space.height;
      final scale = tall
          ? math.min(space.width / 460, space.height / 900)
          : math.min(space.width / 1000, space.height / 640);
      final canvas = space / scale;
      return SingleChildScrollView(
        child: SizedBox.fromSize(
          size: space,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(
                size: canvas, child: _layOut(snapshot, canvas, tall)),
          ),
        ),
      );
    });
  }

  Widget _layOut(GameSnapshot snapshot, Size canvas, bool tall) {
    final table = Rect.fromLTRB(24, TableFelt.endBay + 12, canvas.width - 24,
        canvas.height - TableFelt.endBay - 12);
    final center = canvas.width / 2;
    final players = snapshot.players;
    final selfIndex = math.max(
        0, players.indexWhere((player) => player.id == widget.launch.viewerId));
    final others = [
      for (var offset = 1; offset < players.length; offset++)
        players[(selfIndex + offset) % players.length]
    ];
    // Top to bottom on each side.
    final afterYou = others.length ~/ 2;
    final right = others.sublist(0, afterYou).reversed.toList();
    final left = others.sublist(afterYou);
    List<double> rows(int count) => switch (count) {
          0 => const [],
          1 => [canvas.height * (tall ? 0.38 : 0.45)],
          _ => [
              canvas.height * (tall ? 0.29 : 0.32),
              canvas.height * (tall ? 0.49 : 0.65)
            ],
        };
    final leftRows = rows(left.length);
    final rightRows = rows(right.length);
    final selfTop = canvas.height - _selfHeight - 24;
    final choosing = _canBet(snapshot);

    // In the middle, clear of the cards: between or below the side seats on a tall table.
    _potSpot = Offset(
        center,
        canvas.height *
            (!tall
                ? 0.42
                : left.length > 1
                    ? 0.39
                    : 0.52));
    _potSpotWhileBetting = tall ? _potSpot : Offset(center, 200);
    final potAt = choosing ? _potSpotWhileBetting : _potSpot;
    _dealerSpot = Offset(center, 95);
    _pickerSpot = Offset(center, canvas.height - 300);
    _deckSpot = Offset(center + 162, 118);
    for (final (side, rows, onLeft) in [
      (left, leftRows, true),
      (right, rightRows, false)
    ]) {
      for (final (index, player) in side.indexed) {
        double x(double fromEdge) =>
            onLeft ? fromEdge : canvas.width - fromEdge;
        _pileSpots[player.id] = Offset(x(48), rows[index] + 50);
      }
    }
    if (players.isNotEmpty) {
      final you = players[selfIndex].id;
      _pileSpots[you] = Offset(center + 165, table.bottom - 55);
    }

    return Stack(
      key: _canvasKey,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
              painter:
                  TableFelt(table: table, left: leftRows, right: rightRows)),
        ),
        Positioned(
          left: _deckSpot.dx - 24,
          top: _deckSpot.dy - _deckHeight / 2,
          child: CardDeck(height: _deckHeight, shuffles: _shuffles),
        ),
        Positioned(
          left: center - 130,
          top: 20,
          width: 260,
          height: 150,
          child: _dealerSeat(snapshot),
        ),
        for (final (index, player) in left.indexed)
          Positioned(
            key: ValueKey('seat-${player.id}'),
            left: 14,
            top: leftRows[index] - _seatSize.height / 2,
            width: _seatSize.width,
            height: _seatSize.height,
            child: _sideSeat(snapshot, player, onLeft: true),
          ),
        for (final (index, player) in right.indexed)
          Positioned(
            key: ValueKey('seat-${player.id}'),
            right: 14,
            top: rightRows[index] - _seatSize.height / 2,
            width: _seatSize.width,
            height: _seatSize.height,
            child: _sideSeat(snapshot, player, onLeft: false),
          ),
        if (players.isNotEmpty) ...[
          Positioned(
            key: ValueKey('seat-${players[selfIndex].id}'),
            left: center - 105,
            top: selfTop,
            width: 210,
            height: _selfHeight,
            child: _selfSeat(snapshot, players[selfIndex]),
          ),
          // Your pile, at your right hand.
          Positioned(
            key: const ValueKey('your-chips'),
            left: center + 112,
            top: table.bottom - 112,
            width: math.min(170, table.right - center - 124),
            height: 100,
            child: _yourPile(snapshot, players[selfIndex]),
          ),
          if (!choosing)
            Positioned(
              // On a wide table your bet lies left of your cards, so the buttons can sit low, right above them.
              left: tall ? center - 60 : center - 225,
              top: tall ? selfTop - 56 : selfTop + 80,
              width: 120,
              height: 52,
              child: _wager(players[selfIndex]),
            ),
        ],
        AnimatedPositioned(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOutCubic,
          left: potAt.dx - 90,
          top: potAt.dy - 28,
          width: 180,
          height: 56,
          child: _pot(snapshot),
        ),
        // Below the pot: betting, or the choices of the moment.
        Positioned(
          left: tall ? 34 : center - 260,
          right: tall ? 34 : center - 260,
          top: tall ? canvas.height * 0.49 + _seatSize.height / 2 + 2 : 232,
          // No cards are dealt while you bet, so the picker can use their space, down to your pile.
          bottom: choosing ? 162 : canvas.height - selfTop + (tall ? 60 : 8),
          child: Align(
            alignment: tall ? Alignment.center : Alignment.bottomCenter,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: tall ? 400 : 520),
                  child: _controls(snapshot)),
            ),
          ),
        ),
        for (final flight in _flights)
          FlightView(
            key: ObjectKey(flight),
            flight: flight,
            onEnd: () {
              if (!_flights.remove(flight)) return;
              flight.onArrived?.call();
              _refresh();
            },
          ),
      ],
    );
  }

  /// This player still has to bet, and can.
  bool _canBet(GameSnapshot snapshot) {
    final self = snapshot.self;
    return snapshot.phase == 'BETTING' &&
        self != null &&
        !self.betPlaced &&
        !self.suspended &&
        self.out == null &&
        self.chips >= 10;
  }

  int _wagered(GameSnapshot snapshot, PlayerView player) =>
      snapshot.phase == 'COMPLETE'
          ? 0
          : player.hands.fold(0, (sum, hand) => sum + hand.wager);

  /// Takes in [snapshot], moving cards and chips from where they were in [before]. Nothing moves on joining.
  void _follow(GameSnapshot snapshot, GameSnapshot? before) {
    final deadline = snapshot.turnDeadlineMs;
    if (deadline == null) {
      _wait = null;
    } else if (deadline != _wait?.deadlineMs) {
      _wait = (deadlineMs: deadline, totalMs: deadline - snapshot.serverTimeMs);
    }
    final still = WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (before == null || still) {
      _moveChips(snapshot);
      return;
    }
    final settles = snapshot.phase == 'COMPLETE' && before.phase != 'COMPLETE';
    // Others pressing Continue must not cut the payout short; anything else moves the game on.
    if ((_revealing || _paying) &&
        snapshot.phase == 'COMPLETE' &&
        before.phase == 'COMPLETE') {
      return;
    }
    if (_revealing || _paying) _finishMotion(before);

    final hadCards = _hasCards(before);
    if (hadCards && !_hasCards(snapshot)) _gatherCards();
    final bets = {
      for (final MapEntry(:key, :value) in _chips.entries) key: {...value.felt}
    };
    settles ? _moveChipsBeforePayout(snapshot) : _moveChips(snapshot);
    for (final player in snapshot.players) {
      _flyBet(player.id, bets[player.id] ?? const {},
          choosing: _canBet(snapshot));
    }

    final lastLands = _dealNewCards(snapshot, before, settles: settles);
    if (settles || (!hadCards && _hasCards(snapshot))) {
      _revealing = true;
      _dealing = !hadCards;
      _after(lastLands, () {
        _revealing = _dealing = false;
        if (settles) _payOut(snapshot);
      });
    }
  }

  bool _hasCards(GameSnapshot snapshot) =>
      snapshot.dealer.cards.isNotEmpty ||
      snapshot.players
          .any((player) => player.hands.any((hand) => hand.cards.isNotEmpty));

  void _after(int milliseconds, VoidCallback then) {
    _motionTimers.add(Timer(Duration(milliseconds: milliseconds), () {
      if (mounted) setState(then);
    }));
  }

  /// Puts everything still on its way where it was going.
  void _finishMotion(GameSnapshot current) {
    for (final timer in _motionTimers) {
      timer.cancel();
    }
    _motionTimers.clear();
    _flights.clear();
    _feltShown.clear();
    _moveChips(current);
    _revealing = _dealing = _paying = false;
  }

  void _moveChips(GameSnapshot snapshot) {
    for (final player in snapshot.players) {
      _setChips(player, player.chips, _wagered(snapshot, player));
    }
  }

  void _setChips(PlayerView player, int balance, int wagered) {
    final placed = player.betChips;
    // Doubling or splitting puts down the same chips again.
    final bet = placed == null || worth(placed) == 0
        ? null
        : placed.map((value, count) =>
            MapEntry(value, count * (wagered ~/ worth(placed))));
    final chips = _chips[player.id];
    chips == null
        ? _chips[player.id] = PlayerChips(balance, wagered, bet: bet)
        : chips.update(balance, wagered, bet: bet);
  }

  /// What the player bet on the finished hand, and what of it (and won on top) comes back to them.
  ({int bet, int returned}) _payout(PlayerView player) {
    final bet = player.hands.fold(0, (sum, hand) => sum + hand.wager);
    return (bet: bet, returned: bet == 0 ? 0 : bet + player.roundNet);
  }

  /// The snapshot of a finished hand is already paid out. Until the cards are shown, the bets stay on the felt.
  void _moveChipsBeforePayout(GameSnapshot snapshot) {
    for (final player in snapshot.players) {
      final (:bet, :returned) = _payout(player);
      _setChips(player, player.chips - returned, bet);
    }
  }

  void _flyBet(String playerId, Chips before, {required bool choosing}) {
    final felt = _chips[playerId]!.felt;
    final added = worth(felt) - worth(before);
    final from = playerId == widget.launch.viewerId && before.isEmpty
        ? _pickerSpot
        : _pileSpots[playerId];
    if (added <= 0 || from == null) return;
    _feltShown[playerId] = before;
    final moved = minusChips(felt, before);
    _flights.add(TableFlight(
      from: from,
      to: choosing ? _potSpotWhileBetting : _potSpot,
      flyMs: 400,
      build: (_) => ChipStacks(chips: moved, chipSize: 24),
      onArrived: () => _feltShown.remove(playerId),
    ));
  }

  /// The pot goes straight to the winners, with the dealer taking what was lost.
  void _payOut(GameSnapshot snapshot) {
    const flyMs = 750;
    void share(Offset to, Chips chips) => _flights.add(TableFlight(
          from: _potSpot,
          to: to,
          flyMs: flyMs,
          toScale: 0.8,
          build: (_) => ChipStacks(chips: chips, chipSize: 30),
        ));
    var lost = <int, int>{};
    for (final player in snapshot.players) {
      final (:bet, :returned) = _payout(player);
      final pile = _pileSpots[player.id];
      if (bet == 0 || pile == null) continue;
      _feltShown[player.id] = const {};
      // Their own chips come back, with the winnings on top.
      final back = takeChips(_chips[player.id]!.felt, math.min(bet, returned));
      if (returned > 0) {
        share(
            pile, plusChips(back.taken, chipsFor(math.max(0, returned - bet))));
      }
      lost = plusChips(lost, back.left);
    }
    if (lost.isNotEmpty) share(_dealerSpot, lost);
    _paying = true;
    if (_soundOn) _sounds.play({SoundCue.chips});
    _after(flyMs, () => _finishMotion(snapshot));
  }

  static String _cardId(String owner, int hand, int index, CardView? card) =>
      '$owner/$hand/$index/${card == null ? 'back' : '${card.rank}${card.suit}'}';

  /// Times the cards that were not on the table before, and returns when the last one lies still.
  int _dealNewCards(GameSnapshot snapshot, GameSnapshot before,
      {required bool settles}) {
    const stepMs = 130, dealerStepMs = 600;
    final deal = !_hasCards(before) && _hasCards(snapshot);
    // One card each, then the dealer, then the second cards.
    final seats = snapshot.players
        .where((player) => player.hands.any((hand) => hand.cards.isNotEmpty))
        .toList();
    int dealtAt(int seat, int index) =>
        300 + (index * (seats.length + 1) + seat) * stepMs;
    var lands = 0;
    void leaves(String id, int at) {
      _cardDelays[id] = at;
      lands = math.max(lands, at + cardFlightMs);
    }

    for (final (seat, player) in seats.indexed) {
      final old = [
        for (final held in before.players)
          if (held.id == player.id)
            for (final hand in held.hands)
              for (final card in hand.cards) '${card.rank}${card.suit}'
      ];
      var drawn = 0;
      for (final (handIndex, hand) in player.hands.indexed) {
        for (final (index, card) in hand.cards.indexed) {
          if (old.remove('${card.rank}${card.suit}')) continue;
          leaves(_cardId(player.id, handIndex, index, card),
              deal ? dealtAt(seat, index) : drawn++ * 180);
        }
      }
    }
    final dealer = snapshot.dealer;
    final held = before.dealer.cards.length;
    for (var index = held; index < dealer.cards.length; index++) {
      leaves(
          _cardId('dealer', 0, index, dealer.cards[index]),
          deal && index < 2
              ? dealtAt(seats.length, index)
              : lands + (dealerStepMs - cardFlightMs));
    }
    if (deal && dealer.holeCardHidden) {
      leaves(_cardId('dealer', 0, 1, null), dealtAt(seats.length, 1));
    }
    // A moment to read the result before the pot moves.
    return settles ? lands + 250 : lands;
  }

  void _gatherCards() {
    final canvas = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    var count = 0;
    for (final key in _cardKeys.values) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      final card = key.currentWidget;
      if (canvas == null || box == null || card is! DealtCard) continue;
      Offset at(Offset local) => canvas.globalToLocal(box.localToGlobal(local));
      final top = at(box.size.topCenter(Offset.zero));
      final bottom = at(box.size.bottomCenter(Offset.zero));
      _flights.add(TableFlight.gather(
        card: card.card,
        height: bottom.dy - top.dy,
        from: (top + bottom) / 2,
        to: _deckSpot,
        deckHeight: _deckHeight,
        delayMs: count++ * 35,
      ));
    }
    _cardKeys.clear();
    _cardDelays.clear();
    if (count > 0) {
      _after(cardFlightMs + count * 35, () => _shuffles++);
    }
  }

  int _betAmount(PlayerView player) => _betByChips
      ? worth(_chips[player.id]!.picked)
      : math.min(_wheelBet, maxBet(player.chips));

  /// How much of the pot is this player's.
  Widget _wager(PlayerView player) {
    final wager = worth(_chips[player.id]!.felt);
    return Center(
      key: ValueKey('wager-${player.id}'),
      child: wager == 0 ? null : Text('BET $wager', style: _amountStyle),
    );
  }

  /// Everyone's bets, together in the middle until the hand is won.
  Widget _pot(GameSnapshot snapshot) {
    final pot = <int, int>{};
    for (final player in snapshot.players) {
      (_feltShown[player.id] ?? _chips[player.id]!.felt)
          .forEach((value, count) => pot[value] = (pot[value] ?? 0) + count);
    }
    return Row(
      key: const ValueKey('pot'),
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        if (pot.isNotEmpty) ...[
          Flexible(child: ChipStacks(chips: pot, chipSize: 30)),
          Text('${worth(pot)}', style: _amountStyle.copyWith(fontSize: 16)),
        ],
      ],
    );
  }

  static const _amountStyle =
      TextStyle(color: _gold, fontSize: 13, fontWeight: FontWeight.w800);

  Widget _dealerSeat(GameSnapshot snapshot) {
    final dealer = snapshot.dealer;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            Text(_text('dealer'),
                style: TextStyle(
                    color: snapshot.phase == 'DEALER' ? _gold : Colors.white70,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    fontSize: 12)),
            if (dealer.cards.isNotEmpty && !_dealing)
              dealer.holeCardHidden || dealer.total == null || _revealing
                  // Only the up-card is known: show its value and that one card is still hidden.
                  ? _scoreBadge(_visibleTotal(dealer.cards.sublist(0, 1)).$1,
                      _visibleTotal(dealer.cards.sublist(0, 1)).$2,
                      hidden: true)
                  : _scoreBadge(dealer.total!, dealer.soft == true),
          ],
        ),
        const SizedBox(height: 8),
        if (dealer.cards.isNotEmpty)
          _cardRow('dealer', 0, dealer.cards,
              hiddenCard: dealer.holeCardHidden, cardHeight: 112),
      ],
    );
  }

  Widget _avatar(GameSnapshot snapshot, PlayerView player, double size) {
    final isCurrent = player.id == snapshot.currentPlayerId;
    return Opacity(
      opacity: player.suspended || player.out != null ? 0.45 : 1,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
              color: isCurrent ? _gold : Colors.white38,
              width: isCurrent ? 2.5 : 1),
          boxShadow: isCurrent
              ? [BoxShadow(color: _gold.withValues(alpha: 0.6), blurRadius: 12)]
              : null,
        ),
        child:
            ClipOval(child: widget.host.buildAvatar(context, player.id, null)),
      ),
    );
  }

  /// Another player: avatar, name and chips at the table's edge, their cards and bet in front of them.
  Widget _sideSeat(GameSnapshot snapshot, PlayerView player,
      {required bool onLeft}) {
    final identity = SizedBox(
      width: 68,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _avatar(snapshot, player, 42),
          const SizedBox(height: 3),
          Text(player.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
          Text(
              switch (player.out) {
                'busted' => _text('outBusted'),
                'left' => _text('outLeft'),
                _ when player.suspended => _text('away'),
                _ when _controller.offlinePlayerIds.contains(player.id) =>
                  _text('offline'),
                // What lies there now: winnings count once they arrive.
                _ => '${worth(_chips[player.id]!.seat)}',
              },
              style: _amountStyle.copyWith(fontSize: 12)),
          const SizedBox(height: 2),
          SizedBox(
            height: 26,
            child: ChipStacks(chips: _chips[player.id]!.seat, chipSize: 16),
          ),
        ],
      ),
    );
    final play = Expanded(
      child: Column(
        children: [
          Expanded(
            child: player.hands.every((hand) => hand.cards.isEmpty)
                ? Center(
                    child: Text(
                        player.betPlaced || player.ready ? _text('ready') : '',
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 12)))
                : _hands(snapshot, player, cardHeight: 84),
          ),
          SizedBox(height: 22, child: _wager(player)),
        ],
      ),
    );
    return Row(
      spacing: 6,
      children: onLeft ? [identity, play] : [play, identity],
    );
  }

  /// You: cards straight on the table, with your name under them.
  Widget _selfSeat(GameSnapshot snapshot, PlayerView player) {
    return Column(
      children: [
        Expanded(child: _hands(snapshot, player, cardHeight: 122)),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            _avatar(snapshot, player, 24),
            Flexible(
              child: Text('${player.name} · ${_text('you')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _yourPile(GameSnapshot snapshot, PlayerView player) {
    final chips = _chips[player.id]!;
    // The bet on the wheel is already taken out of the pile, like chips picked by hand.
    final rolling = _canBet(snapshot) && !_betByChips;
    final bet = rolling ? _betAmount(player) : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: ChipStacks(
              chips: rolling ? takeChips(chips.seat, bet).left : chips.seat,
              chipSize: 32),
        ),
        const SizedBox(height: 4),
        Text('${worth(chips.seat) - bet}',
            style: _amountStyle.copyWith(fontSize: 16)),
      ],
    );
  }

  /// Every hand stays in view: after a split they shrink together when there is too little room.
  Widget _hands(GameSnapshot snapshot, PlayerView player,
      {required double cardHeight}) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomCenter,
      child: Row(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (index, hand) in player.hands.indexed)
            if (hand.cards.isNotEmpty)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hand.result != null && !_revealing)
                    Text(
                      // The server sends stable English result codes; map them to display text.
                      _text('result.${hand.result}'),
                      style: TextStyle(
                          color: switch (hand.result) {
                            'Win' || 'Blackjack' => _green,
                            'Push' => Colors.white70,
                            _ => const Color(0xFFFF8790),
                          },
                          fontSize: 12,
                          fontWeight: FontWeight.w800),
                    ),
                  // Takes its room from the start, so the cards are dealt to where they stay.
                  Opacity(
                    opacity: _dealing ? 0 : 1,
                    child: _scoreBadge(hand.total, hand.soft),
                  ),
                  const SizedBox(height: 4),
                  // With several hands, the one being played stands out.
                  Opacity(
                    opacity: player.hands.length > 1 &&
                            player.id == snapshot.currentPlayerId &&
                            snapshot.currentHandIndex != index
                        ? 0.5
                        : 1,
                    child: _cardRow(player.id, index, hand.cards,
                        cardHeight: cardHeight, overlap: true),
                  ),
                ],
              ),
        ],
      ),
    );
  }

  /// What this player can do right now, straight on the felt.
  Widget _controls(GameSnapshot snapshot) {
    final self = snapshot.self;
    // The game-over popup covers the table and holds all the choices.
    if (snapshot.gameOver || _revealing) return const SizedBox.shrink();

    if (self != null && self.suspended) {
      return _panel(
        child: Column(
          children: [
            Text(_text('suspended'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    height: 1.4)),
            const SizedBox(height: 14),
            _wideButton(_text('resume'), _controller.resume),
          ],
        ),
      );
    }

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

    if (snapshot.phase == 'BETTING' && self != null && !self.betPlaced) {
      if (self.chips < 10) {
        return snapshot.practiceMode
            ? _practiceRoundPanel(self, canContinue: false)
            : _panel();
      }
      final chips = _chips[self.id]!;
      final amount = _betAmount(self);
      final bet =
          _betByChips ? chips.picked : takeChips(chips.seat, amount).taken;
      return _panel(
        child: BetPicker(
          chips: chips,
          balance: self.chips,
          amount: amount,
          preview: bet,
          byChips: _betByChips,
          onMode: (byChips) => setState(() {
            _betByChips = byChips;
            chips.clearPicked();
          }),
          onRoll: (value) => setState(() => _wheelBet = value),
          onChipsMoved: _refresh,
          onPlace: () => _controller.placeBet(amount, bet),
        ),
      );
    }

    if (snapshot.phase == 'PLAYING' && snapshot.legalActions.isNotEmpty) {
      return _panel(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 9,
          runSpacing: 8,
          children: [
            for (final action in snapshot.legalActions) _actionButton(action),
          ],
        ),
      );
    }

    if (snapshot.phase == 'COMPLETE' && snapshot.practiceMode) {
      final active = snapshot.players
          .where((player) => player.out == null && !player.suspended);
      final readyCount = active.where((player) => player.ready).length;
      return _practiceRoundPanel(
        self,
        canContinue: (self?.chips ?? 0) >= 10,
        waiting: (self?.ready ?? false)
            ? '${_text('readyWaiting')} $readyCount/${active.length}'
            : null,
      );
    }

    if (snapshot.phase != 'COMPLETE') return _panel();
    return _panel(child: _handResult(self, _text('finished')));
  }

  /// This hand's result, not the running total since the game started.
  Widget _handResult(PlayerView? self, String label) {
    final net = self?.roundNet ?? 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(label,
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w700)),
        Text(net >= 0 ? '+$net' : '$net',
            style: TextStyle(
                color: net >= 0 ? _green : const Color(0xFFFF8790),
                fontSize: 20,
                fontWeight: FontWeight.w800)),
      ],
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
    return _panel(
      child: Column(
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
          if (primaryLabel != null) ...[
            _wideButton(primaryLabel, onPrimary),
            const SizedBox(height: 8),
          ],
          _wideButton(_text('leaveLobby'), _controller.leave,
              color: primaryLabel != null ? const Color(0xFF273139) : _red),
        ],
      ),
    );
  }

  Widget _practiceRoundPanel(PlayerView? self,
      {required bool canContinue, String? waiting}) {
    return _panel(
      child: Column(
        children: [
          _handResult(self, _text(canContinue ? 'finished' : 'broke')),
          const SizedBox(height: 10),
          _wideButton(
              waiting ?? _text(canContinue ? 'continue' : 'restart'),
              waiting != null
                  ? null
                  : canContinue
                      ? _controller.continuePractice
                      : _controller.restartPractice),
        ],
      ),
    );
  }

  Widget _wideButton(String label, VoidCallback? onPressed,
          {Color color = _red}) =>
      SizedBox(
        width: 300,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.black45,
            disabledForegroundColor: Colors.white60,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(label,
              style: const TextStyle(
                  fontWeight: FontWeight.w800, letterSpacing: 1)),
        ),
      );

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

  /// Controls, under the last error if there is one.
  Widget _panel({Widget? child}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_controller.errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_controller.errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFF9A9F), fontSize: 12)),
          ),
        if (child != null) child,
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

  Widget _cardRow(String owner, int hand, List<CardView> cards,
      {required double cardHeight,
      bool hiddenCard = false,
      bool overlap = false}) {
    final allCards = <Widget>[
      for (final (index, card) in [...cards, if (hiddenCard) null].indexed)
        _dealtCard(owner, hand, index, card, cardHeight),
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

  Widget _dealtCard(
      String owner, int hand, int index, CardView? card, double height) {
    final id = _cardId(owner, hand, index, card);
    return DealtCard(
      key: _cardKeys.putIfAbsent(id, GlobalKey.new),
      card: card,
      height: height,
      canvas: _canvasKey,
      deck: (center: _deckSpot, height: _deckHeight),
      delayMs: _cardDelays[id],
      // The dealer's second card was already there, face down.
      flipOnly: _cardKeys.containsKey(_cardId(owner, hand, index, null)) &&
          card != null,
    );
  }

  Widget _disclaimer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      child: Text(_text('disclaimer'),
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Color(0xFFB99A9E), fontSize: 10, height: 1.3)),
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
          colors: [Color(0xFF3A1622), Color(0xFF24121B), Color(0xFF150C12)],
          stops: [0, 0.44, 1],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}
