import { randomInt } from 'node:crypto';

export type Suit = 'clubs' | 'diamonds' | 'hearts' | 'spades';
export type Rank = 'A' | '2' | '3' | '4' | '5' | '6' | '7' | '8' | '9' | '10' | 'J' | 'Q' | 'K';
export type Phase = 'BETTING' | 'PLAYING' | 'DEALER' | 'COMPLETE';
export type ActionKind = 'hit' | 'stand' | 'double' | 'split';

export interface Card {
  readonly suit: Suit;
  readonly rank: Rank;
}

/** How many chips of each value, e.g. `{ "25": 3, "5": 5 }`. */
export type ChipCounts = Record<string, number>;

const CHIP_VALUES: readonly string[] = ['500', '100', '25', '5', '1'];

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
  /** Chips won or lost over the whole game (chips minus the starting 1,000). */
  netPoints: number;
  /** Chips at the start of the current hand, so the hand's own result can be shown. */
  roundStartChips: number;
  /** Pressed continue after a finished hand; the next hand deals once every active player is ready. */
  ready: boolean;
  /** The chips the player put down for their bet, so every client shows the same ones. Amounts never depend on it. */
  betChips?: ChipCounts;
  /** Set once a multiplayer player can no longer play: busted (out of chips) or left. They may still spectate. */
  out?: 'busted' | 'left';
  /** Epoch ms when an elimination player went idle. They keep their seat and chips but are skipped until they resume. */
  suspendedAt?: number;
}

export interface GameState {
  readonly gameId: string;
  readonly matchId: number;
  readonly practiceMode: boolean;
  /** Lobby games: broke players are knocked out (no refill) and the game ends when at most one player is left (none, solo). */
  readonly elimination: boolean;
  /** Max time a player who is due to act may stay idle (configurable per game; default 30 s). */
  readonly turnTimeoutMs: number;
  /** Absolute epoch ms when the players currently due to act time out; absent when nobody is due. */
  deadlineMs?: number;
  /** Identifies the current wait so the deadline restarts only when the wait changes. */
  deadlineKey?: string;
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
  gameOver?: boolean;
  winnerId?: string;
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
  /** Chips won or lost in the current hand only. */
  readonly roundNet: number;
  readonly ready: boolean;
  readonly out?: 'busted' | 'left';
  readonly suspended?: true;
  readonly betChips?: ChipCounts;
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
  readonly turnDeadlineMs?: number;
  readonly gameOver: boolean;
  readonly winnerId?: string;
}

export interface RandomSource {
  int(maxExclusive: number): number;
}

export const systemRandom: RandomSource = { int: (maxExclusive) => randomInt(maxExclusive) };

export const DEFAULT_TURN_TIMEOUT_MS = 30_000;
/** Extra time on a new game's first deadline, so players can load the table before they can be timed out. */
export const FIRST_CONNECT_GRACE_MS = 30_000;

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
  elimination?: boolean;
  turnTimeoutMs?: number;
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
    elimination: input.elimination ?? false,
    turnTimeoutMs: input.turnTimeoutMs ?? DEFAULT_TURN_TIMEOUT_MS,
    revision: 0,
    phase: 'BETTING',
    players: input.players.map((player) => ({
      id: player.id,
      name: player.name,
      hands: [],
      chips: 1000,
      betPlaced: false,
      netPoints: 0,
      roundStartChips: 1000,
      ready: false,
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
    delete player.betChips;
    player.ready = false;
    player.roundStartChips = player.chips;
  }
}

export function continuePracticeRound(state: GameState, playerId: string): void {
  if (!state.practiceMode) throw new Error('NOT_PRACTICE');
  if (state.phase !== 'COMPLETE') throw new Error('NOT_COMPLETE');
  if (state.gameOver) throw new Error('GAME_OVER');
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.out) throw new Error('ELIMINATED');
  if (player.suspendedAt !== undefined) throw new Error('SUSPENDED');
  if (player.chips < 10) throw new Error('NOT_BROKE');
  player.ready = true;
  advanceIfAllActed(state, Date.now());
  state.revision += 1;
}

