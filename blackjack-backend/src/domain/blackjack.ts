import { randomInt } from 'node:crypto';

export type Suit = 'clubs' | 'diamonds' | 'hearts' | 'spades';
export type Rank = 'A' | '2' | '3' | '4' | '5' | '6' | '7' | '8' | '9' | '10' | 'J' | 'Q' | 'K';
export type Phase = 'BETTING' | 'PLAYING' | 'DEALER' | 'COMPLETE';
export type ActionKind = 'hit' | 'stand' | 'double' | 'split';

export interface Card {
  readonly suit: Suit;
  readonly rank: Rank;
}

export interface Hand {
  cards: Card[];
  wager: number;
  stood: boolean;
  doubled: boolean;
  split: boolean;
  splitAces: boolean;
}

export interface Player {
  readonly id: string;
  readonly name: string;
  hands: Hand[];
  chips: number;
  betPlaced: boolean;
  netPoints: number;
}

export interface GameState {
  readonly gameId: string;
  readonly matchId: number;
  readonly practiceMode: boolean;
  revision: number;
  phase: Phase;
  readonly players: Player[];
  readonly dealer: Hand;
  deck: Card[];
  currentSeat: number;
  currentHand: number;
  readonly allowSpectating: boolean;
  readonly createdAt: number;
  endedAt?: number;
}

export interface PlayerView {
  readonly id: string;
  readonly name: string;
  readonly hands: readonly {
    readonly cards: readonly Card[];
    readonly total: number;
    readonly soft: boolean;
    readonly wager: number;
    readonly stood: boolean;
    readonly doubled: boolean;
    readonly split: boolean;
    readonly result?: string;
  }[];
  readonly chips: number;
  readonly betPlaced: boolean;
  readonly netPoints: number;
}

export interface GameView {
  readonly protocolVersion: 1;
  readonly gameId: string;
  readonly matchId: number;
  readonly practiceMode: boolean;
  readonly revision: number;
  readonly phase: Phase;
  readonly serverTimeMs: number;
  readonly players: readonly PlayerView[];
  readonly dealer: {
    readonly cards: readonly Card[];
    readonly total?: number;
    readonly holeCardHidden: boolean;
    readonly soft?: boolean;
  };
  readonly currentPlayerId?: string;
  readonly currentHandIndex?: number;
  readonly self: {
    readonly playerId: string;
    readonly legalActions: readonly ActionKind[];
  };
  readonly outcome?: string;
}

export interface RandomSource {
  int(maxExclusive: number): number;
}

export const systemRandom: RandomSource = { int: (maxExclusive) => randomInt(maxExclusive) };

const SUITS: readonly Suit[] = ['clubs', 'diamonds', 'hearts', 'spades'];
const RANKS: readonly Rank[] = ['A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K'];

export function createShuffledDeck(random: RandomSource = systemRandom): Card[] {
  const cards: Card[] = [];
  for (const suit of SUITS) {
    for (const rank of RANKS) cards.push({ suit, rank });
  }
  for (let index = cards.length - 1; index > 0; index -= 1) {
    const swapIndex = random.int(index + 1);
    [cards[index], cards[swapIndex]] = [cards[swapIndex], cards[index]];
  }
  return cards;
}

export function handValue(cards: readonly Card[]): { total: number; soft: boolean } {
  let total = 0;
  let aces = 0;
  for (const card of cards) {
    if (card.rank === 'A') {
      total += 11;
      aces += 1;
    } else {
      total += card.rank === 'J' || card.rank === 'Q' || card.rank === 'K' ? 10 : Number(card.rank);
    }
  }
  while (total > 21 && aces > 0) {
    total -= 10;
    aces -= 1;
  }
  return { total, soft: aces > 0 };
}

export function isNatural(hand: Hand): boolean {
  return !hand.split && hand.cards.length === 2 && handValue(hand.cards).total === 21;
}

export function isBust(hand: Hand): boolean {
  return handValue(hand.cards).total > 21;
}

