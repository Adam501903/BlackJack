import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  act,
  Card,
  createGame,
  createShuffledDeck,
  continuePracticeRound,
  expireTurn,
  handValue,
  leaveGame,
  pausedSince,
  resumeGame,
  legalActions,
  placeBet,
  playersDueToAct,
  projectForPlayer,
  refreshDeadline,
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

  // Deal order: a, a, b, b, c, c, dealer, dealer. a and b lose with 16, c wins with 19 against the dealer's 18.
  const table = () => createGame({
    gameId: 'table',
    matchId: 2,
    players: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }, { id: 'c', name: 'C' }],
    practiceMode: true,
    elimination: true,
    deck: drawDeck(card('10'), card('6'), card('10'), card('6'), card('10'), card('9'), card('10'), card('8')),
  });

  it('busts out broke players who then spectate while the rest keep playing', () => {
    const game = table();
    game.players[0].chips = 10;
    for (const [id, bet] of [['a', 10], ['b', 100], ['c', 100]] as const) placeBet(game, id, bet);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    assert.equal(game.phase, 'COMPLETE');
    assert.equal(game.players[0].out, 'busted');
    assert.equal(game.gameOver, undefined);
    assert.throws(() => continuePracticeRound(game, 'a'), /ELIMINATED/);
    assert.throws(() => restartPractice(game, 'a'), /ELIMINATED/);

    continuePracticeRound(game, 'b');
    assert.equal(game.phase, 'COMPLETE', 'waits until every active player is ready');
    assert.equal(projectForPlayer(game, 'c').players[1].ready, true);
    continuePracticeRound(game, 'c');
    assert.equal(game.phase, 'BETTING', 'the busted player is not waited for');
    assert.equal(game.players[1].ready, false);
    assert.throws(() => placeBet(game, 'a', 10), /ELIMINATED/);
    // The next hand reshuffles; fix the deck so a dealer blackjack can't end it instantly. Deal order: b, b, c, c, dealer, dealer.
    game.deck = drawDeck(card('10'), card('6'), card('10'), card('9'), card('10'), card('8'));
    placeBet(game, 'b', 10);
    placeBet(game, 'c', 10);
    assert.equal(game.phase, 'PLAYING');
    assert.equal(game.players[0].hands.length, 0);
    const spectatorView = projectForPlayer(game, 'a');
    assert.equal(spectatorView.players[0].out, 'busted');
    assert.deepEqual(spectatorView.self.legalActions, []);
  });

  it('ends the game when all but one player are busted', () => {
    const game = table();
    game.players[0].chips = 10;
    game.players[1].chips = 10;
    for (const [id, bet] of [['a', 10], ['b', 10], ['c', 100]] as const) placeBet(game, id, bet);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    assert.equal(game.gameOver, true);
    assert.equal(game.winnerId, 'c');
    assert.equal(projectForPlayer(game, 'c').outcome, 'Game over');
    assert.throws(() => continuePracticeRound(game, 'c'), /GAME_OVER/);
  });

  it('lets a player leave mid-turn without ending the table, and ends it when one remains', () => {
    const game = table();
    for (const id of ['a', 'b', 'c']) placeBet(game, id, 100);
    assert.equal(projectForPlayer(game, 'a').currentPlayerId, 'a');
    leaveGame(game, 'a');
    assert.equal(game.players[0].out, 'left');
    assert.deepEqual(projectForPlayer(game, 'b').players.map((player) => player.id), ['b', 'c'], 'the leaver is removed from the table');
    assert.equal(projectForPlayer(game, 'b').currentPlayerId, 'b');

    act(game, 'b', 'stand');
    act(game, 'c', 'stand');
    continuePracticeRound(game, 'b');
    assert.equal(game.phase, 'COMPLETE');
    continuePracticeRound(game, 'c');
    placeBet(game, 'b', 100);
    leaveGame(game, 'c');
    assert.equal(game.gameOver, true);
    assert.equal(game.winnerId, 'b');
    assert.equal(game.players[1].betPlaced, false, 'the winner\'s pending bet is refunded');
  });

  it('starts the next hand when the only unready player leaves', () => {
    const game = table();
    for (const id of ['a', 'b', 'c']) placeBet(game, id, 100);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    continuePracticeRound(game, 'a');
    continuePracticeRound(game, 'b');
    assert.equal(game.phase, 'COMPLETE');
    leaveGame(game, 'c');
    assert.equal(game.phase, 'BETTING');
  });

  it('suspends idle players at the AFK deadline in elimination tables, without others extending it', () => {
    const game = table();
    refreshDeadline(game, 0);
    assert.equal(game.deadlineMs, 30_000);
    placeBet(game, 'a', 100, 1_000);
    placeBet(game, 'b', 100, 2_000);
    refreshDeadline(game, 2_000);
    assert.equal(game.deadlineMs, 30_000, 'other players betting does not extend the idle player\'s deadline');
    assert.deepEqual(playersDueToAct(game), ['c']);
    expireTurn(game, 29_999);
    assert.equal(game.players[2].suspendedAt, undefined);
    expireTurn(game, 30_000);
    assert.equal(game.phase, 'PLAYING', 'the hand deals without the idle player');
    const c = projectForPlayer(game, 'b').players[2];
    assert.equal(c.suspended, true);
    assert.deepEqual([c.chips, c.hands.length], [1000, 0], 'they keep their chips and get no cards');

    refreshDeadline(game, 31_000);
    assert.equal(game.deadlineMs, 61_000);
    expireTurn(game, 61_000);
    assert.equal(projectForPlayer(game, 'b').currentPlayerId, 'b', 'a\'s hand stood');
    assert.equal(game.players[0].hands.length, 1, 'and still plays out against the dealer');

    act(game, 'b', 'stand');
    assert.equal(game.gameOver, undefined, 'suspended players are still in the game');
    continuePracticeRound(game, 'b');
    assert.equal(game.phase, 'BETTING', 'only present players have to continue');
  });

  it('shows everyone the chips a bet was made with, and refuses ones that do not add up', () => {
    const game = table();
    const bad: unknown[] = [{ 25: 3 }, { 25: 4.5 }, { 50: 2 }, { 25: 5, 5: -5 }, [100], 'x', null, { 100: 1, 25: 0 }];
    for (const chips of bad) {
      assert.throws(() => placeBet(game, 'a', 100, 0, chips), /INVALID_BET/, JSON.stringify(chips));
    }
    assert.equal(game.players[0].chips, 1000, 'a refused bet takes nothing');
    placeBet(game, 'a', 100, 0, { 25: 3, 5: 5 });
    assert.deepEqual(projectForPlayer(game, 'b').players[0].betChips, { 25: 3, 5: 5 });
    placeBet(game, 'b', 100);
    assert.equal(projectForPlayer(game, 'a').players[1].betChips, undefined, 'chips are optional');
    placeBet(game, 'c', 100);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    assert.ok(projectForPlayer(game, 'b').players[0].betChips, 'still there for the payout');
    for (const id of ['a', 'b', 'c']) continuePracticeRound(game, id);
    assert.equal(projectForPlayer(game, 'b').players[0].betChips, undefined);
  });

  it('lets a suspended player resume with a full deadline and be dealt in again', () => {
    const game = table();
    refreshDeadline(game, 0);
    placeBet(game, 'a', 100);
    placeBet(game, 'b', 100);
    expireTurn(game, 30_000);
    act(game, 'a', 'stand');
    act(game, 'b', 'stand');
    continuePracticeRound(game, 'a');
    continuePracticeRound(game, 'b');
    refreshDeadline(game, 40_000);
    assert.throws(() => placeBet(game, 'c', 100), /SUSPENDED/);

    resumeGame(game, 'c');
    refreshDeadline(game, 69_000);
    assert.equal(game.deadlineMs, 99_000);
    for (const id of ['a', 'b', 'c']) placeBet(game, id, 100);
    assert.equal(game.players[2].hands[0].cards.length, 2);
  });

  it('pauses when everyone idles, and whoever resumes plays on', () => {
    const game = table();
    refreshDeadline(game, 0);
    expireTurn(game, 30_000);
    refreshDeadline(game, 30_000);
    assert.equal(game.phase, 'BETTING');
    assert.equal(game.gameOver, undefined);
    assert.equal(game.deadlineMs, undefined);
    assert.equal(pausedSince(game), 30_000);

    resumeGame(game, 'b');
    refreshDeadline(game, 50_000);
    assert.equal(pausedSince(game), undefined);
    assert.equal(game.deadlineMs, 80_000);
    placeBet(game, 'b', 100);
    assert.notEqual(game.phase, 'BETTING');
  });

  it('never times out a practice table that started with one player, but still times everyone else', () => {
    const start = (ids: string[], practiceMode: boolean, elimination: boolean) => {
      const game = createGame({ gameId: 'g', matchId: 9, players: ids.map((id) => ({ id, name: id })), practiceMode, elimination });
      refreshDeadline(game, 0);
      return game;
    };
    for (const elimination of [true, false]) {
      const solo = start(['a'], true, elimination);
      assert.equal(solo.deadlineMs, undefined);
      expireTurn(solo, Number.MAX_SAFE_INTEGER);
      assert.equal(solo.players[0].suspendedAt, undefined);
      placeBet(solo, 'a', 100);
      refreshDeadline(solo, 0);
      assert.equal(solo.deadlineMs, undefined, 'nor once the hand is dealt');
    }
    assert.equal(start(['a'], false, false).deadlineMs, 30_000, 'one-player platform matches keep the timer');

    const shrunk = start(['a', 'b', 'c'], true, true);
    leaveGame(shrunk, 'c');
    refreshDeadline(shrunk, 0);
    assert.equal(shrunk.deadlineMs, 30_000, 'a table that started with more players keeps it');
  });

  it('acts for idle players in one-deal matches instead of suspending them', () => {
    const game = createGame({
      gameId: 'platform',
      matchId: 3,
      players: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }],
      turnTimeoutMs: 45_000,
      deck: drawDeck(card('10'), card('6'), card('10'), card('7'), card('10'), card('9')),
    });
    refreshDeadline(game, 0);
    assert.equal(game.deadlineMs, 45_000);
    expireTurn(game, 45_000);
    assert.equal(game.phase, 'PLAYING');
    assert.deepEqual(game.players.map((player) => player.hands[0].wager), [10, 10], 'both were auto-bet the minimum');
    refreshDeadline(game, 45_000);
    expireTurn(game, 90_000);
    assert.equal(projectForPlayer(game, 'a').currentPlayerId, 'b', 'the idle player auto-stood');
    assert.equal(game.players[0].out, undefined);
  });

  it('reports each hand\'s own result separately from the whole-game total', () => {
    const game = table();
    for (const id of ['a', 'b', 'c']) placeBet(game, id, 100);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    // Hand 1: a and b lose 100 with 16; c wins 100 with 19 against the dealer's 18.
    assert.deepEqual(projectForPlayer(game, 'a').players.map((player) => player.roundNet), [-100, -100, 100]);
    for (const id of ['a', 'b', 'c']) continuePracticeRound(game, id);
    game.deck = drawDeck(card('10'), card('9'), card('10'), card('6'), card('10'), card('6'), card('10'), card('8'));
    for (const id of ['a', 'b', 'c']) placeBet(game, id, 50);
    for (const id of ['a', 'b', 'c']) act(game, id, 'stand');
    // Hand 2: a wins 50, b and c lose 50.
    const view = projectForPlayer(game, 'a');
    assert.deepEqual(view.players.map((player) => player.roundNet), [50, -50, -50]);
    assert.deepEqual(view.players.map((player) => player.netPoints), [-50, -150, 50], 'netPoints still totals the game');
  });

  it('opens a second shuffled deck only once the first is used up', () => {
    // Only 5 cards left: the deal takes 4, the first hit takes the 5th, the next hit needs a new deck.
    // That card is random, so the player holds 9: no card makes 21, which would end the hand and let the dealer draw.
    const game = onePlayerGame([card('5'), card('2'), card('9'), card('7'), card('2')]);
    placeBet(game, 'alice', 100);
    act(game, 'alice', 'hit');
    assert.deepEqual(game.players[0].hands[0].cards.map((dealt) => dealt.rank), ['5', '2', '2'], 'the first deck is used first');
    assert.equal(game.deck.length, 0);
    act(game, 'alice', 'hit');
    assert.equal(game.players[0].hands[0].cards.length, 4);
    assert.equal(game.deck.length, 51, 'a full second deck was opened and one card drawn from it');
  });

  it('never repeats a card while the first deck lasts', () => {
    // Five players split and hit as long as they can; every card dealt from the first deck must be unique.
    const game = createGame({
      gameId: 'long-hand',
      matchId: 9,
      players: ['a', 'b', 'c', 'd', 'e'].map((id) => ({ id, name: id })),
    });
    for (const player of game.players) placeBet(game, player.id, 100);
    const seen = () => [
      ...game.players.flatMap((player) => player.hands.flatMap((hand) => hand.cards)),
      ...game.dealer.cards,
    ].map((dealt) => `${dealt.rank}-${dealt.suit}`);
    while (game.phase === 'PLAYING' && game.deck.length > 0) {
      const current = game.players[game.currentSeat].id;
      const actions = legalActions(game, current);
      act(game, current, actions.includes('split') ? 'split' : 'hit');
      if (game.deck.length > 0) assert.equal(new Set(seen()).size, seen().length, 'no duplicates from a single deck');
    }
  });
});

