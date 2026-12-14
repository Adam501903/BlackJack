import assert from 'node:assert/strict';
import { after, afterEach, before, beforeEach, describe, it } from 'node:test';
import { ExecutionContext } from '@nestjs/common';
import { InternalAuthGuard } from '../src/auth/internal-auth.guard';
import { GameService } from '../src/game/game.service';
import { signInternalRequest } from '../src/platform/platform.client';
import { PlatformSyncService } from '../src/platform/platform-sync.service';
import { PlatformConfig } from '../src/platform/platform.config';
import { PlatformStub, startPlatformStub } from '../scripts/platform-stub';

const SECRET = 'platform-test-secret';

async function waitFor(condition: () => boolean, what: string, timeoutMs = 4000): Promise<void> {
  const start = Date.now();
  while (!condition()) {
    if (Date.now() - start > timeoutMs) throw new Error(`Timed out waiting for ${what}`);
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
}

/** Plays a platform match to the end: everyone bets, then every hand stands. */
function playToEnd(games: GameService, gameId: string, ids: string[]): void {
  ids.forEach((id, index) => games.submitBet(gameId, id, 100, `bet_${id}_${index}_x`, 0));
  for (let state = games.stateForPlayer(gameId, ids[0]); state.phase === 'PLAYING'; state = games.stateForPlayer(gameId, ids[0])) {
    games.submitAction(gameId, state.currentPlayerId!, 'stand', `stand_${state.revision}_x`, state.revision);
  }
}

describe('Platform reporting', () => {
  let stub: PlatformStub;
  let games: GameService;
  let sync: PlatformSyncService;
  let matchId = 9000;
  const calls = (path: string) => stub.calls.filter((call) => call.path === path);

  before(async () => {
    stub = await startPlatformStub({ secret: SECRET });
  });
  after(async () => {
    await stub.close();
  });
  beforeEach(() => {
    stub.calls.length = 0;
    stub.setMode('ok');
    games = new GameService();
    const config: PlatformConfig = {
      baseUrl: stub.url,
      secret: SECRET,
      heartbeatMs: 40,
      // Generous enough that a slow CI machine never turns a normal stub reply into a timeout and a retry.
      requestTimeoutMs: 1000,
      retryBaseMs: 10,
      retryMaxMs: 40,
      maxAttempts: 5,
    };
    sync = new PlatformSyncService(games, config);
    sync.onApplicationBootstrap();
  });
  afterEach(async () => {
    // Finish this test's deliveries so none of them reach the stub during the next test.
    await waitFor(() => sync.report().pending.length === 0, 'the queue to drain');
    sync.beforeApplicationShutdown();
  });

  it('signs requests exactly as the platform guard verifies them, including empty bodies', () => {
    process.env.INTERNAL_API_SECRET = SECRET;
    const guard = new InternalAuthGuard();
    for (const body of [{ gameBackendId: 'g-1', nested: { a: [1, 2] } }, {}]) {
      const { payload, headers } = signInternalRequest(body, SECRET);
      const context = {
        switchToHttp: () => ({ getRequest: () => ({ headers, body: JSON.parse(payload) }) }),
      } as unknown as ExecutionContext;
      assert.equal(guard.canActivate(context), true);
    }
  });

  it('sends heartbeats for active matches, then match finish and session end once the match is over', async () => {
    const { data } = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }] });
    await waitFor(() => calls('/game-sessions/game-heartbeat/bulk').length > 0, 'a heartbeat');
    assert.deepEqual(calls('/game-sessions/game-heartbeat/bulk')[0].body, { gameBackendIds: [data.gameId] });

    playToEnd(games, data.gameId, ['a', 'b']);
    await waitFor(() => sync.report().pending.length === 0 && calls('/game-sessions/end').length > 0, 'settlement');
    assert.equal(calls(`/matches/${matchId}/finish`).length, 1, 'reported once');
    const finish = calls(`/matches/${matchId}/finish`)[0];
    assert.equal(finish.signatureValid, true);
    const nets = games.platformSummary(data.gameId)!.players.map((player) => player.netPoints);
    assert.deepEqual(finish.body, {
      results: ['a', 'b'].map((id, index) => ({
        userUid: id,
        result: nets[index] > 0 ? 'win' : nets[index] < 0 ? 'lose' : 'draw',
        score: nets[index],
        placement: 1 + nets.filter((net) => net > nets[index]).length,
      })),
      statsAlreadyProcessed: false,
    });
    assert.deepEqual(calls('/game-sessions/end')[0].body, { gameBackendId: data.gameId });

    // Finished matches drop out of the heartbeat and are never settled twice.
    stub.calls.length = 0;
    games.abandon(data.gameId, 'a', 'ABANDON');
    await new Promise((resolve) => setTimeout(resolve, 120));
    assert.equal(stub.calls.length, 0);
    assert.deepEqual(sync.report().pending, []);
  });

  it('retries failures and lost responses with the identical body until delivered', async () => {
    stub.setMode('ok', 2);
    const { data } = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }] });
    playToEnd(games, data.gameId, ['a']);
    await waitFor(() => calls(`/matches/${matchId}/finish`).some((call) => call.answeredWith === 200), 'match finish after retries');
    const attempts = calls(`/matches/${matchId}/finish`);
    assert.ok(attempts.length >= 2);
    assert.ok(attempts.slice(1).every((call) => call.duplicate), 'retries resend the same body');
    await waitFor(() => sync.report().pending.length === 0, 'the first match to finish reporting');

    stub.calls.length = 0;
    stub.setMode('lose-response', 1);
    const second = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }] });
    playToEnd(games, second.data.gameId, ['a']);
    await waitFor(() => calls(`/matches/${matchId}/finish`).some((call) => call.answeredWith === 200), 'delivery after a lost response');
    const finishes = calls(`/matches/${matchId}/finish`);
    assert.equal(finishes[0].answeredWith, 'dropped');
    assert.equal(finishes.at(-1)!.duplicate, true, 'the platform must deduplicate this retry');
  });

  it('retries timeouts, and parks rejected reports for an operator to retry', async () => {
    stub.setMode('timeout', 1);
    const { data } = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }] });
    playToEnd(games, data.gameId, ['a']);
    await waitFor(() => calls('/game-sessions/end').some((call) => call.answeredWith === 200)
      && calls(`/matches/${matchId}/finish`).length >= 2, 'delivery after a timeout', 6000);
    await waitFor(() => sync.report().pending.length === 0, 'the first match to finish reporting');

    stub.calls.length = 0;
    stub.setMode('reject');
    const rejected = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }] });
    playToEnd(games, rejected.data.gameId, ['a']);
    await waitFor(() => sync.report().exhausted.length === 2, 'both reports to give up');
    assert.equal(calls(`/matches/${matchId}/finish`).length, 1, 'a 4xx is not retried automatically');
    assert.match(sync.report().exhausted[0].lastError!, /HTTP 400/);

    stub.setMode('ok');
    assert.deepEqual(sync.retryExhausted(), { requeued: 2 });
    await waitFor(() => sync.report().exhausted.length === 0 && sync.report().pending.length === 0, 'operator retry');
  });

  it('reports a player leaving a platform match as an exit and releases the session without a result', async () => {
    const { data } = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }] });
    games.leave(data.gameId, 'b');
    await waitFor(() => calls('/game-sessions/end').length === 1, 'session end');
    assert.deepEqual(calls('/game-sessions/player-exit')[0].body, { userId: 'b', reason: 'ABANDON' });
    assert.deepEqual(calls('/matches/player-exit')[0].body, { userUid: 'b', exitReason: 'ABANDON', matchId });
    assert.equal(calls(`/matches/${matchId}/finish`).length, 0, 'a cancelled match has no result');

    // The platform's own internal-abandon is not echoed back as an exit.
    stub.calls.length = 0;
    const other = games.initialize({ matchId: ++matchId, players: [{ id: 'a', name: 'A' }] });
    games.abandon(other.data.gameId, 'a', 'AFK_KICK');
    await waitFor(() => calls('/game-sessions/end').length === 1, 'session end');
    assert.equal(calls('/game-sessions/player-exit').length, 0);
  });

  it('never reports development games', async () => {
    const lobby = games.createLobby('solo', 'Solo', 2);
    const gameId = games.startLobby(lobby.id, 'solo').gameId!;
    games.leave(gameId, 'solo');
    await new Promise((resolve) => setTimeout(resolve, 120));
    assert.equal(stub.calls.length, 0);
  });
});