export function createGame(input: {
  gameId: string;
  matchId: number;
  players: readonly { id: string; name: string }[];
  allowSpectating?: boolean;
  practiceMode?: boolean;
  now?: number;
  deck?: Card[];
}): GameState {
  if (!Number.isInteger(input.matchId) || input.matchId < 1) throw new Error('INVALID_MATCH_ID');
  if (input.players.length < 1 || input.players.length > 5) throw new Error('INVALID_PLAYER_COUNT');
  const ids = new Set(input.players.map((player) => player.id));
  if (ids.size !== input.players.length || input.players.some((player) => !player.id.trim() || !player.name.trim())) {
    throw new Error('INVALID_ROSTER');
  }
  return {
    gameId: input.gameId,
    matchId: input.matchId,
    practiceMode: input.practiceMode ?? false,
    revision: 0,
    phase: 'BETTING',
    players: input.players.map((player) => ({
      id: player.id,
      name: player.name,
      hands: [],
      chips: 1000,
      betPlaced: false,
      netPoints: 0,
    })),
    dealer: { cards: [], wager: 0, stood: false, doubled: false, split: false, splitAces: false },
    deck: input.deck ?? createShuffledDeck(),
    currentSeat: 0,
    currentHand: 0,
    allowSpectating: input.allowSpectating ?? false,
    createdAt: input.now ?? Date.now(),
  };
}

function prepareNextRound(state: GameState): void {
  state.phase = 'BETTING';
  state.deck = createShuffledDeck();
  state.dealer.cards = [];
  state.dealer.wager = 0;
  state.dealer.stood = false;
  state.dealer.doubled = false;
  state.dealer.split = false;
  state.dealer.splitAces = false;
  state.currentSeat = 0;
  state.currentHand = 0;
  delete state.endedAt;
  for (const player of state.players) {
    player.hands = [];
    player.betPlaced = false;
  }
}

export function continuePracticeRound(state: GameState, playerId: string): void {
  if (!state.practiceMode) throw new Error('NOT_PRACTICE');
  if (state.phase !== 'COMPLETE') throw new Error('NOT_COMPLETE');
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.chips < 10) throw new Error('NOT_BROKE');
  prepareNextRound(state);
  state.revision += 1;
}

export function restartPractice(state: GameState, playerId: string): void {
  if (!state.practiceMode) throw new Error('NOT_PRACTICE');
  if (state.phase !== 'COMPLETE' && state.phase !== 'BETTING') {
    throw new Error('NOT_COMPLETE');
  }
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.chips >= 10) throw new Error('NOT_BROKE');
  if (state.phase === 'BETTING' && player.betPlaced) throw new Error('BET_ALREADY_PLACED');
  player.chips = 1000;
  player.netPoints = 0;
  if (state.phase === 'COMPLETE') prepareNextRound(state);
  state.revision += 1;
}

function draw(state: GameState): Card {
  const card = state.deck.pop();
  if (!card) throw new Error('DECK_EXHAUSTED');
  return card;
}

function finishHand(hand: Hand): void {
  hand.stood = true;
}

function naturalOrBust(hand: Hand): boolean {
  return isBust(hand) || handValue(hand.cards).total === 21 || isNatural(hand);
}

function nextHand(state: GameState): void {
  let seat = state.currentSeat;
  let startHand = state.currentHand + 1;
  while (seat < state.players.length) {
    const player = state.players[seat];
    const handIndex = player.hands.findIndex((hand, index) => index >= startHand && !hand.stood);
    if (handIndex >= 0) {
      state.currentSeat = seat;
      state.currentHand = handIndex;
      state.phase = 'PLAYING';
      return;
    }
    seat += 1;
    startHand = 0;
  }
  state.phase = 'DEALER';
}

function finishRound(state: GameState, now: number): void {
  const dealerTotal = handValue(state.dealer.cards).total;
  const dealerNatural = isNatural(state.dealer);
  const dealerBust = dealerTotal > 21;
  for (const player of state.players) {
    for (const hand of player.hands) {
      const total = handValue(hand.cards).total;
      let returned = 0;
      if (dealerNatural) {
        if (isNatural(hand)) returned = hand.wager;
      } else if (isNatural(hand)) {
        returned = hand.wager * 5 / 2;
      } else if (!isBust(hand) && (dealerBust || total > dealerTotal)) {
        returned = hand.wager * 2;
      } else if (!isBust(hand) && total === dealerTotal) {
        returned = hand.wager;
      }
      player.chips += returned;
      player.netPoints = player.chips - 1000;
    }
  }
  state.phase = 'COMPLETE';
  state.endedAt = now;
}

