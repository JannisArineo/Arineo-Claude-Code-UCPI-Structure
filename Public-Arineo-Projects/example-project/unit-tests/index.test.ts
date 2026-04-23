import { greet, add } from '../src/index';

describe('greet', () => {
  it('gibt korrekte Begrüßung zurück', () => {
    expect(greet('Jannis')).toBe('Hallo, Jannis! Willkommen bei Arineo.');
  });

  it('wirft Fehler bei leerem Namen', () => {
    expect(() => greet('  ')).toThrow('Name darf nicht leer sein');
  });
});

describe('add', () => {
  it('addiert zwei Zahlen korrekt', () => {
    expect(add(2, 3)).toBe(5);
    expect(add(-1, 1)).toBe(0);
  });
});
