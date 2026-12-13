import {
  ConnectedSocket,
  MessageBody,
  OnGatewayInit,
  SubscribeMessage,
  WebSocketGateway,
  WebSocketServer,
} from '@nestjs/websockets';
import { BadRequestException, UnauthorizedException } from '@nestjs/common';
import { Server, Socket } from 'socket.io';
import { AuthService } from '../auth/auth.service';
import { getCorsOrigins } from '../config/cors';
import { ActionKind } from '../domain/blackjack';
import { GameService } from './game.service';

interface ClientSocket extends Socket {
  data: { playerId?: string; joinedGameId?: string };
}

@WebSocketGateway({ cors: { origin: getCorsOrigins() } })
export class GameGateway implements OnGatewayInit {
  @WebSocketServer()
  server!: Server;

  constructor(private readonly auth: AuthService, private readonly games: GameService) {}

  afterInit(server: Server): void {
    server.use((client, next) => {
      const token = client.handshake.auth?.token;
      if (typeof token !== 'string') {
        next(new Error('Unauthorized'));
        return;
      }
      void this.auth.verifyToken(token).then(
        (playerId) => {
          client.data.playerId = playerId;
          next();
        },
        () => next(new Error('Unauthorized')),
      );
    });
  }

  @SubscribeMessage('join-game')
  joinGame(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const join = this.validateJoin(body);
    const playerId = client.data.playerId;
    if (!playerId || join.playerId !== playerId) {
      throw new UnauthorizedException('Socket identity mismatch');
    }
    const snapshot = this.games.stateForPlayer(join.gameId, playerId);
    client.data.joinedGameId = join.gameId;
    void client.join(`game:${join.gameId}`);
    return snapshot;
  }

  @SubscribeMessage('reconnect-game')
  reconnectGame(@ConnectedSocket() client: ClientSocket, @MessageBody() body: { gameId?: string; playerId?: string }) {
    return this.joinGame(client, body);
  }

  @SubscribeMessage('leave-game')
  leaveGame(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const playerId = this.requirePlayer(client);
    const gameId = this.requireGame(client);
    if (typeof body !== 'object' || body === null || Array.isArray(body) || (body as Record<string, unknown>).gameId !== gameId) {
      throw new BadRequestException('Leave request is invalid');
    }
    const result = this.games.leave(gameId, playerId);
    const cancelled = result.data.outcome !== 'left';
    if (!cancelled) {
      // Kicked from the table: this socket gets no further updates for the game.
      void client.leave(`game:${gameId}`);
      client.data.joinedGameId = undefined;
      client.emit('player-exited', { playerId, reason: 'ABANDON' });
    }
    for (const [socketId, socket] of this.server.sockets.sockets) {
      if (!socket.rooms.has(`game:${gameId}`)) continue;
      const member = socket as ClientSocket;
      if (member.data.playerId) {
        try {
          const snapshot = this.games.stateForPlayer(gameId, member.data.playerId);
          member.emit('game-state-sync', snapshot);
          if (cancelled) {
            member.emit('game-ended', snapshot);
            member.emit('redirect-to-lobby', { gameId, reason: 'ABANDON' });
          }
        } catch {
          member.emit('error', { code: 'FORBIDDEN', message: 'Game view is unavailable' });
        }
      }
      if (socketId === client.id) member.emit('player-exited', { playerId, reason: 'ABANDON' });
    }
    return result;
  }

  @SubscribeMessage('rematch')
  rematch(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const playerId = this.requirePlayer(client);
    const gameId = this.requireGame(client);
    if (typeof body !== 'object' || body === null || Array.isArray(body) || (body as Record<string, unknown>).gameId !== gameId) {
      throw new BadRequestException('Rematch request is invalid');
    }
    try {
      return { success: true, lobby: this.games.rematch(gameId, playerId) };
    } catch (error) {
      // Ack the failure so the popup can show why (e.g. lobby closed, rematch already started).
      return { success: false, message: error instanceof Error ? error.message : 'Rematch failed' };
    }
  }

  @SubscribeMessage('place-bet')
  placeBet(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const command = this.validateCommand(body, 'bet');
    return this.apply(client, command.actionId, command.expectedRevision, () =>
      this.games.submitBet(this.requireGame(client), this.requirePlayer(client), command.amount, command.actionId, command.expectedRevision));
  }

  @SubscribeMessage('game-action')
  gameAction(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const command = this.validateCommand(body, 'action');
    return this.apply(client, command.actionId, command.expectedRevision, () =>
      this.games.submitAction(this.requireGame(client), this.requirePlayer(client), command.action, command.actionId, command.expectedRevision));
  }

