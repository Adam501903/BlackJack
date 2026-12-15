import assert from 'node:assert/strict';
import { describe, it, mock } from 'node:test';
import { BadRequestException, ConflictException, ForbiddenException, HttpException, NotFoundException } from '@nestjs/common';
import { RateLimiter } from '../src/common/rate-limiter';
import { Card, GameState } from '../src/domain/blackjack';
import { FINISHED_GAME_RETENTION_MS, GameService, KickedPlayer } from '../src/game/game.service';

const card = (rank: Card['rank']): Card => ({ rank, suit: 'spades' });

const request = {
  matchId: 31,
  players: [{ id: 'alice', name: 'Alice' }],
  allowSpectating: false,
};

describe('GameService', () => {
  it('returns an existing game for an equivalent duplicate initialize', () => {
    const service = new GameService();
    const first = service.initialize(request);
    const second = service.initialize({ ...request, players: [{ ...request.players[0] }] });
    assert.equal(first.data.gameId, second.data.gameId);
  });

  it('rejects conflicting match initialization and unauthorized spectators', () => {
    const service = new GameService();
    service.initialize(request);
    assert.throws(
      () => service.initialize({ ...request, players: [{ id: 'bob', name: 'Bob' }] }),
      ConflictException,
    );
    assert.throws(
      () => service.initialize({ ...request, matchId: 32, allowSpectating: true }),
      ConflictException,
    );
  });

  it('deduplicates commands and rejects action ID reuse with a different payload', () => {
    const service = new GameService();
    const { data } = service.initialize(request);
    const firstRevision = service.submitBet(data.gameId, 'alice', 100, 'bet_action_1', 0);
    const duplicateRevision = service.submitBet(data.gameId, 'alice', 100, 'bet_action_1', 0);
    assert.equal(duplicateRevision, firstRevision);
    assert.throws(
      () => service.submitBet(data.gameId, 'alice', 200, 'bet_action_1', 0),
      ConflictException,
    );
    assert.throws(() => service.stateForPlayer(data.gameId, 'mallory'), ForbiddenException);
  });

  it('continues a completed practice hand without changing the player balance', () => {
    const service = new GameService();
    const { data } = service.initialize(request, true);
    let revision = service.submitBet(data.gameId, 'alice', 100, 'practice_bet_1', 0);
    if (service.stateForPlayer(data.gameId, 'alice').phase === 'PLAYING') {
      revision = service.submitAction(data.gameId, 'alice', 'stand', 'practice_stand_1', revision);
    }
    const chips = service.stateForPlayer(data.gameId, 'alice').self.chips;
    assert.equal(service.stateForPlayer(data.gameId, 'alice').phase, 'COMPLETE');

    const continuedRevision = service.continuePractice(
      data.gameId,
      'alice',
      'practice_continue_1',
      revision,
    );
    const snapshot = service.stateForPlayer(data.gameId, 'alice');

    assert.equal(snapshot.phase, 'BETTING');
    assert.equal(snapshot.practiceMode, true);
    assert.equal(snapshot.self.chips, chips);
    assert.equal(
      service.continuePractice(data.gameId, 'alice', 'practice_continue_1', revision),
      continuedRevision,
    );
  });

  it('reports missing games as ended and deletes active games idempotently', () => {
    const service = new GameService();
    const { data } = service.initialize(request);
    assert.deepEqual(service.status('missing'), { success: true, rejoinable: false, gameEnded: true });
    assert.deepEqual(service.status(data.gameId), { success: true, rejoinable: true, gameEnded: false });
    service.delete(data.gameId);
    service.delete(data.gameId);
    assert.deepEqual(service.status(data.gameId), { success: true, rejoinable: false, gameEnded: true });
  });

  it('drops finished games only after the retention period, and never games still in play', () => {
    const service = new GameService();
    const finished = service.initialize({ ...request, matchId: 51 }).data.gameId;
    const live = service.initialize({ ...request, matchId: 52 }).data.gameId;
    service.abandon(finished, 'alice', 'ABANDON');
    const endedAt = Date.now();
    service.dropFinishedGames(endedAt + FINISHED_GAME_RETENTION_MS - 1000);
    assert.equal(service.status(finished).rejoinable, false);
    assert.doesNotThrow(() => service.stateForPlayer(finished, 'alice'));
    service.dropFinishedGames(endedAt + FINISHED_GAME_RETENTION_MS + 1000);
    assert.throws(() => service.stateForPlayer(finished, 'alice'));
    assert.equal(service.status(live).rejoinable, true);
    service.delete(live);
  });

  it('lists public lobbies, admits players up to capacity, and starts for the owner', () => {
    const service = new GameService();
    const lobby = service.createLobby('host-id', 'Host', 2);

    assert.equal(service.listLobbies().lobbies.length, 1);
    service.joinLobby(lobby.id, 'guest-id', 'Guest');
    assert.throws(
      () => service.joinLobby(lobby.id, 'third-id', 'Third'),
      ConflictException,
    );
    assert.throws(
      () => service.startLobby(lobby.id, 'guest-id'),
      ForbiddenException,
    );

    const started = service.startLobby(lobby.id, 'host-id');
    assert.equal(started.status, 'STARTED');
    assert.equal(service.listLobbies().lobbies.length, 0);
    assert.equal(started.gameId, service.startLobby(lobby.id, 'host-id').gameId);
    assert.equal(service.stateForPlayer(started.gameId!, 'host-id').practiceMode, true);
    assert.equal(service.stateForPlayer(started.gameId!, 'guest-id').self.playerId, 'guest-id');
  });

  it('creates private lobbies with a 4-digit passcode required to join', () => {
    const service = new GameService();
    const lobby = service.createLobby('host-id', 'Host', 3, true);

    assert.match(lobby.passcode!, /^\d{4}$/);
    assert.equal(lobby.isPrivate, true);
    assert.equal('passcode' in service.getLobby(lobby.id), false);
    assert.equal('passcode' in service.listLobbies().lobbies[0], false);
    assert.throws(() => service.joinLobby(lobby.id, 'guest-id', 'Guest'), ForbiddenException);
    const wrong = lobby.passcode === '0000' ? '0001' : '0000';
    assert.throws(() => service.joinLobby(lobby.id, 'guest-id', 'Guest', wrong), ForbiddenException);
    assert.equal(service.joinLobby(lobby.id, 'guest-id', 'Guest', lobby.passcode).players.length, 2);
    assert.equal(service.createLobby('p', 'P', 2).isPrivate, false);
  });

  it('passes lobby ownership to the next player in join order when the owner leaves', () => {
    const service = new GameService();
    const lobby = service.createLobby('host', 'Host', 4);
    service.joinLobby(lobby.id, 'second', 'Second');
    service.joinLobby(lobby.id, 'third', 'Third');

    assert.equal((service.leaveLobby(lobby.id, 'host') as { ownerId: string }).ownerId, 'second');
    assert.equal((service.leaveLobby(lobby.id, 'third') as { ownerId: string }).ownerId, 'second');
    service.joinLobby(lobby.id, 'fourth', 'Fourth');
    assert.equal((service.leaveLobby(lobby.id, 'second') as { ownerId: string }).ownerId, 'fourth');
    assert.deepEqual(service.leaveLobby(lobby.id, 'fourth'), { success: true, deleted: true });
    assert.equal(service.listLobbies().lobbies.length, 0);
  });

  it('kicks leavers, and at game over lets the owner restart the lobby while others ready up', () => {
    const service = new GameService();
    const lobby = service.createLobby('host', 'Host', 4);
    for (const id of ['second', 'third', 'fourth']) service.joinLobby(lobby.id, id, id);
    const gameId = service.startLobby(lobby.id, 'host').gameId!;
    const game = (service as unknown as { games: Map<string, GameState> }).games.get(gameId)!;

    assert.equal(service.leave(gameId, 'host').gameEnded, false);
    assert.equal(service.getLobby(lobby.id).ownerId, 'second');
    assert.throws(() => service.stateForPlayer(gameId, 'host'), ForbiddenException);
    assert.deepEqual(service.stateForPlayer(gameId, 'second').players.map((player) => player.id), ['second', 'third', 'fourth']);

    // third and fourth go broke this hand; second wins. Deal order: second, third, fourth (2 cards each), then the dealer.
    game.players[2].chips = 10;
    game.players[3].chips = 10;
    game.deck = [card('10'), card('9'), card('10'), card('6'), card('10'), card('6'), card('10'), card('8')].reverse();
    for (const [id, bet] of [['second', 100], ['third', 10], ['fourth', 10]] as const) service.submitBet(gameId, id, bet, `bet_${id}_0001`, 0);
    for (const id of ['second', 'third', 'fourth']) {
      service.submitAction(gameId, id, 'stand', `stand_${id}_01`, service.stateForPlayer(gameId, id).revision);
    }
    const over = service.stateForPlayer(gameId, 'third');
    assert.equal(over.gameOver, true);
    assert.equal(over.winnerId, 'second');
    assert.equal(over.ownerId, 'second');
    assert.equal(service.getLobby(lobby.id).status, 'ENDED');
    assert.equal(service.listLobbies().lobbies.length, 0, 'not listed until the owner restarts');

    // third readies before the owner restarts; the owner's restart reopens the lobby with just them.
    assert.equal(service.rematch(gameId, 'third').status, 'ENDED');
    const reopened = service.rematch(gameId, 'second');
    assert.equal(reopened.status, 'WAITING');
    assert.deepEqual(reopened.players.map((player) => player.id), ['second', 'third']);
    assert.throws(() => service.rematch(gameId, 'host'), ForbiddenException, 'kicked players cannot rejoin');

    // Others can still join: fourth by readying late, a newcomer through the lobby. Nothing auto-starts.
    service.rematch(gameId, 'fourth');
    service.joinLobby(lobby.id, 'fresh', 'Fresh');
    assert.deepEqual(service.getLobby(lobby.id).players.map((player) => player.id), ['second', 'third', 'fourth', 'fresh']);
    assert.equal(service.getLobby(lobby.id).status, 'WAITING');
    assert.throws(() => service.startLobby(lobby.id, 'third'), ForbiddenException);
    const rematchId = service.startLobby(lobby.id, 'second').gameId!;
    assert.equal(service.stateForPlayer(rematchId, 'fourth').players[2].chips, 1000);
    assert.throws(() => service.rematch(gameId, 'fourth'), ConflictException, 'rematch already started');
  });

  it('starts a solo lobby game that ends when the player goes broke', () => {
    const service = new GameService();
    const lobby = service.createLobby('solo', 'Solo', 3);
    const gameId = service.startLobby(lobby.id, 'solo').gameId!;
    const game = (service as unknown as { games: Map<string, GameState> }).games.get(gameId)!;
    game.players[0].chips = 10;
    game.deck = [card('10'), card('6'), card('10'), card('8')].reverse();
    service.submitBet(gameId, 'solo', 10, 'bet_solo_0001', 0);
    service.submitAction(gameId, 'solo', 'stand', 'stand_solo_01', service.stateForPlayer(gameId, 'solo').revision);
    const over = service.stateForPlayer(gameId, 'solo');
    assert.equal(over.gameOver, true);
    assert.equal(over.winnerId, undefined, 'the dealer wins');
    assert.throws(() => service.restartPractice(gameId, 'solo', 'restart_solo1', over.revision), ConflictException);
    assert.equal(service.rematch(gameId, 'solo').status, 'WAITING');
  });

  it('accepts simultaneous bets and ready-ups but still rejects stale turn actions', () => {
    const service = new GameService();
    const lobby = service.createLobby('a', 'A', 3);
    service.joinLobby(lobby.id, 'b', 'B');
    service.joinLobby(lobby.id, 'c', 'C');
    const gameId = service.startLobby(lobby.id, 'a').gameId!;

    // All three screens show revision 0 when they bet.
    for (const id of ['a', 'b', 'c']) service.submitBet(gameId, id, 100, `bet_${id}_00001`, 0);
    let state = service.stateForPlayer(gameId, 'a');
    if (state.phase === 'PLAYING') {
      const current = state.currentPlayerId!;
      assert.throws(() => service.submitAction(gameId, current, 'stand', 'stale_stand_1', 0), ConflictException);
      while (state.phase === 'PLAYING') {
        service.submitAction(gameId, state.currentPlayerId!, 'stand', `stand_${state.revision}_x`, state.revision);
        state = service.stateForPlayer(gameId, 'a');
      }
    }
    assert.equal(state.phase, 'COMPLETE');
    const seen = state.revision;
    for (const id of ['a', 'b', 'c']) service.continuePractice(gameId, id, `ready_${id}_0001`, seen);
    assert.equal(service.stateForPlayer(gameId, 'a').phase, 'BETTING');
  });

  it('restarts the lobby automatically when ownership passes to a player who already readied', () => {
    const service = new GameService();
    const lobby = service.createLobby('host', 'Host', 3);
    service.joinLobby(lobby.id, 'second', 'Second');
    service.joinLobby(lobby.id, 'third', 'Third');
    const gameId = service.startLobby(lobby.id, 'host').gameId!;
    const game = (service as unknown as { games: Map<string, GameState> }).games.get(gameId)!;
    service.leave(gameId, 'third');
    game.players[1].chips = 10;
    game.deck = [card('10'), card('9'), card('10'), card('6'), card('10'), card('8')].reverse();
    service.submitBet(gameId, 'host', 100, 'bet_host_0001', 0);
    service.submitBet(gameId, 'second', 10, 'bet_second_01', 0);
    for (const id of ['host', 'second']) service.submitAction(gameId, id, 'stand', `stand_${id}_01`, service.stateForPlayer(gameId, id).revision);
    assert.equal(service.stateForPlayer(gameId, 'host').winnerId, 'host');

    service.rematch(gameId, 'second');
    service.leave(gameId, 'host');
    const reopened = service.getLobby(lobby.id);
    assert.equal(reopened.ownerId, 'second');
    assert.equal(reopened.status, 'WAITING');
    assert.deepEqual(reopened.players.map((player) => player.id), ['second']);
  });

  it('lets the platform set turnTimeoutSeconds and rejects anything else in gameConfig', () => {
    const service = new GameService();
    const games = (service as unknown as { games: Map<string, GameState> }).games;
    const custom = service.initialize({ matchId: 501, players: [{ id: 'a', name: 'A' }], gameConfig: { turnTimeoutSeconds: 45 } });
    assert.equal(games.get(custom.data.gameId)!.turnTimeoutMs, 45_000);
    const standard = service.initialize({ matchId: 502, players: [{ id: 'a', name: 'A' }] });
    assert.equal(games.get(standard.data.gameId)!.turnTimeoutMs, 30_000);
    assert.throws(() => service.initialize({ matchId: 503, players: [{ id: 'a', name: 'A' }], gameConfig: { turnTimeoutSeconds: 5 } }), BadRequestException);
    assert.throws(() => service.initialize({ matchId: 504, players: [{ id: 'a', name: 'A' }], gameConfig: { turnTimeoutSeconds: 30.5 } }), BadRequestException);
    assert.throws(() => service.initialize({ matchId: 505, players: [{ id: 'a', name: 'A' }], gameConfig: { mode: 'x' } }), ConflictException);
    assert.throws(
      () => service.initialize({ matchId: 501, players: [{ id: 'a', name: 'A' }], gameConfig: { turnTimeoutSeconds: 60 } }),
      ConflictException,
      'same match with a different timeout is a conflicting initialization',
    );
  });

  it('suspends an idle lobby player when the AFK timer fires, and lets them back in', () => {
    mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1_000_000 });
    try {
      const service = new GameService();
      const changes: KickedPlayer[][] = [];
      service.onGameChanged((_gameId, kicked) => changes.push(kicked));
      const lobby = service.createLobby('host', 'Host', 3);
      service.joinLobby(lobby.id, 'second', 'Second');
      service.joinLobby(lobby.id, 'idle', 'Idle');
      const gameId = service.startLobby(lobby.id, 'host').gameId!;
      service.submitBet(gameId, 'host', 100, 'bet_host_0001', 0);
      service.submitBet(gameId, 'second', 100, 'bet_second_01', 0);

      mock.timers.tick(59_000);
      assert.equal(service.stateForPlayer(gameId, 'host').phase, 'BETTING', 'first deadline includes the 30 s connect grace');
      mock.timers.tick(1_100);
      assert.deepEqual(changes.at(-1), [], 'the table is told, and nobody is removed');
      assert.equal(service.stateForPlayer(gameId, 'idle').players[2].suspended, true);
      assert.deepEqual(service.getLobby(lobby.id).players.map((player) => player.id), ['host', 'second', 'idle']);
      const state = service.stateForPlayer(gameId, 'host');
      assert.notEqual(state.phase, 'BETTING', 'the hand dealt without the idle player');
      if (state.phase === 'PLAYING') assert.equal(state.turnDeadlineMs, Date.now() + 30_000);
      service.resume(gameId, 'idle', 'resume_idle_1', 0);
      assert.equal(service.stateForPlayer(gameId, 'idle').players[2].suspended, undefined);
    } finally {
      mock.timers.reset();
    }
  });

  it('hands an away owner\'s lobby to a present player at game over, and drops a table everyone left idle', () => {
    mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1_000_000 });
    try {
      const service = new GameService();
      const games = (service as unknown as { games: Map<string, GameState> }).games;
      const start = () => {
        const lobby = service.createLobby('host', 'Host', 3);
        for (const id of ['second', 'third']) service.joinLobby(lobby.id, id, id);
        return { lobbyId: lobby.id, gameId: service.startLobby(lobby.id, 'host').gameId! };
      };
      const over = start();
      games.get(over.gameId)!.players[0].suspendedAt = Date.now();
      assert.equal(service.getLobby(over.lobbyId).ownerId, 'host', 'an away owner keeps the lobby during the game');
      games.get(over.gameId)!.players[0].out = 'busted';
      service.leave(over.gameId, 'third');
      assert.equal(service.getLobby(over.lobbyId).status, 'ENDED');
      assert.equal(service.getLobby(over.lobbyId).ownerId, 'second', 'someone present can restart');

      const idle = start();
      mock.timers.tick(60_100);
      service.dropFinishedGames(Date.now() + FINISHED_GAME_RETENTION_MS - 1_000);
      assert.equal(games.has(idle.gameId), true);
      service.dropFinishedGames(Date.now() + FINISHED_GAME_RETENTION_MS + 1_000);
      assert.equal(games.has(idle.gameId), false);
      assert.throws(() => service.getLobby(idle.lobbyId), NotFoundException);
    } finally {
      mock.timers.reset();
    }
  });

  it('locks a private lobby against passcode guessing after 5 wrong codes in a minute', () => {
    mock.timers.enable({ apis: ['Date'], now: 1_000_000 });
    try {
      const service = new GameService();
      const lobby = service.createLobby('host', 'Host', 3, true);
      const wrong = lobby.passcode === '0000' ? '0001' : '0000';
      for (let attempt = 0; attempt < 5; attempt += 1) {
        assert.throws(() => service.joinLobby(lobby.id, `guesser${attempt}`, 'G', wrong), ForbiddenException);
      }
      // Locked: even the right code is refused, and changing player IDs doesn't help.
      assert.throws(() => service.joinLobby(lobby.id, 'friend', 'Friend', lobby.passcode), (error: unknown) =>
        error instanceof HttpException && error.getStatus() === 429);
      mock.timers.tick(60_001);
      assert.equal(service.joinLobby(lobby.id, 'friend', 'Friend', lobby.passcode).players.length, 2);
    } finally {
      mock.timers.reset();
    }
  });

  it('rate limiter allows up to the limit per window and per key', () => {
    const limiter = new RateLimiter(2, 1_000);
    assert.equal(limiter.allow('a', 0), true);
    assert.equal(limiter.allow('a', 10), true);
    assert.equal(limiter.allow('a', 20), false);
    assert.equal(limiter.allow('b', 20), true, 'keys are independent');
    assert.equal(limiter.allow('a', 1_001), true, 'the oldest hit left the window');
  });
});

