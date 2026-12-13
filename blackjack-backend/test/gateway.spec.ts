import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { AddressInfo } from 'node:net';
import { once } from 'node:events';
import { after, before, describe, it } from 'node:test';
import 'reflect-metadata';
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { io } from 'socket.io-client';
import { AppModule } from '../dist/app.module';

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
});