export function restartPractice(state: GameState, playerId: string): void {
  if (!state.practiceMode) throw new Error('NOT_PRACTICE');
  if (state.phase !== 'COMPLETE' && state.phase !== 'BETTING') {
    throw new Error('NOT_COMPLETE');
  }
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  // Multiplayer players who go broke are busted out instead of refilled.
  if (state.elimination || player.out) throw new Error('ELIMINATED');
  if (player.chips >= 10) throw new Error('NOT_BROKE');
  if (state.phase === 'BETTING' && player.betPlaced) throw new Error('BET_ALREADY_PLACED');
  player.chips = 1000;
  player.netPoints = 0;
  player.roundStartChips = 1000;
  if (state.phase === 'COMPLETE') prepareNextRound(state);
  state.revision += 1;
}

/**
 * Every hand starts from one shuffled 52-card deck, so no card repeats. Only if a long hand (many players, splits
 * and hits) uses all of it is a second freshly shuffled deck opened; from then on a card can appear twice.
 */
function draw(state: GameState): Card {
  if (state.deck.length === 0) state.deck = createShuffledDeck();
  return state.deck.pop()!;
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
  if (state.elimination) {
    for (const player of activePlayers(state)) if (player.chips < 10) player.out = 'busted';
  }
  checkGameOver(state, now);
}

/** Players still in the game, including suspended ones. */
function activePlayers(state: GameState): Player[] {
  return state.players.filter((player) => !player.out);
}

/** Active players who are dealt in and waited for. */
function presentPlayers(state: GameState): Player[] {
  return activePlayers(state).filter((player) => player.suspendedAt === undefined);
}

/** Deals once everyone present has bet, or opens betting once everyone present is ready. With nobody present the table pauses. */
function advanceIfAllActed(state: GameState, now: number): void {
  const present = presentPlayers(state);
  if (present.length === 0) return;
  if (state.phase === 'BETTING' && present.every((seat) => seat.betPlaced)) beginPlay(state, now);
  else if (state.phase === 'COMPLETE' && present.every((seat) => seat.ready)) prepareNextRound(state);
}

/** When the last player went idle, if everyone still in the game is suspended; otherwise undefined. */
export function pausedSince(state: GameState): number | undefined {
  const active = activePlayers(state);
  if (state.gameOver || active.length === 0 || presentPlayers(state).length > 0) return undefined;
  return Math.max(...active.map((player) => player.suspendedAt!));
}

/** An idle player keeps their seat and chips; the table stops waiting for them. Unfinished hands stand. */
function suspendPlayer(state: GameState, playerId: string, now: number): void {
  const player = state.players.find((seat) => seat.id === playerId)!;
  player.suspendedAt = now;
  if (state.phase === 'PLAYING') {
    for (const hand of player.hands) finishHand(hand);
    nextHand(state);
    settleAfterPlayers(state, now);
  } else {
    advanceIfAllActed(state, now);
  }
  state.revision += 1;
}

/** A suspended player is back. They are dealt in from the next bet. */
export function resumeGame(state: GameState, playerId: string): void {
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.out) throw new Error('ELIMINATED');
  if (player.suspendedAt === undefined) return;
  delete player.suspendedAt;
  // Between hands the table now waits for them too, so they get a full deadline rather than what is left of this one.
  if (state.phase !== 'PLAYING') delete state.deadlineKey;
  state.revision += 1;
}

/** Between rounds, a multiplayer game ends once at most one player is still in; a solo game once its player is out. */
function checkGameOver(state: GameState, now: number): void {
  if (!state.elimination || state.gameOver) return;
  if (state.phase !== 'BETTING' && state.phase !== 'COMPLETE') return;
  const active = activePlayers(state);
  const multiplayer = state.players.length > 1;
  if (active.length > (multiplayer ? 1 : 0)) return;
  for (const player of active) {
    if (state.phase === 'BETTING' && player.betPlaced) {
      player.chips += player.hands[0].wager;
      player.netPoints = player.chips - 1000;
      player.hands = [];
      player.betPlaced = false;
    }
  }
  state.phase = 'COMPLETE';
  state.gameOver = true;
  // No winnerId means the dealer won (solo player broke, or everyone busted in the same round).
  if (multiplayer && active[0]) state.winnerId = active[0].id;
  state.endedAt = now;
}

