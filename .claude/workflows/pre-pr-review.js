export const meta = {
  name: 'pre-pr-review',
  description: 'Code und Text Review vor Pull Request — Sicherheit, Qualität, Commit-Messages, Dokumentation',
  phases: [
    { title: 'Kontext laden', detail: 'Git-Diff, Commits und Dateiliste einlesen' },
    { title: 'Review', detail: 'Parallel: Code-Qualität, Sicherheit, Text & Commits' },
    { title: 'Bericht', detail: 'Findings bewerten und Gesamturteil ausgeben' },
  ],
}

const CONTEXT_SCHEMA = {
  type: 'object',
  properties: {
    branch: { type: 'string' },
    baseBranch: { type: 'string' },
    commits: { type: 'array', items: { type: 'string' } },
    changedFiles: { type: 'array', items: { type: 'string' } },
    diffStat: { type: 'string' },
    diff: { type: 'string' },
    hasTypeScript: { type: 'boolean' },
    hasPython: { type: 'boolean' },
    hasPowerShell: { type: 'boolean' },
    typecheckResult: { type: 'string' },
    lintResult: { type: 'string' },
  },
  required: ['branch', 'commits', 'changedFiles', 'diff'],
}

const FINDING_SCHEMA = {
  type: 'object',
  properties: {
    level: { type: 'string', enum: ['error', 'warning', 'info'] },
    category: { type: 'string' },
    message: { type: 'string' },
    file: { type: 'string' },
    suggestion: { type: 'string' },
  },
  required: ['level', 'category', 'message'],
}

const REVIEW_SCHEMA = {
  type: 'object',
  properties: {
    findings: { type: 'array', items: FINDING_SCHEMA },
    summary: { type: 'string' },
  },
  required: ['findings', 'summary'],
}

const REPORT_SCHEMA = {
  type: 'object',
  properties: {
    verdict: { type: 'string', enum: ['PASS', 'WARN', 'BLOCK'] },
    errorCount: { type: 'number' },
    warningCount: { type: 'number' },
    infoCount: { type: 'number' },
    allFindings: { type: 'array', items: FINDING_SCHEMA },
    summary: { type: 'string' },
    prDescriptionDraft: { type: 'string' },
  },
  required: ['verdict', 'errorCount', 'warningCount', 'infoCount', 'allFindings', 'summary'],
}

// ─── Phase 1: Kontext laden ───────────────────────────────────────────────────

phase('Kontext laden')

const context = await agent(
  `Du bist ein Git-Analyse-Agent. Führe folgende Befehle aus und gib das Ergebnis als strukturiertes JSON zurück.

Befehle (in dieser Reihenfolge):
1. git branch --show-current
2. git log main..HEAD --oneline 2>/dev/null || git log master..HEAD --oneline 2>/dev/null || git log HEAD~5..HEAD --oneline
3. git diff main...HEAD --name-only 2>/dev/null || git diff master...HEAD --name-only 2>/dev/null || git diff HEAD~3...HEAD --name-only
4. git diff main...HEAD --stat 2>/dev/null || git diff master...HEAD --stat 2>/dev/null || git diff HEAD~3...HEAD --stat
5. git diff main...HEAD 2>/dev/null || git diff master...HEAD 2>/dev/null || git diff HEAD~3...HEAD
6. Falls TypeScript-Dateien geändert: npx tsc --noEmit 2>&1 | head -30 (nur ausführen wenn tsconfig.json existiert)
7. Falls package.json existiert: npx eslint . --ext .ts,.js 2>&1 | head -30 (nur ausführen wenn .eslintrc* existiert)

Analysiere die geänderten Dateien und setze hasTypeScript=true wenn .ts Dateien dabei sind, hasPython=true für .py, hasPowerShell=true für .ps1.

Kürze den diff auf maximal 300 Zeilen falls nötig (nimm Anfang und Ende, markiere gekürzte Stellen mit [...]).`,
  { label: 'git-context', schema: CONTEXT_SCHEMA }
)

if (!context) {
  log('Fehler: Kontext konnte nicht geladen werden.')
  return { verdict: 'BLOCK', errorCount: 1, warningCount: 0, infoCount: 0, allFindings: [], summary: 'Kontext-Fehler: Git-Diff konnte nicht gelesen werden.' }
}

log(`Branch: ${context.branch} | ${context.commits?.length ?? 0} Commits | ${context.changedFiles?.length ?? 0} Dateien geändert`)

// ─── Phase 2: Parallel Review ─────────────────────────────────────────────────

phase('Review')

const diffContext = `
Branch: ${context.branch}
Basis: ${context.baseBranch ?? 'main/master'}
Commits:
${(context.commits ?? []).join('\n')}

Geänderte Dateien:
${(context.changedFiles ?? []).join('\n')}

Diff:
${context.diff}
`

