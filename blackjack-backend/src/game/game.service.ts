import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash, randomUUID } from 'node:crypto';
import {
  ActionKind,
  act,
  continuePracticeRound,
  createGame,
  GameState,
  placeBet,
  projectForPlayer,
  projectForSpectator,
  restartPractice,
} from '../domain/blackjack';
import { InitializeGameDto } from './game.dto';

@Injectable()
export class GameService {
  private readonly games = new Map<string, GameState>();
  private readonly matchGames = new Map<number, { fingerprint: string; gameId: string }>();
  private readonly actions = new Map<string, { fingerprint: string; revision: number }>();

  initialize(
    input: InitializeGameDto,
    practiceMode = false,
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
    });
    this.games.set(gameId, game);
    this.matchGames.set(input.matchId, { fingerprint, gameId });
    return { success: true, data: { gameId, matchId: input.matchId } };
  }

  stateForPlayer(gameId: string, playerId: string) {
    const game = this.getGame(gameId);
    if (!game.players.some((player) => player.id === playerId)) throw new ForbiddenException('Player is not part of this match');
    return projectForPlayer(game, playerId);
  }

  stateForSpectator(gameId: string) {
    const game = this.getGame(gameId);
    if (!game.allowSpectating) throw new ForbiddenException('Spectating is not enabled');
    return projectForSpectator(game);
  }

  submitBet(gameId: string, playerId: string, amount: number, actionId: string, expectedRevision: number): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: 'bet', amount }, (game) => {
      placeBet(game, playerId, amount);
    });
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
    });
  }

  restartPractice(
    gameId: string,
    playerId: string,
    actionId: string,
    expectedRevision: number,
  ): number {
    return this.applyAction(gameId, playerId, actionId, expectedRevision, { type: 'restart' }, (game) => {
      restartPractice(game, playerId);
    });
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
    if (expectedRevision !== game.revision) throw new ConflictException('Stale game revision');
    try {
      transition(game);
    } catch (error) {
      this.throwRuleError(error);
    }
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
      default:
        throw error;
    }
  }

  private getGame(gameId: string): GameState {
    const game = this.games.get(gameId);
    if (!game) throw new NotFoundException('Game instance not found');
    return game;
  }
}
