import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { AddressInfo } from 'node:net';
import { once } from 'node:events';
import { after, before, describe, it } from 'node:test';
import 'reflect-metadata';
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { io } from 'socket.io-client';
// Compiled by `npm test` into dist-test/ (Nest DI needs tsc's decorator metadata), never into dist/, which a
// running `npm run start:dev` serves from.
import { AppModule } from '../dist-test/app.module';
import { GameService } from '../dist-test/game/game.service';
import { GameState, GameView } from '../src/domain/blackjack';
import { signInternalRequest } from '../src/platform/platform.client';

describe('HTTP and Socket.IO integration', () => {
  let app: INestApplication | undefined;
  let origin = '';

  before(async () => {
    process.env.NODE_ENV = 'development';
    process.env.DEV_AUTH_ENABLED = 'true';
    process.env.INTERNAL_API_SECRET = 'gateway-test-secret';
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    const testApp = moduleRef.createNestApplication();
    app = testApp;
    testApp.useGlobalPipes(new ValidationPipe({
      whitelist: true,
      forbidNonWhitelisted: true,
      transform: true,
    }));
    await testApp.listen(0, '127.0.0.1');
    const address = testApp.getHttpServer().address() as AddressInfo;
    origin = `http://127.0.0.1:${address.port}`;
  });

  after(async () => {
    if (app) await app.close();
  });

  it('initializes with HMAC, verifies player identity, and syncs seats over Socket.IO', async () => {
    const developmentGame = await fetch(`${origin}/api/dev/games`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ playerId: 'practice-player', name: 'Practice Player' }),
    });
    assert.equal(developmentGame.status, 201);
    const developmentResponse = await developmentGame.json() as { data: { gameId: string } };
    const practiceState = await fetch(`${origin}/api/games/${developmentResponse.data.gameId}/state`, {
      headers: { Authorization: 'Bearer dev:practice-player' },
    });
    assert.equal(practiceState.status, 200);
    const practiceSnapshot = await practiceState.json() as {
      practiceMode: boolean;
      phase: string;
      revision: number;
      self: { chips: number };
    };
    assert.equal(practiceSnapshot.practiceMode, true);

    const practiceClient = io(origin, {
      transports: ['websocket'],
      auth: { token: 'dev:practice-player' },
      forceNew: true,
    });
    try {
      await once(practiceClient, 'connect');
      let snapshot = await practiceClient.emitWithAck('join-game', {
        gameId: developmentResponse.data.gameId,
        playerId: 'practice-player',
      }) as typeof practiceSnapshot;
      let revision = snapshot.revision;
      const bet = await practiceClient.emitWithAck('place-bet', {
        amount: 100,
        actionId: 'practice_bet_1',
        expectedRevision: revision,
      }) as { revision: number };
      revision = bet.revision;
      snapshot = await practiceClient.emitWithAck('join-game', {
        gameId: developmentResponse.data.gameId,
        playerId: 'practice-player',
      }) as typeof practiceSnapshot;
      if (snapshot.phase === 'PLAYING') {
        const stood = await practiceClient.emitWithAck('game-action', {
          type: 'stand',
          actionId: 'practice_stand_1',
          expectedRevision: revision,
        }) as { revision: number };
        revision = stood.revision;
        snapshot = await practiceClient.emitWithAck('join-game', {
          gameId: developmentResponse.data.gameId,
          playerId: 'practice-player',
        }) as typeof practiceSnapshot;
      }
      assert.equal(snapshot.phase, 'COMPLETE');
      const chips = snapshot.self.chips;
      await practiceClient.emitWithAck('continue-game', {
        actionId: 'practice_continue_1',
        expectedRevision: revision,
      });
      snapshot = await practiceClient.emitWithAck('join-game', {
        gameId: developmentResponse.data.gameId,
        playerId: 'practice-player',
      }) as typeof practiceSnapshot;
      assert.equal(snapshot.phase, 'BETTING');
      assert.equal(snapshot.self.chips, chips);
    } finally {
      practiceClient.disconnect();
    }

    process.env.NODE_ENV = 'production';
    const disabledDevelopmentGame = await fetch(`${origin}/api/dev/games`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ playerId: 'blocked-player', name: 'Blocked Player' }),
    });
    process.env.NODE_ENV = 'development';
    assert.equal(disabledDevelopmentGame.status, 403);

    const body = {
      matchId: 987654321,
      players: [{ id: 'alice', name: 'Alice' }, { id: 'bob', name: 'Bob' }],
      allowSpectating: false,
      gameConfig: {},
    };
    const timestamp = Date.now().toString();
    const signature = createHmac('sha256', 'gateway-test-secret')
      .update(`${timestamp}.${JSON.stringify(body)}`)
      .digest('hex');
    const initialized = await fetch(`${origin}/api/games/initialize`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-internal-timestamp': timestamp,
        'x-internal-signature': signature,
      },
      body: JSON.stringify(body),
    });
    assert.equal(initialized.status, 201);
    const response = await initialized.json() as { data: { gameId: string } };
    const { gameId } = response.data;

    const playerState = await fetch(`${origin}/api/games/${gameId}/state`, {
      headers: { Authorization: 'Bearer dev:alice' },
    });
    assert.equal(playerState.status, 200);
    const snapshot = await playerState.json() as { self: { playerId: string }; phase: string };
    assert.equal(snapshot.self.playerId, 'alice');
    assert.equal(snapshot.phase, 'BETTING');

    const alice = io(origin, { transports: ['websocket'], auth: { token: 'dev:alice' }, forceNew: true });
    const bob = io(origin, { transports: ['websocket'], auth: { token: 'dev:bob' }, forceNew: true });
    try {
      await Promise.all([once(alice, 'connect'), once(bob, 'connect')]);
      const aliceSnapshot = await alice.emitWithAck('join-game', { gameId, playerId: 'alice' }) as {
        self: { playerId: string };
      };
      const bobSnapshot = await bob.emitWithAck('join-game', { gameId, playerId: 'bob' }) as {
        self: { playerId: string };
      };
      assert.equal(aliceSnapshot.self.playerId, 'alice');
      assert.equal(bobSnapshot.self.playerId, 'bob');

      const firstAliceSync = once(alice, 'game-state-sync');
      const firstBobSync = once(bob, 'game-state-sync');
      const firstBet = await alice.emitWithAck('place-bet', {
        amount: 100,
        actionId: 'alice_bet_001',
        expectedRevision: 0,
      }) as { revision: number };
      assert.equal(firstBet.revision, 1);
      const [aliceAfterFirstBet] = await firstAliceSync as [{ revision: number }];
      const [bobAfterFirstBet] = await firstBobSync as [{ revision: number }];
      assert.equal(aliceAfterFirstBet.revision, 1);
      assert.equal(bobAfterFirstBet.revision, 1);

      const secondAliceSync = once(alice, 'game-state-sync');
      const secondBobSync = once(bob, 'game-state-sync');
      const secondBet = await bob.emitWithAck('place-bet', {
        amount: 100,
        actionId: 'bob_bet_0001',
        expectedRevision: 1,
      }) as { revision: number };
      assert.equal(secondBet.revision, 2);
      const [aliceUpdated] = await secondAliceSync as [{ revision: number }];
      const [bobUpdated] = await secondBobSync as [{ revision: number }];
      assert.equal(aliceUpdated.revision, 2);
      assert.equal(bobUpdated.revision, 2);
      const exit = await bob.emitWithAck('leave-game', { gameId }) as {
        success: boolean;
        gameEnded: boolean;
        redirectToLobby: boolean;
      };
      assert.equal(exit.success, true);
      assert.equal(exit.gameEnded, true);
      assert.equal(exit.redirectToLobby, true);
    } finally {
      alice.disconnect();
      bob.disconnect();
    }
  });

  it('acknowledges every rejected request with a safe error code', async () => {
    const created = await fetch(`${origin}/api/dev/games`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ playerId: 'err-owner', name: 'Owner' }),
    });
    const { data } = await created.json() as { data: { gameId: string } };
    const owner = io(origin, { transports: ['websocket'], auth: { token: 'dev:err-owner' }, forceNew: true });
    const stranger = io(origin, { transports: ['websocket'], auth: { token: 'dev:err-stranger' }, forceNew: true });
    try {
      await Promise.all([once(owner, 'connect'), once(stranger, 'connect')]);
      const ack = (socket: typeof owner, event: string, body: unknown) =>
        socket.timeout(2000).emitWithAck(event, body) as Promise<{ success?: boolean; code?: string; actionId?: string }>;

      assert.deepEqual(await ack(stranger, 'join-game', { gameId: data.gameId, playerId: 'err-stranger' }), {
        success: false, code: 'FORBIDDEN', message: 'Player is not part of this match',
      });
      assert.equal((await ack(stranger, 'join-game', { gameId: 'missing', playerId: 'err-stranger' })).code, 'NOT_FOUND');
      assert.equal((await ack(stranger, 'join-game', { gameId: data.gameId, playerId: 'err-owner' })).code, 'UNAUTHORIZED');
      assert.equal((await ack(stranger, 'place-bet', { amount: 100, actionId: 'nojoin_001', expectedRevision: 0 })).code, 'UNAUTHORIZED');

      await ack(owner, 'join-game', { gameId: data.gameId, playerId: 'err-owner' });
      assert.equal((await ack(owner, 'place-bet', { amount: 'lots' })).code, 'INVALID_REQUEST');
      const stale = await ack(owner, 'game-action', { type: 'hit', actionId: 'stale_0001', expectedRevision: 99 });
      assert.equal(stale.code, 'STALE_REVISION');
      assert.equal(stale.actionId, 'stale_0001');
      assert.equal((await ack(owner, 'place-bet', { amount: 100, actionId: 'okbet_0001', expectedRevision: 0 })).success, true);
    } finally {
      owner.close();
      stranger.close();
    }
  });

  it('tells the table when a player disconnects and reconnects', async () => {
    const post = (path: string, body: unknown) => fetch(`${origin}/api/dev/lobbies${path}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    }).then((response) => response.json() as Promise<{ id: string; gameId?: string }>);
    const lobby = await post('', { playerId: 'pres-a', name: 'A', maxPlayers: 2 });
    await post(`/${lobby.id}/join`, { playerId: 'pres-b', name: 'B' });
    const { gameId } = await post(`/${lobby.id}/start`, { playerId: 'pres-a' });
    const connect = async (id: string) => {
      const socket = io(origin, { transports: ['websocket'], auth: { token: `dev:${id}` }, forceNew: true });
      await once(socket, 'connect');
      return { socket, snapshot: await socket.emitWithAck('join-game', { gameId, playerId: id }) as { offlinePlayerIds: string[] } };
    };
    const a = await connect('pres-a');
    let b = await connect('pres-b');
    try {
      const disconnected = once(a.socket, 'player-disconnected');
      b.socket.close();
      assert.deepEqual((await disconnected)[0], { playerId: 'pres-b' });
      const lateJoiner = await connect('pres-a');
      assert.deepEqual(lateJoiner.snapshot.offlinePlayerIds, ['pres-b']);
      lateJoiner.socket.close();

      const reconnected = once(a.socket, 'player-reconnected');
      b = await connect('pres-b');
      assert.deepEqual((await reconnected)[0], { playerId: 'pres-b' });
    } finally {
      a.socket.close();
      b.socket.close();
    }
  });

  it('lets a suspended player back in over the socket and tells the table', async () => {
    const games = app!.get(GameService);
    const lobby = games.createLobby('away-a', 'A', 2);
    games.joinLobby(lobby.id, 'away-b', 'B');
    const gameId = games.startLobby(lobby.id, 'away-a').gameId!;
    const state = (games as unknown as { games: Map<string, GameState> }).games.get(gameId)!;
    state.players[1].suspendedAt = Date.now();
    const [a, b] = ['away-a', 'away-b'].map((id) => io(origin, { transports: ['websocket'], auth: { token: `dev:${id}` }, forceNew: true }));
    try {
      await Promise.all([once(a, 'connect'), once(b, 'connect')]);
      await a.emitWithAck('join-game', { gameId, playerId: 'away-a' });
      const joined = await b.emitWithAck('join-game', { gameId, playerId: 'away-b' }) as GameView;
      assert.equal(joined.players[1].suspended, true, 'a suspended player can still connect');
      const refused = await b.emitWithAck('place-bet', { amount: 10, actionId: 'away_bet_1', expectedRevision: 0 }) as { code: string };
      assert.equal(refused.code, 'CONFLICT');
      const told = once(a, 'game-state-sync') as Promise<[GameView]>;
      const ack = await b.emitWithAck('resume-game', { actionId: 'away_resume_1', expectedRevision: 0 }) as { success: boolean };
      assert.equal(ack.success, true);
      assert.equal((await told)[0].players[1].suspended, undefined);
    } finally {
      a.disconnect();
      b.disconnect();
    }
  });

  it('rate-limits a socket that floods commands', async () => {
    const created = await fetch(`${origin}/api/dev/games`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ playerId: 'flooder', name: 'Flooder' }),
    });
    const { data } = await created.json() as { data: { gameId: string } };
    const socket = io(origin, { transports: ['websocket'], auth: { token: 'dev:flooder' }, forceNew: true });
    try {
      await once(socket, 'connect');
      await socket.emitWithAck('join-game', { gameId: data.gameId, playerId: 'flooder' });
      const replies = await Promise.all(Array.from({ length: 45 }, (_, index) =>
        socket.emitWithAck('game-action', { type: 'hit', actionId: `flood_${index}_x`, expectedRevision: 0 }) as Promise<{ code?: string }>));
      const limited = replies.filter((reply) => reply.code === 'RATE_LIMITED').length;
      assert.equal(limited, 5, 'the first 40 commands in 10 s are processed, the rest refused');
    } finally {
      socket.close();
    }
  });

  it('plays a full two-client platform match over sockets, with one player reconnecting midgame', async () => {
    type Snapshot = { revision: number; phase: string; currentPlayerId?: string; players: { id: string; chips: number }[] };
    const { payload, headers } = signInternalRequest({
      matchId: 424242,
      players: [{ id: 'e2e-alice', name: 'Alice' }, { id: 'e2e-bob', name: 'Bob' }],
    }, 'gateway-test-secret');
    const initialized = await fetch(`${origin}/api/games/initialize`, { method: 'POST', headers, body: payload });
    assert.equal(initialized.status, 201);
    const { data } = await initialized.json() as { data: { gameId: string } };

    const latest = new Map<string, Snapshot>();
    // Each client's snapshots arrive on its own connection, so the newest across both is the authoritative state.
    const newest = () => [...latest.values()].reduce((best, snapshot) => (snapshot.revision > best.revision ? snapshot : best));
    const settled = async (check: () => boolean, what: string) => {
      for (let waited = 0; !check(); waited += 10) {
        if (waited > 4000) throw new Error(`Timed out waiting for ${what}`);
        await new Promise((resolve) => setTimeout(resolve, 10));
      }
    };
    const ended = new Set<string>();
    const connect = async (id: string, event: 'join-game' | 'reconnect-game') => {
      const socket = io(origin, { transports: ['websocket'], auth: { token: `dev:${id}` }, forceNew: true });
      socket.on('game-state-sync', (snapshot: Snapshot) => latest.set(id, snapshot));
      socket.on('game-ended', () => ended.add(id));
      await once(socket, 'connect');
      latest.set(id, await socket.emitWithAck(event, { gameId: data.gameId, playerId: id }) as Snapshot);
      return socket;
    };
    const alice = await connect('e2e-alice', 'join-game');
    let bob = await connect('e2e-bob', 'join-game');
    const sockets = () => ({ 'e2e-alice': alice, 'e2e-bob': bob }) as Record<string, typeof alice>;
    try {
      await alice.emitWithAck('place-bet', { amount: 100, actionId: 'e2e_bet_alice', expectedRevision: 0 });

      // Bob drops midgame; Alice is told, and Bob's reconnect gets the current table, not a stale one.
      const dropped = once(alice, 'player-disconnected');
      bob.close();
      assert.deepEqual((await dropped)[0], { playerId: 'e2e-bob' });
      const back = once(alice, 'player-reconnected');
      bob = await connect('e2e-bob', 'reconnect-game');
      await back;
      assert.equal(latest.get('e2e-bob')!.revision, latest.get('e2e-alice')!.revision);

      await bob.emitWithAck('place-bet', { amount: 100, actionId: 'e2e_bet_bob01', expectedRevision: 0 });
      for (let turn = 0; turn < 20; turn += 1) {
        const state = newest();
        if (state.phase !== 'PLAYING') break;
        const reply = await sockets()[state.currentPlayerId!].emitWithAck('game-action', {
          type: 'stand', actionId: `e2e_stand_${state.revision}`, expectedRevision: state.revision,
        }) as { success: boolean; revision: number };
        assert.equal(reply.success, true);
        // The actor's own snapshot comes before its ack; wait until it is in, whatever the network speed.
        await settled(() => newest().revision >= reply.revision, 'the move to be broadcast');
      }
      await settled(() => latest.get('e2e-alice')!.revision === latest.get('e2e-bob')!.revision
        && latest.get('e2e-alice')!.phase === 'COMPLETE' && ended.size === 2, 'both clients to see the end');
      const [aliceView, bobView] = [latest.get('e2e-alice')!, latest.get('e2e-bob')!];
      assert.equal(aliceView.phase, 'COMPLETE');
      assert.equal(bobView.revision, aliceView.revision, 'both clients end on the same authoritative revision');
      assert.deepEqual(bobView.players.map((player) => player.chips), aliceView.players.map((player) => player.chips));
      assert.deepEqual([...ended].sort(), ['e2e-alice', 'e2e-bob'], 'both clients are told the match ended');
    } finally {
      alice.close();
      bob.close();
    }
  });
});

