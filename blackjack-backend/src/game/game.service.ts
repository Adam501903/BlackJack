import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash, randomInt, randomUUID } from 'node:crypto';
import {
  ActionKind,
  act,
  continuePracticeRound,
  createGame,
  GameState,
  leaveGame,
  placeBet,
  projectForPlayer,
  projectForSpectator,
  restartPractice,
} from '../domain/blackjack';
import { InitializeGameDto } from './game.dto';

interface Lobby {
  id: string;
  ownerId: string;
  maxPlayers: number;
  passcode?: string;
  /** Join order; the owner is always the earliest remaining joiner. */
  players: { id: string; name: string }[];
  /** ENDED: its game is over and it waits for the owner's Restart; players' Ready is queued in `ready`. */
  status: 'WAITING' | 'STARTED' | 'ENDED';
  gameId?: string;
  previousGameId?: string;
  ready: string[];
}

@Injectable()
export class GameService {
  private readonly games = new Map<string, GameState>();
  private readonly matchGames = new Map<number, { fingerprint: string; gameId: string }>();
  private readonly actions = new Map<string, { fingerprint: string; revision: number }>();
  private readonly lobbies = new Map<string, Lobby>();

  initialize(
    input: InitializeGameDto,
    practiceMode = false,
    elimination = false,
  ): { success: true; data: { gameId: string; matchId: number } } {
    const ids = input.players.map((player) => player.id);
    if (new Set(ids).size !== ids.length) throw new ConflictException('Player IDs must be unique');
    if (input.allowSpectating === true) throw new ConflictException('Spectator access is not available');
    if (input.gameConfig && Object.keys(input.gameConfig).length > 0) {
      throw new ConflictException('Unsupported Blackjack configuration');
    }
    const normalized = {
      players: input.players.map(({ id, name }) => ({ id, name })),
      allowSpectating: input.allowSpectating ?? false,
      practiceMode,
      elimination,
    };
    const fingerprint = createHash('sha256').update(JSON.stringify(normalized)).digest('hex');
    const existing = this.matchGames.get(input.matchId);
    if (existing) {
      if (existing.fingerprint !== fingerprint) throw new ConflictException('Match was initialized with a different roster');
      return { success: true, data: { gameId: existing.gameId, matchId: input.matchId } };
    }
    const gameId = randomUUID();
    const game = createGame({
      gameId,
      matchId: input.matchId,
      players: normalized.players,
      allowSpectating: normalized.allowSpectating,
      practiceMode,
      elimination,
    });
    this.games.set(gameId, game);
    this.matchGames.set(input.matchId, { fingerprint, gameId });
    return { success: true, data: { gameId, matchId: input.matchId } };
  }

  listLobbies() {
    return {
      lobbies: [...this.lobbies.values()]
        .filter((lobby) => lobby.status === 'WAITING')
        .map((lobby) => this.lobbyView(lobby)),
    };
  }

  createLobby(playerId: string, name: string, maxPlayers: number, isPrivate = false) {
    const lobby: Lobby = {
      id: randomUUID(),
      ownerId: playerId,
      maxPlayers,
      passcode: isPrivate ? randomInt(10000).toString().padStart(4, '0') : undefined,
      players: [{ id: playerId, name }],
      status: 'WAITING',
      ready: [],
    };
    this.lobbies.set(lobby.id, lobby);
    // Only the creator ever receives the passcode, so they can share it.
    return { ...this.lobbyView(lobby), ...(lobby.passcode ? { passcode: lobby.passcode } : {}) };
  }

  getLobby(lobbyId: string) {
    return this.lobbyView(this.getLobbyRecord(lobbyId));
  }

  joinLobby(lobbyId: string, playerId: string, name: string, passcode?: string) {
    const lobby = this.getLobbyRecord(lobbyId);
    // shortcut: no attempt limit, so a 4-digit code is brute-forceable; add rate limiting before production.
    if (lobby.passcode && passcode !== lobby.passcode) throw new ForbiddenException('Incorrect lobby passcode');
    if (lobby.status !== 'WAITING') throw new ConflictException('This lobby has already started');
    const existing = lobby.players.find((player) => player.id === playerId);
    if (existing) return this.lobbyView(lobby);
    if (lobby.players.length >= lobby.maxPlayers) throw new ConflictException('This lobby is full');
    lobby.players.push({ id: playerId, name });
    return this.lobbyView(lobby);
  }

  startLobby(lobbyId: string, playerId: string) {
    const lobby = this.getLobbyRecord(lobbyId);
    if (lobby.ownerId !== playerId) throw new ForbiddenException('Only the lobby creator can start this game');
    if (lobby.status !== 'WAITING') return this.lobbyView(lobby);
    const matchId = Date.now() * 1000 + randomInt(1000);
    const game = this.initialize({
      matchId,
      players: lobby.players,
      allowSpectating: false,
      gameConfig: {},
    }, true, true);
    lobby.status = 'STARTED';
    lobby.gameId = game.data.gameId;
    return this.lobbyView(lobby);
  }

