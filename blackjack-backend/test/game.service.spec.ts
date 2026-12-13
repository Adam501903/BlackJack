import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { ConflictException, ForbiddenException } from '@nestjs/common';
import { GameService } from '../src/game/game.service';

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
});
