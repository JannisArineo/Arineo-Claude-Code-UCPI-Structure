export function greet(name: string): string {
  if (!name.trim()) throw new Error('Name darf nicht leer sein');
  return `Hallo, ${name}! Willkommen bei Arineo.`;
}

export function add(a: number, b: number): number {
  return a + b;
}