  @SubscribeMessage('continue-game')
  continueGame(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const command = this.validateControlCommand(body);
    return this.apply(client, command.actionId, command.expectedRevision, () =>
      this.games.continuePractice(
        this.requireGame(client),
        this.requirePlayer(client),
        command.actionId,
        command.expectedRevision,
      ));
  }

  @SubscribeMessage('restart-game')
  restartGame(@ConnectedSocket() client: ClientSocket, @MessageBody() body: unknown) {
    const command = this.validateControlCommand(body);
    return this.apply(client, command.actionId, command.expectedRevision, () =>
      this.games.restartPractice(
        this.requireGame(client),
        this.requirePlayer(client),
        command.actionId,
        command.expectedRevision,
      ));
  }

  private apply(client: ClientSocket, actionId: string, _revision: number, transition: () => number) {
    try {
      const revision = transition();
      const gameId = this.requireGame(client);
      for (const [socketId, socket] of this.server.sockets.sockets) {
        if (socket.rooms.has(`game:${gameId}`)) {
          const member = socket as ClientSocket;
          if (member.data.playerId) {
            try {
              const snapshot = this.games.stateForPlayer(gameId, member.data.playerId);
              member.emit('game-state-sync', snapshot);
              if (snapshot.phase === 'COMPLETE' && !snapshot.practiceMode) member.emit('game-ended', snapshot);
            } catch {
              member.emit('error', { code: 'FORBIDDEN', message: 'Game view is unavailable' });
            }
          }
          if (socketId === client.id) member.emit('action-accepted', { actionId, revision });
        }
      }
      return { success: true, actionId, revision };
    } catch (error) {
      client.emit('move-error', { code: 'ILLEGAL_ACTION', message: error instanceof Error ? error.message : 'Action rejected', actionId });
      throw error;
    }
  }

  private requirePlayer(client: ClientSocket): string {
    if (!client.data.playerId) throw new UnauthorizedException('Socket is not authenticated');
    return client.data.playerId;
  }

  private requireGame(client: ClientSocket): string {
    if (!client.data.joinedGameId) throw new UnauthorizedException('Join a game first');
    return client.data.joinedGameId;
  }

  private validateCommand(body: unknown, kind: 'bet' | 'action'): {
    actionId: string;
    expectedRevision: number;
    amount: number;
    action: ActionKind;
  } {
    const envelope = this.validateControlCommand(body);
    if (kind === 'bet') {
      const command = body as Record<string, unknown>;
      if (!Number.isInteger(command.amount) || Number(command.amount) < 10 || Number(command.amount) > 500) {
        throw new BadRequestException('Bet amount is invalid');
      }
      return {
        ...envelope,
        amount: Number(command.amount),
        action: 'hit',
      };
    }
    const command = body as Record<string, unknown>;
    const actions: readonly ActionKind[] = ['hit', 'stand', 'double', 'split'];
    if (typeof command.type !== 'string' || !actions.includes(command.type as ActionKind)) {
      throw new BadRequestException('Game action is invalid');
    }
    return {
      ...envelope,
      amount: 0,
      action: command.type as ActionKind,
    };
  }

  private validateControlCommand(body: unknown): { actionId: string; expectedRevision: number } {
    if (typeof body !== 'object' || body === null || Array.isArray(body)) {
      throw new BadRequestException('Command must be an object');
    }
    const command = body as Record<string, unknown>;
    if (
      typeof command.actionId !== 'string' ||
      command.actionId.length < 8 ||
      command.actionId.length > 80 ||
      !/^[A-Za-z0-9_-]+$/.test(command.actionId) ||
      !Number.isSafeInteger(command.expectedRevision) ||
      Number(command.expectedRevision) < 0
    ) {
      throw new BadRequestException('Command envelope is invalid');
    }
    return {
      actionId: command.actionId,
      expectedRevision: Number(command.expectedRevision),
    };
  }

  private validateJoin(body: unknown): { gameId: string; playerId: string } {
    if (typeof body !== 'object' || body === null || Array.isArray(body)) {
      throw new BadRequestException('Join request must be an object');
    }
    const join = body as Record<string, unknown>;
    if (
      typeof join.gameId !== 'string' ||
      join.gameId.length < 1 ||
      join.gameId.length > 80 ||
      typeof join.playerId !== 'string' ||
      join.playerId.length < 1 ||
      join.playerId.length > 128
    ) {
      throw new BadRequestException('Join request is invalid');
    }
    return { gameId: join.gameId, playerId: join.playerId };
  }
}