function settleAfterPlayers(state: GameState, now: number): void {
  if (state.phase !== 'DEALER') return;
  while (handValue(state.dealer.cards).total < 17 || (handValue(state.dealer.cards).total === 17 && handValue(state.dealer.cards).soft)) {
    state.dealer.cards.push(draw(state));
  }
  state.dealer.stood = true;
  finishRound(state, now);
}

function beginPlay(state: GameState, now: number): void {
  for (const player of state.players) {
    player.hands = [{ cards: [draw(state), draw(state)], wager: player.hands[0].wager, stood: false, doubled: false, split: false, splitAces: false }];
  }
  state.dealer.cards = [draw(state), draw(state)];
  state.currentSeat = 0;
  state.currentHand = -1;
  const dealerNatural = handValue(state.dealer.cards).total === 21;
  if (dealerNatural) {
    for (const player of state.players) finishHand(player.hands[0]);
    state.phase = 'DEALER';
    finishRound(state, now);
    return;
  }
  for (const player of state.players) {
    if (isNatural(player.hands[0])) finishHand(player.hands[0]);
  }
  nextHand(state);
  settleAfterPlayers(state, now);
}

export function placeBet(state: GameState, playerId: string, amount: number, now = Date.now()): void {
  if (state.phase !== 'BETTING') throw new Error('NOT_BETTING');
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.betPlaced) throw new Error('BET_ALREADY_PLACED');
  if (!Number.isInteger(amount) || amount < 10 || amount > 500 || amount % 2 !== 0 || amount > player.chips) {
    throw new Error('INVALID_BET');
  }
  player.chips -= amount;
  player.betPlaced = true;
  player.hands = [{ cards: [], wager: amount, stood: false, doubled: false, split: false, splitAces: false }];
  if (state.players.every((seat) => seat.betPlaced)) beginPlay(state, now);
  state.revision += 1;
}

export function legalActions(state: GameState, playerId: string): ActionKind[] {
  if (state.phase !== 'PLAYING' || state.players[state.currentSeat]?.id !== playerId) return [];
  const player = state.players[state.currentSeat];
  const hand = player.hands[state.currentHand];
  if (!hand || hand.stood) return [];
  const actions: ActionKind[] = ['hit', 'stand'];
  if (hand.cards.length === 2 && player.chips >= hand.wager) actions.push('double');
  if (
    hand.cards.length === 2 &&
    player.hands.length < 4 &&
    player.chips >= hand.wager &&
    hand.cards[0].rank === hand.cards[1].rank &&
    !hand.splitAces
  ) actions.push('split');
  return actions;
}

export function act(state: GameState, playerId: string, action: ActionKind, now = Date.now()): void {
  const actions = legalActions(state, playerId);
  if (!actions.includes(action)) throw new Error('ILLEGAL_ACTION');
  const player = state.players[state.currentSeat];
  const hand = player.hands[state.currentHand];
  if (action === 'hit') {
    hand.cards.push(draw(state));
    if (naturalOrBust(hand)) {
      finishHand(hand);
      nextHand(state);
      settleAfterPlayers(state, now);
    }
  } else if (action === 'stand') {
    finishHand(hand);
    nextHand(state);
    settleAfterPlayers(state, now);
  } else if (action === 'double') {
    player.chips -= hand.wager;
    hand.wager *= 2;
    hand.doubled = true;
    hand.cards.push(draw(state));
    finishHand(hand);
    nextHand(state);
    settleAfterPlayers(state, now);
  } else {
    const [first, second] = hand.cards;
    const splitAces = first.rank === 'A';
    player.chips -= hand.wager;
    const left: Hand = { cards: [first, draw(state)], wager: hand.wager, stood: false, doubled: false, split: true, splitAces };
    const right: Hand = { cards: [second, draw(state)], wager: hand.wager, stood: false, doubled: false, split: true, splitAces };
    if (splitAces) {
      finishHand(left);
      finishHand(right);
    } else {
      if (naturalOrBust(left)) finishHand(left);
      if (naturalOrBust(right)) finishHand(right);
    }
    player.hands.splice(state.currentHand, 1, left, right);
    if (left.stood) nextHand(state);
    settleAfterPlayers(state, now);
  }
  state.revision += 1;
}

