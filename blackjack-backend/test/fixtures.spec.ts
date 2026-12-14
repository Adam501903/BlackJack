/**
 * Protocol fixtures (guide §7): real snapshots built by the rules engine with a fixed deck and clock, stored in
 * docs/fixtures/. The Flutter package decodes every one of them in its tests, so the client cannot drift from the
 * server. Regenerate after a protocol change with: UPDATE_FIXTURES=1 npm test
 */
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import {
  act,
  Card,
  continuePracticeRound,
  createGame,
  FIRST_CONNECT_GRACE_MS,
  placeBet,
  projectForPlayer,
  refreshDeadline,
} from '../src/domain/blackjack';

const DIR = join(__dirname, '..', 'docs', 'fixtures');
const T = 1_797_120_000_000;
const card = (rank: Card['rank'], suit: Card['suit']): Card => ({ rank, suit });
const deck = (...cards: Card[]) => [...cards].reverse();
const players = [{ id: 'firebase-uid-alice', name: 'Alice' }, { id: 'firebase-uid-bob', name: 'Bob' }];
// Alice 10+6, Bob 10+9, dealer 10+8: Alice loses, Bob wins.
const hand = () => deck(card('10', 'hearts'), card('6', 'clubs'), card('10', 'spades'), card('9', 'diamonds'), card('K', 'clubs'), card('8', 'hearts'));

function platformMatch() {
  const game = createGame({ gameId: 'opaque-backend-instance-id', matchId: 123, players, deck: hand(), now: T });
  refreshDeadline(game, T, FIRST_CONNECT_GRACE_MS);
  return game;
}

function lobbyGame() {
  const game = createGame({ gameId: 'opaque-backend-instance-id', matchId: 456, players, practiceMode: true, elimination: true, deck: hand(), now: T });
  refreshDeadline(game, T, FIRST_CONNECT_GRACE_MS);
  return game;
}

function build(): Record<string, unknown> {
  const fixtures: Record<string, unknown> = {};
  const alice = players[0].id;
  const bob = players[1].id;

  const betting = platformMatch();
  fixtures['01-betting'] = projectForPlayer(betting, alice, T);

  const turn = platformMatch();
  placeBet(turn, alice, 100, T + 1_000);
  placeBet(turn, bob, 50, T + 2_000);
  refreshDeadline(turn, T + 2_000);
  fixtures['02-player-turn'] = projectForPlayer(turn, alice, T + 2_000);
  // join-game / reconnect-game ack: the snapshot plus who is currently offline.
  fixtures['03-reconnect-ack'] = { ...projectForPlayer(turn, bob, T + 3_000), offlinePlayerIds: [alice] };

  act(turn, alice, 'stand', T + 4_000);
  act(turn, bob, 'stand', T + 5_000);
  refreshDeadline(turn, T + 5_000);
  fixtures['04-platform-match-complete'] = projectForPlayer(turn, alice, T + 5_000);

  const lobby = lobbyGame();
  placeBet(lobby, alice, 100, T + 1_000);
  placeBet(lobby, bob, 100, T + 2_000);
  act(lobby, alice, 'stand', T + 3_000);
  act(lobby, bob, 'stand', T + 4_000);
  continuePracticeRound(lobby, bob);
  refreshDeadline(lobby, T + 5_000);
  // Lobby games' snapshots also carry the lobby owner, added by the service.
  fixtures['05-lobby-hand-complete'] = { ...projectForPlayer(lobby, alice, T + 5_000), ownerId: alice };

  // Alice is down to the minimum bet; she loses it, is busted, and Bob wins the game.
  lobby.players[0].chips = 10;
  continuePracticeRound(lobby, alice);
  lobby.deck = hand();
  placeBet(lobby, alice, 10, T + 6_000);
  placeBet(lobby, bob, 100, T + 7_000);
  act(lobby, alice, 'stand', T + 7_500);
  act(lobby, bob, 'stand', T + 8_000);
  refreshDeadline(lobby, T + 8_000);
  fixtures['06-lobby-game-over'] = { ...projectForPlayer(lobby, alice, T + 8_000), ownerId: alice };

  fixtures['07-error-ack'] = { success: false, code: 'STALE_REVISION', message: 'Stale game revision', actionId: 'client-action-0001' };
  return fixtures;
}

describe('Protocol fixtures', () => {
  it('match what the server sends', () => {
    const fixtures = build();
    if (process.env.UPDATE_FIXTURES === '1') {
      mkdirSync(DIR, { recursive: true });
      for (const [name, value] of Object.entries(fixtures)) writeFileSync(join(DIR, `${name}.json`), `${JSON.stringify(value, null, 2)}\n`);
    }
    for (const [name, value] of Object.entries(fixtures)) {
      const stored: unknown = JSON.parse(readFileSync(join(DIR, `${name}.json`), 'utf8'));
      assert.deepEqual(stored, JSON.parse(JSON.stringify(value)), `${name}.json is out of date; run UPDATE_FIXTURES=1 npm test`);
    }
  });
});