/** A multiplayer player leaves (or stops spectating); the rest of the table keeps playing. */
export function leaveGame(state: GameState, playerId: string, now = Date.now()): void {
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.out === 'left') return;
  const wasActive = !player.out;
  player.out = 'left';
  // A busted spectator leaving mid-game changes no play, so it must not invalidate other players' turns.
  if (!wasActive && !state.gameOver) return;
  if (wasActive && !state.gameOver) {
    if (state.phase === 'BETTING') {
      if (player.betPlaced) player.chips += player.hands[0].wager;
      player.hands = [];
      player.betPlaced = false;
      if (activePlayers(state).length > 1) advanceIfAllActed(state, now);
    } else if (state.phase === 'PLAYING') {
      for (const hand of player.hands) finishHand(hand);
      if (state.players[state.currentSeat] === player) {
        nextHand(state);
        settleAfterPlayers(state, now);
      }
    } else if (state.phase === 'COMPLETE') {
      if (activePlayers(state).length > 1) advanceIfAllActed(state, now);
    }
    checkGameOver(state, now);
  }
  state.revision += 1;
}

/** Players the table is currently waiting on. Busted, suspended and departed players are never due. */
export function playersDueToAct(state: GameState): string[] {
  if (state.gameOver) return [];
  const active = presentPlayers(state);
  switch (state.phase) {
    case 'BETTING':
      // Outside elimination, a broke solo player must choose to restart, which is not a timed wait.
      return active.filter((player) => !player.betPlaced && (state.elimination || player.chips >= 10)).map((player) => player.id);
    case 'PLAYING':
      return state.players[state.currentSeat] ? [state.players[state.currentSeat].id] : [];
    case 'COMPLETE':
      return state.elimination ? active.filter((player) => !player.ready).map((player) => player.id) : [];
    default:
      return [];
  }
}

/**
 * Restart the deadline when the wait changes: every move in PLAYING (only the current player acts), and each new
 * betting or ready-up phase. Other players' bets or ready-ups do not extend an idle player's deadline.
 *
 * A practice table that started with one player has no deadline: nobody else is waiting. Players who leave stay in
 * `players`, so a table that started with more keeps its deadline. One-player platform matches keep it too, or an
 * abandoned one would hold its ElBat7a session open forever.
 */
export function refreshDeadline(state: GameState, now: number, extraMs = 0): void {
  const soloPractice = state.practiceMode && state.players.length === 1;
  if (soloPractice || playersDueToAct(state).length === 0) {
    delete state.deadlineMs;
    delete state.deadlineKey;
    return;
  }
  const key = state.phase === 'PLAYING' ? `PLAYING:${state.revision}` : state.phase;
  if (key === state.deadlineKey) return;
  state.deadlineKey = key;
  state.deadlineMs = now + state.turnTimeoutMs + extraMs;
}

/**
 * Apply the AFK policy once the deadline has passed. Elimination tables suspend idle players until they resume.
 * One-deal matches, where a leave cancels the match for everyone, act for them instead: minimum bet, or stand.
 */
export function expireTurn(state: GameState, now: number): void {
  if (state.deadlineMs === undefined || now < state.deadlineMs) return;
  for (const playerId of playersDueToAct(state)) {
    if (state.elimination) {
      suspendPlayer(state, playerId, now);
    } else if (state.phase === 'BETTING') {
      placeBet(state, playerId, 10, now);
    } else if (state.phase === 'PLAYING' && state.players[state.currentSeat]?.id === playerId) {
      act(state, playerId, 'stand', now);
    }
  }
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
  for (const player of presentPlayers(state)) {
    player.hands = [{ cards: [draw(state), draw(state)], wager: player.hands[0].wager, stood: false, doubled: false, split: false, splitAces: false }];
  }
  state.dealer.cards = [draw(state), draw(state)];
  state.currentSeat = 0;
  state.currentHand = -1;
  const dealerNatural = handValue(state.dealer.cards).total === 21;
  if (dealerNatural) {
    for (const player of presentPlayers(state)) finishHand(player.hands[0]);
    state.phase = 'DEALER';
    finishRound(state, now);
    return;
  }
  for (const player of presentPlayers(state)) {
    if (isNatural(player.hands[0])) finishHand(player.hands[0]);
  }
  nextHand(state);
  settleAfterPlayers(state, now);
}

