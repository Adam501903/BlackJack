import { Body, Controller, Delete, ForbiddenException, Get, Param, Post, Req, UseGuards } from '@nestjs/common';
import { randomInt } from 'node:crypto';
import { Request } from 'express';
import { InternalAuthGuard } from '../auth/internal-auth.guard';
import { PlayerAuthGuard } from '../auth/player-auth.guard';
import { AbandonDto, ActionDto, DevLaunchDto, InitializeGameDto, PlaceBetDto } from './game.dto';
import { GameService } from './game.service';

interface AuthenticatedRequest extends Request {
  user: { uid: string };
}

@Controller('api/games')
export class GameController {
  constructor(private readonly games: GameService) {}

  @Post('initialize')
  @UseGuards(InternalAuthGuard)
  initialize(@Body() body: InitializeGameDto) {
    return this.games.initialize(body);
  }

  @Post(':gameId/internal-status')
  @UseGuards(InternalAuthGuard)
  internalStatus(@Param('gameId') gameId: string, @Body() _body: Record<string, never>) {
    return this.games.status(gameId);
  }

  @Post(':gameId/internal-abandon')
  @UseGuards(InternalAuthGuard)
  internalAbandon(@Param('gameId') gameId: string, @Body() body: AbandonDto) {
    return this.games.abandon(gameId, body.playerId, body.reason);
  }

  @Delete(':gameId')
  @UseGuards(InternalAuthGuard)
  delete(@Param('gameId') gameId: string, @Body() _body: Record<string, never>) {
    this.games.delete(gameId);
    return { success: true };
  }

  @Get(':gameId/state')
  @UseGuards(PlayerAuthGuard)
  state(@Param('gameId') gameId: string, @Req() request: AuthenticatedRequest) {
    return this.games.stateForPlayer(gameId, request.user.uid);
  }

  @Get(':gameId/spectator-state')
  @UseGuards(PlayerAuthGuard)
  spectatorState(@Param('gameId') gameId: string) {
    return this.games.stateForSpectator(gameId);
  }

  @Post(':gameId/bet')
  @UseGuards(PlayerAuthGuard)
  bet(@Param('gameId') gameId: string, @Req() request: AuthenticatedRequest, @Body() body: PlaceBetDto) {
    const revision = this.games.submitBet(gameId, request.user.uid, body.amount, body.actionId, body.expectedRevision);
    return { success: true, actionId: body.actionId, revision };
  }

  @Post(':gameId/action')
  @UseGuards(PlayerAuthGuard)
  action(@Param('gameId') gameId: string, @Req() request: AuthenticatedRequest, @Body() body: ActionDto) {
    const revision = this.games.submitAction(gameId, request.user.uid, body.type, body.actionId, body.expectedRevision);
    return { success: true, actionId: body.actionId, revision };
  }
}

@Controller('api/dev')
export class DevGameController {
  constructor(private readonly games: GameService) {}

  @Post('games')
  createDevelopmentGame(@Body() body: DevLaunchDto) {
    if (process.env.NODE_ENV === 'production' || process.env.DEV_AUTH_ENABLED !== 'true') {
      throw new ForbiddenException('Development game creation is disabled');
    }
    return this.games.initialize({
      matchId: Date.now() * 1000 + randomInt(1000),
      players: [{ id: body.playerId, name: body.name }],
      allowSpectating: false,
      gameConfig: {},
    }, true);
  }
}