  leaveLobby(lobbyId: string, playerId: string) {
    const lobby = this.getLobbyRecord(lobbyId);
    const index = lobby.players.findIndex((player) => player.id === playerId);
    if (index >= 0) lobby.players.splice(index, 1);
    lobby.ready = lobby.ready.filter((id) => id !== playerId);
    if (lobby.players.length === 0) {
      this.lobbies.delete(lobbyId);
      return { success: true, deleted: true };
    }
    // Players stay in join order, so the earliest remaining joiner inherits ownership.
    if (lobby.ownerId === playerId) {
      lobby.ownerId = lobby.players[0].id;
      // A new owner who already pressed Ready is waiting in the lobby, where there is no Restart button: restart for them.
      if (lobby.status === 'ENDED' && lobby.ready.includes(lobby.ownerId)) this.restartLobby(lobby);
    }
    return this.lobbyView(lobby);
  }

  /** Player-initiated exit: lobby tables kick the leaver and keep going; other games are cancelled as before. */
  leave(gameId: string, playerId: string) {
    const game = this.getGame(gameId);
    if (!game.elimination) return this.abandon(gameId, playerId, 'ABANDON');
    try {
      leaveGame(game, playerId);
    } catch (error) {
      this.throwRuleError(error);
    }
    const lobby = this.lobbyForGame(gameId);
    if (lobby?.players.some((player) => player.id === playerId)) this.leaveLobby(lobby.id, playerId);
    this.endLobbyIfOver(game);
    return {
      success: true,
      ended: game.gameOver ?? false,
      gameEnded: game.gameOver ?? false,
      redirectToLobby: false,
      data: { gameId, reason: 'ABANDON', outcome: 'left' },
    };
  }

  /**
   * Game over: the owner's Restart reopens the lobby with themselves plus everyone who already pressed Ready;
   * anyone else's Ready queues them, or joins them directly once the lobby is open again.
   */
  rematch(gameId: string, playerId: string) {
    const game = this.getGame(gameId);
    if (!game.gameOver) throw new ConflictException('The game is not over');
    if (!game.players.some((player) => player.id === playerId && player.out !== 'left')) {
      throw new ForbiddenException('Player is not part of this match');
    }
    const lobby = this.lobbyForGame(gameId);
    if (!lobby) throw new NotFoundException('Lobby not found');
    if (lobby.status === 'STARTED') throw new ConflictException('The rematch has already started');
    const inRoster = lobby.players.some((player) => player.id === playerId);
    if (lobby.status === 'ENDED') {
      if (!inRoster) throw new ForbiddenException('Player is not part of this lobby');
      if (lobby.ownerId === playerId) {
        this.restartLobby(lobby);
      } else if (!lobby.ready.includes(playerId)) {
        lobby.ready.push(playerId);
      }
    } else if (!inRoster) {
      if (lobby.players.length >= lobby.maxPlayers) throw new ConflictException('This lobby is full');
      lobby.players.push({ id: playerId, name: game.players.find((player) => player.id === playerId)!.name });
    }
    return this.lobbyView(lobby);
  }

  stateForPlayer(gameId: string, playerId: string) {
    const game = this.getGame(gameId);
    const player = game.players.find((seat) => seat.id === playerId);
    if (!player) throw new ForbiddenException('Player is not part of this match');
    if (player.out === 'left') throw new ForbiddenException('You left this table');
    const lobby = this.lobbyForGame(gameId);
    return { ...projectForPlayer(game, playerId), ...(lobby ? { ownerId: lobby.ownerId } : {}) };
  }

  stateForSpectator(gameId: string) {
    const game = this.getGame(gameId);
    if (!game.allowSpectating) throw new ForbiddenException('Spectating is not enabled');
    return projectForSpectator(game);
  }

