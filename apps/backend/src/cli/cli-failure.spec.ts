import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

/**
 * Every command of this directory is started by an operator or a deployment
 * script, against a real database.
 *
 * `void main();` leaves a rejection to Node, which prints the whole error:
 * message, stack and, for a driver error, the host and user of the database
 * (AGENTS.md §3). And with Nest's default `abortOnError` a broken `.env` ended
 * the process before anything was said at all.
 */
describe('one-off commands', () => {
  const commands = readdirSync(__dirname).filter(
    (name) => name.endsWith('.ts') && !name.endsWith('.spec.ts'),
  );

  it('finds the commands', () => {
    expect(commands.length).toBeGreaterThanOrEqual(6);
  });

  it.each(commands)('%s reports a failure in one line and never unhandled', (name) => {
    const source = readFileSync(join(__dirname, name), 'utf8');

    expect(source).not.toMatch(/void main\(\);/);
    expect(source).toMatch(/void main\(\)\.catch\(/);
  });

  it.each(commands)('%s lets an error while Nest boots reach that line', (name) => {
    const source = readFileSync(join(__dirname, name), 'utf8');

    expect(source).toContain('NEST_BOOT_OPTIONS');
    expect(source).not.toMatch(/logger: false/);
  });

  // seed-user-test-data keeps its own, even terser line.
  it.each(commands.filter((name) => name !== 'seed-user-test-data.ts'))(
    '%s names only the kind of error',
    (name) => {
      const source = readFileSync(join(__dirname, name), 'utf8');

      expect(source).toMatch(/\.catch\(exitOnCommandFailure\('[^']+'\)\)/);
    },
  );
});