export function projectForPlayer(state: GameState, playerId: string, now = Date.now()): GameView {
  const self = state.players.find((player) => player.id === playerId);
  if (!self) throw new Error('NOT_A_PLAYER');
  const hideHoleCard = state.phase === 'PLAYING' || state.phase === 'BETTING';
  const dealerCards = hideHoleCard ? state.dealer.cards.slice(0, 1) : state.dealer.cards;
  const currentPlayer = state.phase === 'PLAYING' ? state.players[state.currentSeat] : undefined;
  return {
    protocolVersion: 1,
    gameId: state.gameId,
    matchId: state.matchId,
    practiceMode: state.practiceMode,
    revision: state.revision,
    phase: state.phase,
    serverTimeMs: now,
    players: state.players.map((player) => ({
      id: player.id,
      name: player.name,
      hands: player.hands.map((hand) => ({
        cards: hand.cards,
        total: handValue(hand.cards).total,
        soft: handValue(hand.cards).soft,
        wager: hand.wager,
        stood: hand.stood,
        doubled: hand.doubled,
        split: hand.split,
        ...(state.phase === 'COMPLETE' ? { result: describeResult(hand, state.dealer) } : {}),
      })),
      chips: player.chips,
      betPlaced: player.betPlaced,
      netPoints: player.netPoints,
    })),
    dealer: {
      cards: dealerCards,
      ...(hideHoleCard ? {} : { total: handValue(state.dealer.cards).total, soft: handValue(state.dealer.cards).soft }),
      holeCardHidden: hideHoleCard,
    },
    ...(currentPlayer ? { currentPlayerId: currentPlayer.id, currentHandIndex: state.currentHand } : {}),
    self: { playerId, legalActions: legalActions(state, playerId) },
    ...(state.phase === 'COMPLETE' ? { outcome: 'Round complete' } : {}),
  };
}

export function projectForSpectator(state: GameState, now = Date.now()): Omit<GameView, 'self'> & { self?: never } {
  const hideHoleCard = state.phase === 'PLAYING' || state.phase === 'BETTING';
  const dealerCards = hideHoleCard ? state.dealer.cards.slice(0, 1) : state.dealer.cards;
  const currentPlayer = state.phase === 'PLAYING' ? state.players[state.currentSeat] : undefined;
  return {
    protocolVersion: 1,
    gameId: state.gameId,
    matchId: state.matchId,
    practiceMode: state.practiceMode,
    revision: state.revision,
    phase: state.phase,
    serverTimeMs: now,
    players: state.players.map((player) => ({
      id: player.id,
      name: player.name,
      hands: player.hands.map((hand) => ({
        cards: hand.cards,
        total: handValue(hand.cards).total,
        soft: handValue(hand.cards).soft,
        wager: hand.wager,
        stood: hand.stood,
        doubled: hand.doubled,
        split: hand.split,
        ...(state.phase === 'COMPLETE' ? { result: describeResult(hand, state.dealer) } : {}),
      })),
      chips: player.chips,
      betPlaced: player.betPlaced,
      netPoints: player.netPoints,
    })),
    dealer: {
      cards: dealerCards,
      ...(hideHoleCard ? {} : { total: handValue(state.dealer.cards).total, soft: handValue(state.dealer.cards).soft }),
      holeCardHidden: hideHoleCard,
    },
    ...(currentPlayer ? { currentPlayerId: currentPlayer.id, currentHandIndex: state.currentHand } : {}),
    ...(state.phase === 'COMPLETE' ? { outcome: 'Round complete' } : {}),
  };
}

function describeResult(hand: Hand, dealer: Hand): string {
  if (isBust(hand)) return 'Bust';
  if (isNatural(hand) && !isNatural(dealer)) return 'Blackjack';
  if (isNatural(dealer)) return isNatural(hand) ? 'Push' : 'Dealer blackjack';
  if (isBust(dealer)) return 'Win';
  const playerTotal = handValue(hand.cards).total;
  const dealerTotal = handValue(dealer.cards).total;
  if (playerTotal > dealerTotal) return 'Win';
  if (playerTotal < dealerTotal) return 'Lose';
  return 'Push';
}