/** Client input: accepted only as known chips that add up to the bet. */
function parseBetChips(chips: unknown, amount: number): ChipCounts {
  if (typeof chips !== 'object' || chips === null || Array.isArray(chips)) throw new Error('INVALID_BET');
  const entries = Object.entries(chips as Record<string, unknown>);
  let total = 0;
  for (const [value, count] of entries) {
    if (!CHIP_VALUES.includes(value) || !Number.isInteger(count) || (count as number) < 1) throw new Error('INVALID_BET');
    total += Number(value) * (count as number);
  }
  if (total !== amount) throw new Error('INVALID_BET');
  return Object.fromEntries(entries) as ChipCounts;
}

export function placeBet(state: GameState, playerId: string, amount: number, now = Date.now(), chips?: unknown): void {
  if (state.phase !== 'BETTING') throw new Error('NOT_BETTING');
  const player = state.players.find((seat) => seat.id === playerId);
  if (!player) throw new Error('NOT_A_PLAYER');
  if (player.out) throw new Error('ELIMINATED');
  if (player.suspendedAt !== undefined) throw new Error('SUSPENDED');
  if (player.betPlaced) throw new Error('BET_ALREADY_PLACED');
  if (!Number.isInteger(amount) || amount < 10 || amount > 500 || amount % 2 !== 0 || amount > player.chips) {
    throw new Error('INVALID_BET');
  }
  const betChips = chips === undefined ? undefined : parseBetChips(chips, amount);
  player.chips -= amount;
  player.betPlaced = true;
  if (betChips) player.betChips = betChips;
  player.hands = [{ cards: [], wager: amount, stood: false, doubled: false, split: false, splitAces: false }];
  advanceIfAllActed(state, now);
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
    players: state.players.filter((player) => player.out !== 'left').map((player) => ({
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
      roundNet: player.chips - player.roundStartChips,
      ready: player.ready,
      ...(player.out ? { out: player.out } : {}),
      ...(player.suspendedAt !== undefined && !player.out ? { suspended: true as const } : {}),
      ...(player.betChips ? { betChips: player.betChips } : {}),
    })),
    dealer: {
      cards: dealerCards,
      ...(hideHoleCard ? {} : { total: handValue(state.dealer.cards).total, soft: handValue(state.dealer.cards).soft }),
      holeCardHidden: hideHoleCard,
    },
    ...(currentPlayer ? { currentPlayerId: currentPlayer.id, currentHandIndex: state.currentHand } : {}),
    ...(state.deadlineMs !== undefined ? { turnDeadlineMs: state.deadlineMs } : {}),
    self: { playerId, legalActions: legalActions(state, playerId) },
    ...(state.phase === 'COMPLETE' ? { outcome: state.gameOver ? 'Game over' : 'Round complete' } : {}),
    gameOver: state.gameOver ?? false,
    ...(state.winnerId ? { winnerId: state.winnerId } : {}),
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
    players: state.players.filter((player) => player.out !== 'left').map((player) => ({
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
      roundNet: player.chips - player.roundStartChips,
      ready: player.ready,
      ...(player.out ? { out: player.out } : {}),
      ...(player.suspendedAt !== undefined && !player.out ? { suspended: true as const } : {}),
      ...(player.betChips ? { betChips: player.betChips } : {}),
    })),
    dealer: {
      cards: dealerCards,
      ...(hideHoleCard ? {} : { total: handValue(state.dealer.cards).total, soft: handValue(state.dealer.cards).soft }),
      holeCardHidden: hideHoleCard,
    },
    ...(currentPlayer ? { currentPlayerId: currentPlayer.id, currentHandIndex: state.currentHand } : {}),
    ...(state.deadlineMs !== undefined ? { turnDeadlineMs: state.deadlineMs } : {}),
    ...(state.phase === 'COMPLETE' ? { outcome: state.gameOver ? 'Game over' : 'Round complete' } : {}),
    gameOver: state.gameOver ?? false,
    ...(state.winnerId ? { winnerId: state.winnerId } : {}),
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
