import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  act,
  Card,
  createGame,
  createShuffledDeck,
  continuePracticeRound,
  handValue,
  legalActions,
  placeBet,
  projectForPlayer,
  restartPractice,
} from '../src/domain/blackjack';

const card = (rank: Card['rank'], suit: Card['suit'] = 'spades'): Card => ({ rank, suit });
const drawDeck = (...cards: Card[]) => [...cards].reverse();
const onePlayerGame = (drawOrder: Card[], practiceMode = false) => createGame({
  gameId: 'test-game',
  matchId: 7,
  players: [{ id: 'alice', name: 'Alice' }],
  practiceMode,
  deck: drawDeck(...drawOrder),
  now: 1,
});

describe('Blackjack rules', () => {
  it('creates exactly one complete, non-duplicated 52-card deck', () => {
    const deck = createShuffledDeck({ int: () => 0 });
    assert.equal(deck.length, 52);
    assert.equal(new Set(deck.map((item) => `${item.rank}-${item.suit}`)).size, 52);
  });

  it('continues practice with the existing chip balance and a fresh single deck', () => {
    const game = onePlayerGame([card('10'), card('7'), card('6'), card('9'), card('10')], true);
    placeBet(game, 'alice', 100);
    act(game, 'alice', 'stand');
    assert.equal(game.phase, 'COMPLETE');
    const chips = game.players[0].chips;

    continuePracticeRound(game, 'alice');

    assert.equal(game.phase, 'BETTING');
    assert.equal(game.players[0].chips, chips);
    assert.equal(game.players[0].hands.length, 0);
    assert.equal(game.dealer.cards.length, 0);
    assert.equal(game.deck.length, 52);
    assert.equal(game.endedAt, undefined);
  });

  it('restarts a broke practice player with a fresh 1000-chip balance', () => {
    const game = onePlayerGame([card('10'), card('7'), card('6'), card('9'), card('10')], true);
    placeBet(game, 'alice', 100);
    act(game, 'alice', 'stand');
    assert.equal(game.phase, 'COMPLETE');
    game.players[0].chips = 0;
    game.players[0].netPoints = -1000;

    restartPractice(game, 'alice');

    assert.equal(game.phase, 'BETTING');
    assert.equal(game.players[0].chips, 1000);
    assert.equal(game.players[0].netPoints, 0);
  });

  it('requires the minimum bet to continue and only allows restart below it', () => {
    const belowMinimum = onePlayerGame([], true);
    belowMinimum.phase = 'COMPLETE';
    belowMinimum.players[0].chips = 9;
    assert.throws(() => continuePracticeRound(belowMinimum, 'alice'), /NOT_BROKE/);
    restartPractice(belowMinimum, 'alice');
    assert.equal(belowMinimum.players[0].chips, 1000);

    const game = onePlayerGame([], true);
    game.phase = 'COMPLETE';
    game.players[0].chips = 10;

    continuePracticeRound(game, 'alice');
    assert.equal(game.phase, 'BETTING');
    assert.throws(() => restartPractice(game, 'alice'), /NOT_BROKE/);
  });

  it('rejects practice controls in platform matches', () => {
    const game = onePlayerGame([]);
    assert.throws(() => continuePracticeRound(game, 'alice'), /NOT_PRACTICE/);
    assert.throws(() => restartPractice(game, 'alice'), /NOT_PRACTICE/);
  });

  it('counts aces as eleven where possible and reduces them when needed', () => {
    assert.deepEqual(handValue([card('A'), card('6')]), { total: 17, soft: true });
    assert.deepEqual(handValue([card('A'), card('6'), card('9')]), { total: 16, soft: false });
    assert.deepEqual(handValue([card('A'), card('A'), card('9')]), { total: 21, soft: true });
  });

  it('requires all seats to bet before dealing', () => {
    const game = createGame({
      gameId: 'table',
      matchId: 1,
      players: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }],
      deck: drawDeck(card('10'), card('7'), card('6'), card('9'), card('10'), card('8')),
    });
    placeBet(game, 'a', 100);
    assert.equal(game.phase, 'BETTING');
    placeBet(game, 'b', 100);
    assert.equal(game.phase, 'PLAYING');
  });

  it('conceals the dealer hole card until the hand resolves', () => {
    const game = onePlayerGame([card('10'), card('7'), card('6'), card('9')]);
    placeBet(game, 'alice', 100);
    const view = projectForPlayer(game, 'alice', 25);
    assert.equal(view.dealer.cards.length, 1);
    assert.equal(view.dealer.holeCardHidden, true);
    assert.equal(view.serverTimeMs, 25);
  });

  it('pays a natural blackjack at 3:2', () => {
    const game = onePlayerGame([card('A'), card('K'), card('9'), card('7'), card('2')]);
    placeBet(game, 'alice', 100, 2);
    assert.equal(game.phase, 'COMPLETE');
    assert.equal(game.players[0].chips, 1150);
    assert.equal(projectForPlayer(game, 'alice').players[0].hands[0].result, 'Blackjack');
  });

  it('pushes a player natural against a dealer natural', () => {
    const game = onePlayerGame([card('A'), card('K'), card('A'), card('10')]);
    placeBet(game, 'alice', 100);
    assert.equal(game.phase, 'COMPLETE');
    assert.equal(game.players[0].chips, 1000);
    assert.equal(projectForPlayer(game, 'alice').players[0].hands[0].result, 'Push');
  });

  it('lets the dealer hit soft 17 and stand on hard 17', () => {
    const soft = onePlayerGame([card('10'), card('7'), card('A'), card('6'), card('2')]);
    placeBet(soft, 'alice', 100);
    act(soft, 'alice', 'stand');
    assert.deepEqual(soft.dealer.cards.map((item) => item.rank), ['A', '6', '2']);

    const hard = onePlayerGame([card('10'), card('7'), card('10'), card('7'), card('2')]);
    placeBet(hard, 'alice', 100);
    act(hard, 'alice', 'stand');
    assert.deepEqual(hard.dealer.cards.map((item) => item.rank), ['10', '7']);
  });

  it('doubles exactly once, draws one card, and ends that hand', () => {
    const game = onePlayerGame([card('5'), card('6'), card('10'), card('7'), card('9')]);
    placeBet(game, 'alice', 100);
    assert.deepEqual(legalActions(game, 'alice'), ['hit', 'stand', 'double']);
    act(game, 'alice', 'double');
    assert.equal(game.players[0].hands[0].wager, 200);
    assert.equal(game.players[0].hands[0].cards.length, 3);
    assert.equal(game.players[0].hands[0].stood, true);
    assert.equal(game.phase, 'COMPLETE');
  });

  it('splits matching ranks into separate wagers', () => {
    const game = onePlayerGame([
      card('8'), card('8'), card('5'), card('10'), card('2'), card('3'), card('10'), card('8'),
    ]);
    placeBet(game, 'alice', 100);
    assert.ok(legalActions(game, 'alice').includes('split'));
    act(game, 'alice', 'split');
    assert.equal(game.players[0].hands.length, 2);
    assert.deepEqual(game.players[0].hands.map((hand) => hand.cards.map((item) => item.rank)), [['8', '2'], ['8', '3']]);
    assert.equal(game.players[0].chips, 800);
  });

  it('rejects invalid bet sizes and actions out of turn', () => {
    const game = onePlayerGame([card('10'), card('7'), card('6'), card('9')]);
    assert.throws(() => placeBet(game, 'alice', 11), /INVALID_BET/);
    placeBet(game, 'alice', 100);
    assert.throws(() => act(game, 'nobody', 'hit'), /ILLEGAL_ACTION/);
  });
});
