import 'card_view.dart';

class HandView {
  const HandView({
    required this.cards,
    required this.total,
    required this.soft,
    required this.wager,
    required this.stood,
    required this.doubled,
    required this.split,
    this.result,
  });

  final List<CardView> cards;
  final int total;
  final bool soft;
  final int wager;
  final bool stood;
  final bool doubled;
  final bool split;
  final String? result;

  factory HandView.fromJson(Map<String, Object?> json) => HandView(
        cards: _objects(json['cards'])
            .map(CardView.fromJson)
            .toList(growable: false),
        total: _int(json['total']),
        soft: _bool(json['soft']),
        wager: _int(json['wager']),
        stood: _bool(json['stood']),
        doubled: _bool(json['doubled']),
        split: _bool(json['split']),
        result: json['result'] as String?,
      );
}

class PlayerView {
  const PlayerView({
    required this.id,
    required this.name,
    required this.hands,
    required this.chips,
    required this.betPlaced,
    required this.netPoints,
    this.roundNet = 0,
    this.ready = false,
    this.out,
    this.suspended = false,
    this.betChips,
  });

  final String id;
  final String name;
  final List<HandView> hands;
  final int chips;
  final bool betPlaced;
  final int netPoints;

  /// Chips won or lost in the current hand only (netPoints covers the whole game).
  final int roundNet;
  final bool ready;

  /// 'busted' or 'left' once the player is out of a multiplayer game.
  final String? out;

  /// Went idle: keeps the seat and chips, but is skipped until they rejoin.
  final bool suspended;

  /// The chips this player put down for their bet, as {value: count}. Doubles and splits are not included.
  final Map<int, int>? betChips;

  factory PlayerView.fromJson(Map<String, Object?> json) => PlayerView(
        id: _string(json['id']),
        name: _string(json['name']),
        hands: _objects(json['hands'])
            .map(HandView.fromJson)
            .toList(growable: false),
        chips: _int(json['chips']),
        betPlaced: _bool(json['betPlaced']),
        netPoints: _int(json['netPoints']),
        roundNet: json['roundNet'] == null
            ? _int(json['netPoints'])
            : _int(json['roundNet']),
        ready: json['ready'] == true,
        out: json['out'] as String?,
        suspended: json['suspended'] == true,
        betChips: json['betChips'] == null
            ? null
            : {
                for (final MapEntry(:key, :value)
                    in _object(json['betChips']).entries)
                  int.parse(key): _int(value)
              },
      );
}

class DealerView {
  const DealerView({
    required this.cards,
    required this.holeCardHidden,
    this.total,
    this.soft,
  });

  final List<CardView> cards;
  final bool holeCardHidden;
  final int? total;
  final bool? soft;

  factory DealerView.fromJson(Map<String, Object?> json) => DealerView(
        cards: _objects(json['cards'])
            .map(CardView.fromJson)
            .toList(growable: false),
        holeCardHidden: _bool(json['holeCardHidden']),
        total: json['total'] == null ? null : _int(json['total']),
        soft: json['soft'] == null ? null : _bool(json['soft']),
      );
}

class GameSnapshot {
  const GameSnapshot({
    required this.gameId,
    required this.matchId,
    required this.practiceMode,
    required this.revision,
    required this.phase,
    required this.serverTimeMs,
    required this.players,
    required this.dealer,
    required this.selfPlayerId,
    required this.legalActions,
    this.currentPlayerId,
    this.currentHandIndex,
    this.outcome,
    this.gameOver = false,
    this.winnerId,
    this.ownerId,
    this.turnDeadlineMs,
    this.offlinePlayerIds = const [],
  });

  final String gameId;
  final int matchId;
  final bool practiceMode;
  final int revision;
  final String phase;
  final int serverTimeMs;
  final List<PlayerView> players;
  final DealerView dealer;
  final String selfPlayerId;
  final List<String> legalActions;
  final String? currentPlayerId;
  final int? currentHandIndex;
  final String? outcome;
  final bool gameOver;
  final String? winnerId;

  /// The lobby owner, for games started from a lobby; null otherwise.
  final String? ownerId;

  /// Server epoch ms when the players the table is waiting on time out for inactivity.
  final int? turnDeadlineMs;

  /// Players whose connection dropped, as of joining (later changes arrive as presence events).
  final List<String> offlinePlayerIds;

  PlayerView? get self =>
      players.where((player) => player.id == selfPlayerId).firstOrNull;

  factory GameSnapshot.fromJson(Map<String, Object?> json) {
    if (json['protocolVersion'] != 1) {
      throw const FormatException(
          'This game server uses an incompatible protocol');
    }
    const phases = {'BETTING', 'PLAYING', 'DEALER', 'COMPLETE'};
    if (json['phase'] is! String || !phases.contains(json['phase'])) {
      throw const FormatException('Snapshot phase is invalid');
    }
    if (json['practiceMode'] != null && json['practiceMode'] is! bool) {
      throw const FormatException('Snapshot practice mode is invalid');
    }
    final self = _object(json['self']);
    return GameSnapshot(
      gameId: _string(json['gameId']),
      matchId: _int(json['matchId']),
      practiceMode: json['practiceMode'] == true,
      revision: _int(json['revision']),
      phase: _string(json['phase']),
      serverTimeMs: _int(json['serverTimeMs']),
      players: _objects(json['players'])
          .map(PlayerView.fromJson)
          .toList(growable: false),
      dealer: DealerView.fromJson(_object(json['dealer'])),
      selfPlayerId: _string(self['playerId']),
      legalActions: _strings(self['legalActions']),
      currentPlayerId: json['currentPlayerId'] as String?,
      currentHandIndex: json['currentHandIndex'] == null
          ? null
          : _int(json['currentHandIndex']),
      outcome: json['outcome'] as String?,
      gameOver: json['gameOver'] == true,
      winnerId: json['winnerId'] as String?,
      ownerId: json['ownerId'] as String?,
      turnDeadlineMs:
          json['turnDeadlineMs'] == null ? null : _int(json['turnDeadlineMs']),
      offlinePlayerIds: json['offlinePlayerIds'] == null
          ? const []
          : _strings(json['offlinePlayerIds']),
    );
  }
}

Map<String, Object?> _object(Object? value) {
  if (value is! Map) {
    throw const FormatException('Snapshot object is malformed');
  }
  return value.map((key, item) => MapEntry(key.toString(), item));
}

List<Map<String, Object?>> _objects(Object? value) {
  if (value is! List) {
    throw const FormatException('Snapshot list is malformed');
  }
  return value.map(_object).toList(growable: false);
}

String _string(Object? value) {
  if (value is! String) {
    throw const FormatException('Snapshot string is malformed');
  }
  return value;
}

int _int(Object? value) {
  if (value is! int) {
    throw const FormatException('Snapshot number is malformed');
  }
  return value;
}

bool _bool(Object? value) {
  if (value is! bool) {
    throw const FormatException('Snapshot flag is malformed');
  }
  return value;
}

List<String> _strings(Object? value) {
  if (value is! List || value.any((item) => item is! String)) {
    throw const FormatException('Snapshot action list is malformed');
  }
  return value.cast<String>().toList(growable: false);
}
