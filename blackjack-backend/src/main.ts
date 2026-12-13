import 'reflect-metadata';
import 'dotenv/config';
import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import { getCorsOrigins } from './config/cors';

async function bootstrap(): Promise<void> {
  const app = await NestFactory.create(AppModule, { bodyParser: true });
  app.useGlobalPipes(new ValidationPipe({
    whitelist: true,
    forbidNonWhitelisted: true,
    transform: true,
    transformOptions: { enableImplicitConversion: false },
  }));
  app.enableCors({ origin: getCorsOrigins() });
  app.getHttpAdapter().get('/health/live', (_request, response) => response.status(200).json({ status: 'ok' }));
  app.getHttpAdapter().get('/health/ready', (_request, response) => response.status(200).json({ ready: true }));
  await app.listen(Number(process.env.PORT ?? 3010), '0.0.0.0');
}

void bootstrap();
