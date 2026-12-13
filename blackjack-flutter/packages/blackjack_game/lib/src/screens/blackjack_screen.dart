// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:playing_cards/playing_cards.dart' as playing_cards;

import '../host/game_host.dart';
import '../models/card_view.dart';
import '../models/game_launch_config.dart';
import '../models/game_snapshot.dart';
import '../state/game_controller.dart';

class BlackjackScreen extends StatefulWidget {
  const BlackjackScreen({
    super.key,
    required this.launch,
    required this.host,
  });

  final GameLaunchConfig launch;
  final GameHost host;

  @override
  State<BlackjackScreen> createState() => _BlackjackScreenState();
}

class _BlackjackScreenState extends State<BlackjackScreen> {
  late final GameController _controller;
  bool _arabic = false;
  int _selectedBet = 100;
  bool _spectating = false;

  static const _background = Color(0xFF090B0E);
  static const _surface = Color(0xFF11161B);
  static const _felt = Color(0xFF123D35);
  static const _red = Color(0xFFD52B3E);
  static const _gold = Color(0xFFE5BD76);

  @override
  void initState() {
    super.initState();
    _controller = GameController(launch: widget.launch, host: widget.host)
      ..addListener(_refresh);
    _controller.connect();
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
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
      'spectate': 'WATCH AS SPECTATOR',
      'spectating': 'You are out of chips and watching the rest of the game.',
      'leaveLobby': 'LEAVE LOBBY',
      'readyWaiting': 'READY · WAITING FOR PLAYERS',
      'ready': 'Ready',
    };
    const arabic = {
      'table': 'طاولة البلاك جاك',
      'practice': 'جولة تدريبية',
      'dealer': 'الموزّع',
      'you': 'أنت',
      'chips': 'رقائق تدريبية',
      'bet': 'اختر رهانك',
      'placeBet': 'تأكيد الرهان',
      'yourTurn': 'دورك الآن',
      'waiting': 'في انتظار بقية اللاعبين',
      'connect': 'جارٍ الاتصال بالطاولة…',
      'reconnecting': 'جارٍ إعادة الاتصال… يدك محفوظة.',
      'finished': 'انتهت الجولة',
      'continue': 'متابعة',
      'restart': 'إعادة اللعب',
      'broke': 'لا توجد رقائق كافية للرهان',
      'hit': 'اسحب',
      'stand': 'توقف',
      'double': 'ضاعف',
      'split': 'اقسم',
      'leave': 'مغادرة الطاولة',
      'retry': 'أعد المحاولة',
      'disclaimer':
          'البطحة لا تشجّع على القمار. الرقائق المربوحة داخل اللعبة فقط ولا قيمة مالية حقيقية لها.',
      'dealerTurn': 'دور الموزّع',
      'error': 'اتصال الطاولة',
      'round': 'طاولة تدريبية',
      'bustedOut': 'نفدت رقائقك. شاهد بقية اللعبة أو غادر الغرفة.',
      'gameOver': 'انتهت اللعبة',
      'outBusted': 'خارج',
      'outLeft': 'غادر',
      'winnerIs': 'الفائز هو',
      'winnerYou': 'أنت!',
      'theDealer': 'الموزّع',
      'restartGame': 'إعادة اللعب',
      'readyUp': 'جاهز',
      'leaveTable': 'مغادرة الطاولة',
      'spectate': 'المشاهدة كمتفرج',
      'spectating': 'نفدت رقائقك وأنت تشاهد بقية اللعبة.',
      'leaveLobby': 'مغادرة الغرفة',
      'readyWaiting': 'جاهز · في انتظار اللاعبين',
      'ready': 'جاهز',
    };
    return (_arabic ? arabic : english)[key] ?? key;
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _controller.snapshot;
    return Directionality(
      textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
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
                    child: snapshot == null
                        ? _connectionState()
                        : _table(snapshot),
                  ),
                  _disclaimer(),
                ],
              ),
              if (snapshot != null && snapshot.gameOver)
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
          TextButton(
            onPressed: () => setState(() => _arabic = !_arabic),
            style: TextButton.styleFrom(foregroundColor: _gold),
            child: Text(_arabic ? 'EN' : 'عربي'),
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
              FilledButton(
                onPressed: _controller.connect,
                style: FilledButton.styleFrom(backgroundColor: _red),
                child: Text(_text('retry')),
              ),
            ],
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
                _dealerArea(snapshot),
                const SizedBox(height: 15),
                _playersArea(snapshot),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: _gold.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: const TextStyle(
            color: _gold,
            fontWeight: FontWeight.w700,
            fontSize: 11,
            letterSpacing: 1),
      ),
    );
  }

  Widget _dealerArea(GameSnapshot snapshot) {
    final dealer = snapshot.dealer;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 208),
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF16483E), _felt, Color(0xFF0D302A)],
        ),
        borderRadius: BorderRadius.circular(26),
        border:
            Border.all(color: const Color(0xFF538F73).withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 28,
              offset: const Offset(0, 14)),
        ],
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
              if (!dealer.holeCardHidden && dealer.total != null) ...[
                const SizedBox(width: 10),
                _totalBadge(dealer.total!, dealer.soft == true),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _cardRow(dealer.cards,
              hiddenCard: dealer.holeCardHidden, cardHeight: 112),
          const SizedBox(height: 3),
          Text(
            dealer.holeCardHidden ? '•   •   •' : '',
            style: const TextStyle(
                color: Colors.white38, letterSpacing: 8, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _playersArea(GameSnapshot snapshot) {
    return SizedBox(
      height: 177,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: snapshot.players.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final player = snapshot.players[index];
          final isSelf = player.id == widget.launch.viewerId;
          final isCurrent = player.id == snapshot.currentPlayerId;
          return Container(
            width: 236,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _surface.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isCurrent
                    ? _gold.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.08),
                width: isCurrent ? 1.4 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 26,
                      child: ClipOval(
                          child: widget.host
                              .buildAvatar(context, player.id, null)),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        isSelf
                            ? '${player.name} · ${_text('you')}'
                            : player.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color:
                                isSelf ? Colors.white : const Color(0xFFC3C8CC),
                            fontSize: 11,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                        switch (player.out) {
                          'busted' => _text('outBusted'),
                          'left' => _text('outLeft'),
                          _ => '${player.chips}',
                        },
                        style: const TextStyle(
                            color: _gold,
                            fontWeight: FontWeight.w700,
                            fontSize: 11)),
                  ],
                ),
                const SizedBox(height: 9),
                Expanded(
                  child: player.hands.isEmpty
                      ? Center(
                          child: Text(
                            player.betPlaced || player.ready
                                ? _text('ready')
                                : '…',
                            style: const TextStyle(
                                color: Colors.white38, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: player.hands.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 7),
                          itemBuilder: (context, handIndex) {
                            final hand = player.hands[handIndex];
                            return Container(
                              padding: const EdgeInsets.fromLTRB(7, 5, 7, 4),
                              decoration: BoxDecoration(
                                color: isSelf &&
                                        snapshot.currentHandIndex ==
                                            handIndex &&
                                        isCurrent
                                    ? const Color(0xFF263A33)
                                    : const Color(0xFF171D22),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Text('BET ${hand.wager}',
                                      style: const TextStyle(
                                          color: _gold,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  _cardRow(hand.cards,
                                      cardHeight: 68, overlap: true),
                                  Text(
                                    hand.result ??
                                        (hand.cards.isEmpty
                                            ? '—'
                                            : '${hand.total}${hand.soft ? ' soft' : ''}'),
                                    style: TextStyle(
                                        color: hand.result == 'Win' ||
                                                hand.result == 'Blackjack'
                                            ? const Color(0xFF8DD3AA)
                                            : Colors.white70,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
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
              (self?.netPoints ?? 0) >= 0
                  ? '+${self?.netPoints ?? 0}'
                  : '${self?.netPoints ?? 0}',
              style: TextStyle(
                color: (self?.netPoints ?? 0) >= 0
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
    final netPoints = self?.netPoints ?? 0;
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

  Widget _totalBadge(int total, bool soft) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(20)),
      child: Text('$total${soft ? ' soft' : ''}',
          style: const TextStyle(
              color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
    );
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
                    ? Transform.translate(
                        offset: Offset(-20.0 * index, 0),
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
