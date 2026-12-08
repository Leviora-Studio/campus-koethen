import { EnvValidationError } from '../../config/env.schema';

/**
 * Options for every Nest bootstrap.
 *
 * `abortOnError: false` hands an error while Nest builds the modules back to
 * the caller. By default Nest ends the process itself, before the bootstrap
 * could say why: a broken `.env` left nothing but exit code 1.
 */
export const NEST_BOOT_OPTIONS = { logger: false, abortOnError: false } as const;

const MAX_NAME_LENGTH = 80;

/**
 * The only output a process gives when it cannot start (AGENTS.md §3: no logs).
 *
 * It names the kind of error. An [EnvValidationError] adds the keys and the
 * reasons it found, which never contain a value. Every other message is left
 * out: a refused database connection or a Strapi error can carry a host, a
 * user name or a token.
 */
export function describeBootFailure(processName: string, error: unknown): string {
  const name =
    error instanceof Error
      ? error.name.replace(/[^\w.-]/g, '').slice(0, MAX_NAME_LENGTH) || 'Error'
      : 'unknown error';
  const detail = error instanceof EnvValidationError ? `\n${error.message}` : '';
  return `${processName} failed to start: ${name}${detail}\n`;
}

/** Writes [describeBootFailure] to stderr and ends the process. */
export function exitOnBootFailure(processName: string): (error: unknown) => never {
  return (error) => {
    process.stderr.write(describeBootFailure(processName, error));
    process.exit(1);
  };
}