  submitBet(gameId: string, playerId: string, amount: number, actionId: string, expectedRevision: number): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: 'bet', amount }, (game) => {
      placeBet(game, playerId, amount);
    }, false);
  }

  submitAction(gameId: string, playerId: string, action: ActionKind, actionId: string, expectedRevision: number): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: action }, (game) => {
      act(game, playerId, action);
    });
  }

  continuePractice(
    gameId: string,
    playerId: string,
    actionId: string,
    expectedRevision: number,
  ): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: 'continue' }, (game) => {
      continuePracticeRound(game, playerId);
    }, false);
  }

  restartPractice(
    gameId: string,
    playerId: string,
    actionId: string,
    expectedRevision: number,
  ): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: 'restart' }, (game) => {
      restartPractice(game, playerId);
    }, false);
  }

  status(gameId: string): { success: true; rejoinable: boolean; gameEnded: boolean } {
    const game = this.games.get(gameId);
    if (!game) return { success: true, rejoinable: false, gameEnded: true };
    return { success: true, rejoinable: game.phase !== 'COMPLETE', gameEnded: game.phase === 'COMPLETE' };
  }

  abandon(gameId: string, playerId: string, reason: string) {
    const game = this.getGame(gameId);
    if (!game.players.some((player) => player.id === playerId)) throw new ForbiddenException('Player is not part of this match');
    const alreadyComplete = game.phase === 'COMPLETE';
    if (!alreadyComplete) {
      for (const player of game.players) {
        for (const hand of player.hands) player.chips += hand.wager;
        player.netPoints = player.chips - 1000;
      }
      game.phase = 'COMPLETE';
      game.endedAt = Date.now();
      game.revision += 1;
    }
    return {
      success: true,
      ended: true,
      gameEnded: true,
      redirectToLobby: true,
      data: { gameId, reason, outcome: alreadyComplete ? 'already-complete' : 'cancelled' },
    };
  }

  delete(gameId: string): void {
    const game = this.games.get(gameId);
    if (!game) return;
    this.games.delete(gameId);
    this.matchGames.delete(game.matchId);
    for (const key of this.actions.keys()) {
      if (key.startsWith(`${gameId}:`)) this.actions.delete(key);
    }
  }

  private applyAction(
    gameId: string,
    playerId: string,
    actionId: string,
    expectedRevision: number,
    payload: object,
    transition: (game: GameState) => void,
    // Turn actions must match the revision the player saw. Bets and ready-ups are per-player, and the rules
    // already reject them in the wrong phase, so players doing them at the same time must not reject each other.
    requireRevision = true,
  ): number {
    const game = this.getGame(gameId);
    if (!game.players.some((player) => player.id === playerId)) throw new ForbiddenException('Player is not part of this match');
    const key = `${gameId}:${playerId}:${actionId}`;
    const fingerprint = JSON.stringify(payload);
    const prior = this.actions.get(key);
    if (prior) {
      if (prior.fingerprint !== fingerprint) throw new ConflictException('Action ID was reused with a different command');
      return prior.revision;
    }
    if (requireRevision && expectedRevision !== game.revision) throw new ConflictException('Stale game revision');
    try {
      transition(game);
    } catch (error) {
      this.throwRuleError(error);
    }
    this.endLobbyIfOver(game);
    this.actions.set(key, { fingerprint, revision: game.revision });
    return game.revision;
  }

  private throwRuleError(error: unknown): never {
    if (!(error instanceof Error)) throw error;
    switch (error.message) {
      case 'INVALID_BET':
        throw new BadRequestException('Bet amount is invalid');
      case 'NOT_A_PLAYER':
        throw new ForbiddenException('Player is not part of this match');
      case 'NOT_BETTING':
        throw new ConflictException('The table is no longer accepting bets');
      case 'BET_ALREADY_PLACED':
        throw new ConflictException('A bet has already been placed');
      case 'ILLEGAL_ACTION':
        throw new ConflictException('That action is not legal now');
      case 'NOT_PRACTICE':
        throw new ForbiddenException('This action is only available in practice mode');
      case 'NOT_COMPLETE':
        throw new ConflictException('The current hand has not finished');
      case 'NOT_BROKE':
        throw new ConflictException('This player can still bet');
      case 'ELIMINATED':
        throw new ConflictException('This player is out of the game');
      case 'GAME_OVER':
        throw new ConflictException('The game is over');
      default:
        throw error;
    }
  }

  private getGame(gameId: string): GameState {
    const game = this.games.get(gameId);
    if (!game) throw new NotFoundException('Game instance not found');
    return game;
  }

  /** Reopen an ENDED lobby with the owner plus everyone who pressed Ready. */
  private restartLobby(lobby: Lobby) {
    lobby.players = lobby.players.filter((player) => player.id === lobby.ownerId || lobby.ready.includes(player.id));
    lobby.ready = [];
    lobby.status = 'WAITING';
  }

  private endLobbyIfOver(game: GameState) {
    const lobby = this.lobbyForGame(game.gameId);
    if (!game.gameOver || !lobby || lobby.gameId !== game.gameId) return;
    lobby.status = 'ENDED';
    lobby.previousGameId = lobby.gameId;
    lobby.ready = [];
    delete lobby.gameId;
  }

  private lobbyForGame(gameId: string): Lobby | undefined {
    for (const lobby of this.lobbies.values()) {
      if (lobby.gameId === gameId || lobby.previousGameId === gameId) return lobby;
    }
    return undefined;
  }

  private getLobbyRecord(lobbyId: string) {
    const lobby = this.lobbies.get(lobbyId);
    if (!lobby) throw new NotFoundException('Lobby not found');
    return lobby;
  }

  private lobbyView(lobby: Lobby) {
    return {
      id: lobby.id,
      ownerId: lobby.ownerId,
      maxPlayers: lobby.maxPlayers,
      isPrivate: lobby.passcode !== undefined,
      players: lobby.players.map((player) => ({ ...player })),
      status: lobby.status,
      ...(lobby.gameId ? { gameId: lobby.gameId } : {}),
    };
  }
}
