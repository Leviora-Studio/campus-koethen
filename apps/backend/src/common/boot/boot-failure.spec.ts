import { NestFactory } from '@nestjs/core';
import { AppConfigModule } from '../../config/app-config.module';
import { EnvValidationError } from '../../config/env.schema';
import { describeBootFailure, describeCommandFailure, NEST_BOOT_OPTIONS } from './boot-failure';

describe('describeBootFailure', () => {
  it('names the configuration keys that failed, never their values', () => {
    const line = describeBootFailure(
      'Campus worker',
      new EnvValidationError('Invalid environment configuration:\n  - PORT: must be a number'),
    );
    expect(line).toBe(
      'Campus worker failed to start: EnvValidationError\n' +
        'Invalid environment configuration:\n  - PORT: must be a number\n',
    );
  });

  // A refused database connection or a Strapi error can carry a host, a user
  // name or a token in its message (AGENTS.md §3).
  it('gives only the kind of any other error', () => {
    const error = new Error('connect postgresql://campus:secret@db:5432 refused');
    error.name = 'PrismaClientInitializationError';
    const line = describeBootFailure('Campus API', error);
    expect(line).toBe('Campus API failed to start: PrismaClientInitializationError\n');
    expect(line).not.toContain('secret');
  });

  it('keeps an odd error name to one short line', () => {
    const error = new Error('x');
    error.name = `Bad\nName${'x'.repeat(200)}`;
    const line = describeBootFailure('Campus API', error);
    expect(line.split('\n')).toHaveLength(2);
    expect(line.length).toBeLessThan(140);
    expect(describeBootFailure('Campus API', 'thrown text')).toBe(
      'Campus API failed to start: unknown error\n',
    );
  });
});

describe('describeCommandFailure', () => {
  // A one-off command can fail long after it started — in the middle of an
  // import, with a driver error that names the database.
  it('says that the command failed and gives only the kind of error', () => {
    const error = new Error('connect postgresql://campus:secret@db:5432 refused');
    error.name = 'PrismaClientKnownRequestError';
    const line = describeCommandFailure('Canteen sync', error);
    expect(line).toBe('Canteen sync failed: PrismaClientKnownRequestError\n');
    expect(line).not.toContain('secret');
  });

  it('still names the configuration keys that failed', () => {
    const line = describeCommandFailure(
      'Timetable sync',
      new EnvValidationError('Invalid environment configuration:\n  - PORT: must be a number'),
    );
    expect(line).toBe(
      'Timetable sync failed: EnvValidationError\n' +
        'Invalid environment configuration:\n  - PORT: must be a number\n',
    );
  });
});

describe('NEST_BOOT_OPTIONS', () => {
  const saved = { ...process.env };
  afterEach(() => {
    process.env = { ...saved };
  });

  // Nest ends the process itself on an error while it builds the modules,
  // before the bootstrap could say why: a broken .env left only exit code 1.
  it('hands an invalid configuration back to the bootstrap', async () => {
    process.env = { NODE_ENV: 'test' };
    const exit = jest.spyOn(process, 'exit').mockImplementation(() => undefined as never);
    try {
      await expect(
        NestFactory.createApplicationContext(AppConfigModule, NEST_BOOT_OPTIONS),
      ).rejects.toBeInstanceOf(EnvValidationError);
      expect(exit).not.toHaveBeenCalled();
    } finally {
      exit.mockRestore();
    }
  });
});
