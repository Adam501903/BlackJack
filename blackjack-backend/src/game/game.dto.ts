import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsBoolean,
  IsIn,
  IsInt,
  IsOptional,
  IsObject,
  IsString,
  Length,
  Matches,
  Max,
  Min,
  ValidateNested,
} from 'class-validator';
import { ActionKind } from '../domain/blackjack';

export class InitializePlayerDto {
  @IsString()
  @Length(1, 128)
  id!: string;

  @IsString()
  @Length(1, 48)
  name!: string;

  @IsOptional()
  @IsString()
  @Length(1, 128)
  avatar?: string;

  @IsOptional()
  @IsBoolean()
  isBot?: boolean;
}

export class InitializeGameDto {
  @Type(() => Number)
  @IsInt()
  @Min(1)
  matchId!: number;

  @ArrayMinSize(1)
  @ArrayMaxSize(5)
  @ValidateNested({ each: true })
  @Type(() => InitializePlayerDto)
  players!: InitializePlayerDto[];

  @IsOptional()
  @IsBoolean()
  allowSpectating?: boolean;

  @IsOptional()
  @Matches(/^\d{1,20}$/)
  idempotencyKey?: string;

  @IsOptional()
  @IsObject()
  gameConfig?: Record<string, unknown>;
}

export class DevLaunchDto {
  @IsString()
  @Length(1, 128)
  playerId!: string;

  @IsString()
  @Length(1, 48)
  name!: string;
}

export class CreateLobbyDto {
  @IsString()
  @Length(1, 128)
  @Matches(/^[A-Za-z0-9_-]{1,128}$/)
  playerId!: string;

  @IsString()
  @Length(1, 48)
  name!: string;

  @Type(() => Number)
  @IsInt()
  @Min(2)
  @Max(5)
  maxPlayers!: number;

  @IsOptional()
  @IsBoolean()
  isPrivate?: boolean;
}

export class JoinLobbyDto {
  @IsString()
  @Length(1, 128)
  @Matches(/^[A-Za-z0-9_-]{1,128}$/)
  playerId!: string;

  @IsString()
  @Length(1, 48)
  name!: string;

  @IsOptional()
  @Matches(/^\d{4}$/)
  passcode?: string;
}

export class LobbyPlayerDto {
  @IsString()
  @Length(1, 128)
  @Matches(/^[A-Za-z0-9_-]{1,128}$/)
  playerId!: string;
}

export class BetDto {
  @IsIn(['bet'])
  type!: 'bet';

  @Type(() => Number)
  @IsInt()
  @Min(10)
  @Max(500)
  amount!: number;
}

export class PlaceBetDto extends BetDto {
  /** Chip counts by value; the rules check that they add up to the amount. */
  @IsOptional()
  @IsObject()
  chips?: Record<string, unknown>;

  @IsString()
  @Length(8, 80)
  @Matches(/^[A-Za-z0-9_-]+$/)
  actionId!: string;

  @Type(() => Number)
  @IsInt()
  @Min(0)
  expectedRevision!: number;
}

export class ActionDto {
  @IsIn(['hit', 'stand', 'double', 'split'])
  type!: ActionKind;

  @IsString()
  @Length(8, 80)
  @Matches(/^[A-Za-z0-9_-]+$/)
  actionId!: string;

  @Type(() => Number)
  @IsInt()
  @Min(0)
  expectedRevision!: number;
}

export class AbandonDto {
  @IsString()
  @Length(1, 128)
  playerId!: string;

  @IsString()
  @IsIn(['ABANDON', 'AFK_KICK', 'DISCONNECT'])
  reason!: string;
}
