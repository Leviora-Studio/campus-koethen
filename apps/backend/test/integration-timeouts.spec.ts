import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

/**
 * Every integration spec opens a real PostgreSQL connection, and its first
 * hook pays for it. Jest's default of five seconds per hook and test is far
 * too tight for that on a loaded CI runner or a laptop running the whole
 * suite in parallel: a spec without its own limit failed in `beforeEach`
 * now and then, without anything being wrong.
 */
describe('integration specs', () => {
  const specs = readdirSync(__dirname).filter((name) => name.endsWith('.integration.spec.ts'));

  it('finds the integration specs', () => {
    expect(specs.length).toBeGreaterThan(0);
  });

  it.each(specs)('%s sets its own time limit', (name) => {
    expect(readFileSync(join(__dirname, name), 'utf8')).toMatch(/^jest\.setTimeout\(\d[\d_]*\);$/m);
  });
});
