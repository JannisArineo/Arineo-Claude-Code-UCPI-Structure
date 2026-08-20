#!/usr/bin/env node
// SessionStart hook: force-loads README.md + all mandatory linked files into context
// on every session start, as a backstop in case CLAUDE.md's @-imports don't fire.
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');

function readIfExists(p) {
  try {
    return fs.readFileSync(p, 'utf8');
  } catch {
    return null;
  }
}

function readDirMd(dirPath) {
  let entries;
  try {
    entries = fs.readdirSync(dirPath);
  } catch {
    return [];
  }
  return entries
    .filter((f) => /\.md$/i.test(f))
    .sort()
    .map((f) => path.join(dirPath, f));
}

const files = [
  path.join(ROOT, 'README.md'),
  ...readDirMd(path.join(ROOT, 'UCPI Regeln')),
  path.join(ROOT, 'LLM Brain', 'UCPI WIKI', 'INDEX.md'),
  path.join(ROOT, 'LLM Brain', 'Second Brain', 'INDEX.md'),
  path.join(ROOT, 'Public-Arineo-Projects', 'INDEX.md'),
];

let context = '';
for (const f of files) {
  const content = readIfExists(f);
  if (content !== null) {
    const rel = path.relative(ROOT, f);
    context += `\n\n---\n# ${rel}\n\n${content}`;
  }
}

const output = {
  hookSpecificOutput: {
    hookEventName: 'SessionStart',
    additionalContext: context.trim(),
  },
};

process.stdout.write(JSON.stringify(output));