const [codeReview, textReview, securityReview] = await parallel([

  // Code-Qualität
  () => agent(
    `Du bist ein erfahrener Code-Reviewer. Prüfe den folgenden Git-Diff auf Code-Qualität.

${diffContext}

Prüfe auf:
- Breaking Changes in öffentlichen APIs, Interfaces oder Typen
- Fehlende Fehlerbehandlung bei async/await oder Promise-Aufrufen
- Offensichtliche Logic-Fehler oder Edge Cases die nicht behandelt werden
- Unbenutzte Variablen, Imports oder Dead Code
- Schlechte Namensgebung (kryptische Variablennamen, Tippfehler)
- Fehlende Tests bei neuen Funktionen (prüfe ob Test-Dateien angepasst wurden)
- Zu große Funktionen (> 50 Zeilen) oder Klassen (> 200 Zeilen)
- TypeScript: any-Typen, fehlende Return-Types bei public Methoden

Gib nur echte Findings zurück, keine Nitpicks. Level:
- error: muss behoben werden (Breaking Change, Logic-Fehler)
- warning: sollte behoben werden (fehlende Tests, schlechte Struktur)
- info: optional verbesserbar`,
    { label: 'code-quality', phase: 'Review', schema: REVIEW_SCHEMA }
  ),

  // Text & Commits
  () => agent(
    `Du bist ein technischer Redakteur. Prüfe Commit-Messages und Dokumentation.

${diffContext}

Typecheck-Ergebnis: ${context.typecheckResult ?? 'nicht ausgeführt'}
Lint-Ergebnis: ${context.lintResult ?? 'nicht ausgeführt'}

Prüfe auf:
- Commit-Messages: Aussagekräftig? Beschreiben sie das WAS und WARUM? (nicht nur "fix", "update", "changes")
- Commit-Messages: Folgen sie Conventional Commits (feat/fix/refactor/docs/chore)?
- Neue öffentliche Funktionen/Klassen ohne Dokumentation (JSDoc, Docstring)?
- README oder CLAUDE.md veraltet durch die Änderungen?
- Geänderte APIs ohne Doku-Update?
- PowerShell-Skripte ohne Kommentar-Block am Anfang?

Level:
- error: Commit-Message komplett nichtssagend (einsilbig, kein Kontext)
- warning: Commit-Message verbesserungswürdig, fehlende Doku bei neuen Features
- info: Kleine Verbesserungsvorschläge`,
    { label: 'text-commits', phase: 'Review', schema: REVIEW_SCHEMA }
  ),

  // Sicherheit
  () => agent(
    `Du bist ein Security-Reviewer. Prüfe den folgenden Git-Diff auf Sicherheitsprobleme.

${diffContext}

Prüfe auf:
- Secrets, Passwörter, API-Keys, Tokens im Code (auch in Kommentaren)
- Hardcodierte URLs zu Produktivsystemen in Tests oder Fixtures
- SQL-Injection Risiken (String-Konkatenation in Queries)
- XSS-Risiken (ungefilterte User-Inputs in HTML/Templates)
- Command Injection (Shell-Befehle mit User-Input ohne Sanitierung)
- Unsichere Deserialisierung
- Fehlende Input-Validierung an System-Boundaries (HTTP-Handler, CLI-Args)
- Übermäßige Berechtigungen (z.B. chmod 777, Global Admin statt least-privilege)
- Sensitive Daten in Logs oder Error-Output
- Unsichere Abhängigkeiten (bekannte CVEs in hinzugefügten Paketen)

Sei konservativ: nur echte Risiken, keine theoretischen. Level:
- error: Klares Sicherheitsproblem (Secret im Code, SQL Injection)
- warning: Mögliches Risiko das geprüft werden sollte
- info: Best-Practice-Verbesserung`,
    { label: 'security', phase: 'Review', schema: REVIEW_SCHEMA }
  ),
])

// ─── Phase 3: Bericht ─────────────────────────────────────────────────────────

phase('Bericht')

const allFindings = [
  ...(codeReview?.findings ?? []),
  ...(textReview?.findings ?? []),
  ...(securityReview?.findings ?? []),
].filter(Boolean)

const report = await agent(
  `Du bist ein Senior Developer. Erstelle einen abschließenden PR-Review-Bericht.

Branch: ${context.branch}
Commits: ${(context.commits ?? []).join(', ')}
Geänderte Dateien: ${(context.changedFiles ?? []).join(', ')}

Alle Findings:
${JSON.stringify(allFindings, null, 2)}

Code Review Summary: ${codeReview?.summary ?? '-'}
Text Review Summary: ${textReview?.summary ?? '-'}
Security Review Summary: ${securityReview?.summary ?? '-'}

Aufgaben:
1. Zähle errors, warnings und infos
2. Vergib ein Gesamturteil:
   - BLOCK: Es gibt errors → Push sollte blockiert werden
   - WARN: Nur warnings/infos → Hinweis, aber Push möglich
   - PASS: Keine Findings oder nur infos → Alles ok
3. Schreibe eine kurze Gesamtzusammenfassung (2-4 Sätze, Deutsch)
4. Erstelle einen PR-Beschreibungsentwurf auf Basis der Commits und Änderungen (Markdown, Deutsch)
   Format: ## Was wurde geändert\\n- Bullet Points\\n\\n## Warum\\n- Motivation\\n\\n## Wie testen`,
  { label: 'final-report', schema: REPORT_SCHEMA }
)

// Output formatieren
const icons = { error: '❌', warning: '⚠️', info: 'ℹ️' }
const verdictIcon = { PASS: '✅', WARN: '⚠️', BLOCK: '❌' }

log(`\n${'═'.repeat(60)}`)
log(`${verdictIcon[report.verdict]} PR-Review Ergebnis: ${report.verdict}`)
log(`${'═'.repeat(60)}`)
log(`❌ Fehler: ${report.errorCount}  ⚠️ Warnungen: ${report.warningCount}  ℹ️ Hinweise: ${report.infoCount}`)
log(`\n${report.summary}`)

if (report.allFindings.length > 0) {
  log(`\n── Findings ──`)
  for (const f of report.allFindings) {
    const loc = f.file ? ` [${f.file}]` : ''
    log(`${icons[f.level]} [${f.category}]${loc} ${f.message}`)
    if (f.suggestion) log(`   → ${f.suggestion}`)
  }
}

if (report.prDescriptionDraft) {
  log(`\n── PR-Beschreibung Entwurf ──`)
  log(report.prDescriptionDraft)
}

log(`${'═'.repeat(60)}\n`)

return report
