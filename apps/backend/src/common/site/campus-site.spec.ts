import { CAMPUS_SITES, isCampusSite } from './campus-site';

describe('CAMPUS_SITES', () => {
  it('lists the three sites in the order the app uses', () => {
    expect(CAMPUS_SITES).toEqual(['koethen', 'bernburg', 'dessau']);
  });

  it('recognises exactly those keys', () => {
    expect(isCampusSite('koethen')).toBe(true);
    expect(isCampusSite('dessau')).toBe(true);
    expect(isCampusSite('Köthen')).toBe(false);
    expect(isCampusSite('')).toBe(false);
    expect(isCampusSite(undefined)).toBe(false);
    expect(isCampusSite(7)).toBe(false);
  });
});
