const vscode = require('vscode');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFile } = require('child_process');

const TRACKER_DIR      = path.join(os.homedir(), 'token-tracker');
const LOG_FILE         = path.join(TRACKER_DIR, 'token-log.json');
const TOOL_FILE        = path.join(TRACKER_DIR, 'tool-log.json');
const PRICES_FILE      = path.join(TRACKER_DIR, 'prices.json');
const CODEX_SESSIONS_DIR = path.join(os.homedir(), '.codex', 'sessions');
const GET_OPENAI_PRICES_SCRIPT = path.join(TRACKER_DIR, 'get-openai-prices.ps1');
const OPENAI_PRICE_REFRESH_MS  = 24 * 60 * 60 * 1000;
const CLAUDE_PROJECTS_DIR = path.join(os.homedir(), '.claude', 'projects');
// Claude Code transcripts never report the model's actual context limit, so this is a best-guess
// default, not a per-model live value like the pricing table - cli.js hints at 1M ("max_input_tokens":
// 1000000) for current-gen models, but this can be wrong for older/smaller models. Flagged as
// approximate in the UI (see renderActiveSessionDetail) rather than presented as exact.
const CLAUDE_DEFAULT_CONTEXT_WINDOW = 1000000;
const ACTIVE_SESSION_WINDOW_MS = 10 * 60 * 1000; // a session not touched in 10min counts as "closed"
const WORKSPACE_ROOT = path.join(os.homedir(), 'Desktop', 'Projects', 'ArineoClaudeCodeUCPI');

// ArineoClaudeCodeUCPI is one single monorepo (no per-project .git), with real projects nested at
// varying depth under Public-Arineo-Projects/.../<project> or Privat/<project> - plain
// basename(cwd) picks up category folders or subfolders (e.g. "shopapotheke" or "release") instead
// of the actual project. Every real project has its own README.md at its root (UCPI convention),
// so walk up from cwd looking for that marker instead of assuming a fixed folder depth.
const UNASSIGNED = 'Keinem Projekt zugewiesen';

// VS Code always edits the *installed* copy of this extension, which lives outside the workspace
// (in the user's global extensions folder), not its actual project source under
// Public-Arineo-Projects/Tools-Für-Claude/token-tracker-extension. Any work on that installed
// copy is really work on that project - map it explicitly instead of falling through to a
// meaningless basename like "src".
const INSTALLED_EXTENSION_ALIAS_MARKER = '.vscode\\extensions\\jannisdegen.claude-token-tracker-';
const INSTALLED_EXTENSION_PROJECT_NAME = 'token-tracker-extension';

function resolveProjectName(cwdRaw) {
  if (!cwdRaw) return 'Unbekannt';
  const raw = String(cwdRaw).replace(/[\\/]+$/, '');
  if (raw.replace(/\//g, '\\').toLowerCase().includes(INSTALLED_EXTENSION_ALIAS_MARKER.toLowerCase())) {
    return INSTALLED_EXTENSION_PROJECT_NAME;
  }
  let dir;
  try { dir = path.resolve(raw); } catch { return path.basename(raw) || 'Unbekannt'; }
  // This is called with both cwd (always a directory) and a tool call's target_path (usually a
  // file) - normalize files down to their containing folder so basename() means "project", not
  // "filename". Fall back to the extension heuristic when the path no longer exists on disk.
  try {
    if (fs.statSync(dir).isFile()) dir = path.dirname(dir);
  } catch {
    if (path.extname(dir)) dir = path.dirname(dir);
  }
  const rootLower = WORKSPACE_ROOT.toLowerCase();
  // Outside the managed workspace entirely (e.g. a stray C:\Windows\system32 cwd, or a project
  // living at its pre-restructure path) - basename is the best available label, keep it as-is.
  if (!dir.toLowerCase().startsWith(rootLower)) return path.basename(dir) || 'Unbekannt';
  // At or inside the workspace root but no per-project README found while walking up: this is
  // root-level work (e.g. editing CLAUDE.md, UCPI Regeln, or this chat itself) - not a project.
  while (dir.toLowerCase() !== rootLower) {
    try {
      if (fs.existsSync(path.join(dir, 'README.md'))) return path.basename(dir);
    } catch {}
    const parent = path.dirname(dir);
    if (parent === dir) break;
    dir = parent;
  }
  return UNASSIGNED;
}

// get-openai-prices.ps1 has its own internal 24h staleness cache, so calling it is cheap/safe to
// repeat - nothing else triggers it now that Codex usage is read directly from rollout files
// instead of via a notify hook.
function refreshOpenAIPrices() {
  if (!fs.existsSync(GET_OPENAI_PRICES_SCRIPT)) return;
  execFile('powershell.exe', [
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
    `. '${GET_OPENAI_PRICES_SCRIPT}'; Get-OpenAIPrices | Out-Null`
  ], { timeout: 20000 }, () => {});
}

// filepath -> { mtimeMs, size, entries }, avoids re-parsing unchanged Codex session files
const codexFileCache = new Map();

function activate(context) {
  const provider = new TokenTrackerViewProvider(context.extensionUri);

  context.subscriptions.push(
    vscode.window.registerWebviewViewProvider('claudeTokenTracker.view', provider)
  );
  context.subscriptions.push(
    vscode.commands.registerCommand('claudeTokenTracker.refresh', () => provider.refresh())
  );
  context.subscriptions.push(
    vscode.commands.registerCommand('claudeTokenTracker.clearLog', async () => {
      const answer = await vscode.window.showWarningMessage('Token-Log wirklich löschen?', 'Ja', 'Abbrechen');
      if (answer === 'Ja') {
        try {
          fs.writeFileSync(LOG_FILE,  '[]', 'utf8');
          fs.writeFileSync(TOOL_FILE, '[]', 'utf8');
          provider.refresh();
          vscode.window.showInformationMessage('Token-Log geleert.');
        } catch (e) {
          vscode.window.showErrorMessage('Fehler: ' + e.message);
        }
      }
    })
  );

  if (fs.existsSync(TRACKER_DIR)) {
    const watcher = fs.watch(TRACKER_DIR, () => provider.refresh());
    context.subscriptions.push({ dispose: () => watcher.close() });
  }

  if (fs.existsSync(CODEX_SESSIONS_DIR)) {
    try {
      const codexWatcher = fs.watch(CODEX_SESSIONS_DIR, { recursive: true }, () => provider.refresh());
      context.subscriptions.push({ dispose: () => codexWatcher.close() });
    } catch {
      // recursive fs.watch is not supported on all platforms (e.g. Linux) — fall back to polling
    }
  }
  // Safety-net poll: Codex writes into open session files without a directory-level change event
  // on every append, so refresh periodically regardless of whether fs.watch fired.
  const pollTimer = setInterval(() => provider.refresh(), 30000);
  context.subscriptions.push({ dispose: () => clearInterval(pollTimer) });

  refreshOpenAIPrices();
  const priceTimer = setInterval(refreshOpenAIPrices, OPENAI_PRICE_REFRESH_MS);
  context.subscriptions.push({ dispose: () => clearInterval(priceTimer) });
}

class TokenTrackerViewProvider {
  constructor(extensionUri) {
    this._extensionUri = extensionUri;
    this._view = null;
  }

  resolveWebviewView(webviewView) {
    this._view = webviewView;
    webviewView.webview.options = { enableScripts: true };
    webviewView.webview.html = getHtml();

    webviewView.webview.onDidReceiveMessage(msg => {
      if (msg.command === 'getStats') this._sendStats();
    });

    this._sendStats();
  }

  refresh() { if (this._view) this._sendStats(); }

  _sendStats() {
    if (!this._view) return;
    const claudeLog = loadJson(LOG_FILE).map(e => ({ engine: 'claude', ...e }));
    const codexLog  = loadCodexEntries();
    const tokenLog  = claudeLog.concat(codexLog);
    const toolLog   = loadJson(TOOL_FILE);
    const prices    = loadPrices();
    const stats     = computeStats(tokenLog, toolLog, prices);
    stats.activeSessions = findActiveSessions(toolLog, prices, tokenLog);
    this._view.webview.postMessage({ command: 'stats', data: stats, prices });
  }
}

function loadJson(file) {
  try {
    if (!fs.existsSync(file)) return [];
    const raw = fs.readFileSync(file, 'utf8').replace(/^﻿/, '');
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [parsed];
  } catch { return []; }
}

function loadPrices() {
  const defaults = { preset:'Sonnet 4.6', input_per_m:3.00, output_per_m:15.00, cache_read_per_m:0.30, cache_write_per_m:3.75, usd_to_eur:0.92,
    presets:{
      'Sonnet 4.6': { input_per_m:3.00, output_per_m:15.00, cache_read_per_m:0.30, cache_write_per_m:3.75 },
      'Opus 4.8':   { input_per_m:5.00, output_per_m:25.00, cache_read_per_m:0.50, cache_write_per_m:6.25 },
      'Haiku 4.5':  { input_per_m:1.00, output_per_m:5.00,  cache_read_per_m:0.10, cache_write_per_m:1.25 }
    },
    codexPreset:'GPT-5 (Codex)', codex_input_per_m:1.25, codex_output_per_m:10.00, codex_cache_read_per_m:0.125,
    codexPresets:{
      'GPT-5 (Codex)':      { input_per_m:1.25, output_per_m:10.00, cache_read_per_m:0.125 },
      'GPT-5 mini (Codex)': { input_per_m:0.25, output_per_m:2.00,  cache_read_per_m:0.025 },
    }
  };
  try {
    if (!fs.existsSync(PRICES_FILE)) return defaults;
    const raw = fs.readFileSync(PRICES_FILE, 'utf8').replace(/^﻿/, '');
    return Object.assign(defaults, JSON.parse(raw));
  } catch { return defaults; }
}

function localTimeStr(isoUtc) {
  const d = new Date(isoUtc);
  if (isNaN(d.getTime())) return null;
  const pad = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth()+1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function walkCodexSessionFiles(dir) {
  let results = [];
  let entries;
  try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return results; }
  for (const e of entries) {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) results = results.concat(walkCodexSessionFiles(full));
    else if (e.isFile() && e.name.startsWith('rollout-') && e.name.endsWith('.jsonl')) results.push(full);
  }
  return results;
}

// Codex stores a session's startup cwd, but a chat started at the monorepo root can work on a
// nested project (or on the tracker scripts outside it). Its rollout also records every tool-call
// input, including the absolute paths actually touched. Use the most frequent valid project path
// only as a fallback; a concrete session cwd always remains authoritative.
function codexProjectHintFromToolCalls(file) {
  let lines;
  try { lines = fs.readFileSync(file, 'utf8').split('\n'); } catch { return null; }
  const counts = new Map();
  for (const line of lines) {
    if (!line.trim()) continue;
    let d;
    try { d = JSON.parse(line); } catch { continue; }
    const payload = d.type === 'response_item' && d.payload;
    if (!payload || payload.type !== 'custom_tool_call' || typeof payload.input !== 'string') continue;
    // JSON-escaped Windows paths are present in tool inputs as C:\\...; accept normal slashes too.
    const paths = payload.input.match(/[A-Za-z]:\\+(?:[^"'\s\\]|\\.)+|[A-Za-z]:\/(?:[^"'\s])+/g) || [];
    for (const rawPath of paths) {
      const normalized = rawPath.replace(/\\\\/g, '\\');
      const lower = normalized.toLowerCase();
      // Attachment/cache paths say nothing about the project being worked on.
      if (lower.includes('\\.codex\\') || lower.includes('\\appdata\\local\\temp\\')) continue;
      const project = resolveProjectName(normalized);
      if (project === UNASSIGNED || project === 'Unbekannt') continue;
      counts.set(project, (counts.get(project) || 0) + 1);
    }
  }
  let best = null, bestCount = 0;
  for (const [project, count] of counts) {
    if (count > bestCount) { best = project; bestCount = count; }
  }
  return best;
}

// Parses one Codex CLI rollout file into token-log-shaped entries.
// Codex's token_count events report cumulative + last-turn usage directly (no hooks available),
// so each event becomes one "turn" entry analogous to a Claude Stop-hook entry.
function parseCodexFile(file) {
  let raw;
  try { raw = fs.readFileSync(file, 'utf8'); } catch { return []; }
  const lines = raw.split('\n');
  let project = 'Unbekannt';
  let model = null;
  const entries = [];

  for (const line of lines) {
    if (!line.trim()) continue;
    let d;
    try { d = JSON.parse(line); } catch { continue; }

    if (d.type === 'session_meta' && d.payload && d.payload.cwd) {
      project = resolveProjectName(d.payload.cwd);
    }

    if (d.type === 'turn_context' && d.payload && d.payload.model) {
      model = d.payload.model;
    }

    if (d.type === 'event_msg' && d.payload && d.payload.type === 'token_count') {
      const last = d.payload.info && d.payload.info.last_token_usage;
      if (!last) continue;
      const time = localTimeStr(d.timestamp);
      if (!time) continue;
      // input_tokens (OpenAI usage semantics) already includes cached_input_tokens as a subset,
      // matching Claude's total_input convention (raw input + cache_read + cache_create combined).
      const totalInput = last.input_tokens  || 0;
      const cacheRead   = last.cached_input_tokens || 0;
      // OpenAI bills reasoning tokens at the output rate - fold them into billable output.
      const output      = (last.output_tokens || 0) + (last.reasoning_output_tokens || 0);
      entries.push({
        time,
        total: totalInput + output,
        total_input: totalInput,
        output,
        cache_read: cacheRead,
        cache_create: 0,
        source: 'main',
        project,
        model,
        engine: 'codex',
        session_id: file,
      });
    }
  }
  if (project === UNASSIGNED) project = codexProjectHintFromToolCalls(file) || project;
  for (const entry of entries) entry.project = project;
  return entries;
}

// Rough chars-per-token heuristic, used only for the compaction-cost estimate below - Anthropic
// doesn't expose real token counts for the summarization call itself (see scanClaudeTranscript).
const CHARS_PER_TOKEN_ESTIMATE = 4;

// Live view of chats that are still open right now (touched within ACTIVE_SESSION_WINDOW_MS).
// Single pass over the transcript gives us:
//  - current: the latest turn's usage (for the "how full is the context right now" bar)
//  - compactionEstimates: auto-compact events found in this transcript. Anthropic never writes a
//    usage/token count for the summarization call itself (verified: no entry of any type carries
//    one), so this is a labeled ESTIMATE: input = the peak context size right before compaction
//    (a real, logged number), output = summary text length / 4 (a rough heuristic, not exact).
// NOTE: this does NOT sum up a "whole chat" cumulative total itself - one logical turn can be many
// raw assistant/usage entries here (tool-use loops each resend the full growing context), so a
// naive sum wildly overcounts. The correct per-turn total is already computed once per Stop-hook
// by hook.ps1 into token-log.json - findActiveClaudeSessions aggregates THAT by session_id instead.
function scanClaudeTranscript(file) {
  let lines;
  try { lines = fs.readFileSync(file, 'utf8').split('\n'); } catch { return null; }

  let cwd = null, model = null, lastUsage = null;
  const compactionEstimates = [];
  let peakBeforeCompaction = null; // {total_input, model} of the turn right before a compact

  for (const line of lines) {
    if (!line.trim()) continue;
    let d;
    try { d = JSON.parse(line); } catch { continue; }
    if (!cwd && d.cwd) cwd = d.cwd;

    if (d.type === 'assistant' && d.message && d.message.usage && d.message.model !== '<synthetic>') {
      const u = d.message.usage;
      lastUsage = u;
      model = d.message.model;
      peakBeforeCompaction = {
        total_input: (u.input_tokens||0) + (u.cache_read_input_tokens||0) + (u.cache_creation_input_tokens||0),
        model,
      };
    }

    if (d.isCompactSummary && peakBeforeCompaction) {
      const content = d.message && d.message.content;
      const summaryText = typeof content === 'string' ? content : '';
      const estOutput = Math.round(summaryText.length / CHARS_PER_TOKEN_ESTIMATE);
      compactionEstimates.push({
        peak_total_input: peakBeforeCompaction.total_input,
        model: peakBeforeCompaction.model,
        est_output: estOutput,
      });
      peakBeforeCompaction = null; // one estimate per compaction event
    }
  }

  if (!lastUsage) return null;
  if (!cwd) {
    for (const line of lines) {
      if (!line.trim()) continue;
      try { const d = JSON.parse(line); if (d.cwd) { cwd = d.cwd; break; } } catch { continue; }
    }
  }

  const currentTotalInput = (lastUsage.input_tokens||0) + (lastUsage.cache_read_input_tokens||0) + (lastUsage.cache_creation_input_tokens||0);
  return {
    project: resolveProjectName(cwd),
    model,
    total_input: currentTotalInput,
    output: lastUsage.output_tokens||0,
    cache_read: lastUsage.cache_read_input_tokens||0,
    cache_create: lastUsage.cache_creation_input_tokens||0,
    total: currentTotalInput + (lastUsage.output_tokens||0),
    contextWindow: CLAUDE_DEFAULT_CONTEXT_WINDOW,
    compactionEstimates,
  };
}

function findActiveClaudeSessions(sessionHints, prices, tokenLog) {
  const results = [];
  let projectDirs;
  try { projectDirs = fs.readdirSync(CLAUDE_PROJECTS_DIR, { withFileTypes: true }); } catch { return results; }
  const now = Date.now();
  for (const pd of projectDirs) {
    if (!pd.isDirectory()) continue;
    const dir = path.join(CLAUDE_PROJECTS_DIR, pd.name);
    let files;
    try { files = fs.readdirSync(dir).filter(f => f.endsWith('.jsonl')); } catch { continue; }
    for (const f of files) {
      const full = path.join(dir, f);
      let stat;
      try { stat = fs.statSync(full); } catch { continue; }
      if (now - stat.mtimeMs > ACTIVE_SESSION_WINDOW_MS) continue;
      const info = scanClaudeTranscript(full);
      if (!info) continue;
      const sessionId = f.slice(0, -'.jsonl'.length);
      if (info.project === UNASSIGNED) {
        const hint = sessionHints && sessionHints.get(sessionId);
        if (hint) info.project = hint;
      }

      const compactionEstimates = (info.compactionEstimates || []).map(c => ({
        ...c,
        est_cost_eur: calcCost({ engine: 'claude', model: c.model, total_input: c.peak_total_input, output: c.est_output, cache_read: 0, cache_create: 0 }, prices),
      }));
      const compactionExtraTokens = compactionEstimates.reduce((s,c) => s + c.peak_total_input + c.est_output, 0);
      const compactionExtraCost   = compactionEstimates.reduce((s,c) => s + c.est_cost_eur, 0);

      // Cumulative = every already-logged turn for this session, summed. Uses token-log.json (one
      // correctly-computed entry per Stop-hook) rather than re-deriving from the raw transcript,
      // which would overcount (see scanClaudeTranscript's note on tool-loop-internal API calls).
      const sessionEntries = (tokenLog || []).filter(e => e.engine !== 'codex' && e.session_id === sessionId);
      const agg = aggEntries(sessionEntries, prices);
      const cumulative = { total_input: agg.input, output: agg.output, cache_read: agg.cache_read, cache_create: agg.cache_create, total: agg.total, calls: agg.calls };
      const cumulative_cost_eur = agg.cost_eur;

      results.push({
        engine: 'claude', id: sessionId, lastActivity: stat.mtimeMs,
        project: info.project, model: info.model,
        // "current" - for the context-fill bar
        total_input: info.total_input, output: info.output, cache_read: info.cache_read,
        cache_create: info.cache_create, total: info.total, contextWindow: info.contextWindow,
        // "cumulative" - the whole chat's usage so far, what the user actually asked to see
        cumulative,
        cumulative_cost_eur,
        compactionEstimates,
        compactionExtraTokens,
        compactionExtraCost,
        total_with_compaction: cumulative.total + compactionExtraTokens,
        cost_eur: cumulative_cost_eur + compactionExtraCost,
      });
    }
  }
  return results;
}

function readLastCodexUsage(file) {
  let lines;
  try { lines = fs.readFileSync(file, 'utf8').split('\n'); } catch { return null; }
  let project = 'Unbekannt', model = null, contextWindow = null, lastUsage = null, currentUsage = null;
  let cumInput = 0, cumOutput = 0, cumCacheRead = 0, cumCacheCreate = 0, calls = 0;
  for (const line of lines) {
    if (!line.trim()) continue;
    let d;
    try { d = JSON.parse(line); } catch { continue; }
    if (d.type === 'session_meta' && d.payload && d.payload.cwd) {
      project = resolveProjectName(d.payload.cwd);
    }
    if (d.type === 'turn_context' && d.payload && d.payload.model) model = d.payload.model;
    if (d.type === 'event_msg' && d.payload && d.payload.type === 'token_count' && d.payload.info) {
      // The total is cumulative across this whole chat and can exceed the model context window.
      // Keep it for the cumulative counter; use the last turn for the live context-fill bar.
      if (d.payload.info.total_token_usage) lastUsage = d.payload.info.total_token_usage;
      if (d.payload.info.last_token_usage) currentUsage = d.payload.info.last_token_usage;
      if (d.payload.info.model_context_window) contextWindow = d.payload.info.model_context_window;
      // last_token_usage is this turn's own delta - sum across turns for the whole-chat total,
      // same convention as scanClaudeTranscript's cumulative sum.
      const last = d.payload.info.last_token_usage;
      if (last) {
        cumInput       += last.input_tokens || 0;
        cumCacheRead   += last.cached_input_tokens || 0;
        cumCacheCreate += last.cache_write_input_tokens || 0;
        cumOutput      += (last.output_tokens||0) + (last.reasoning_output_tokens||0);
        calls++;
      }
    }
  }
  if (!lastUsage) return null;
  // Codex's input_tokens already includes cached_input_tokens as a subset (matches Claude's
  // total_input convention of fresh + cache_read + cache_create combined) - see parseCodexFile.
  const current = currentUsage || lastUsage;
  const totalInput = current.input_tokens || 0;
  const output = (current.output_tokens||0) + (current.reasoning_output_tokens||0);
  if (project === UNASSIGNED) project = codexProjectHintFromToolCalls(file) || project;
  return {
    project, model,
    total_input: totalInput,
    output,
    cache_read: current.cached_input_tokens || 0,
    cache_create: current.cache_write_input_tokens || 0,
    total: totalInput + output,
    contextWindow,
    cumulative: {
      total_input: cumInput, // last_token_usage.input_tokens already includes cached, like above
      output: cumOutput,
      cache_read: cumCacheRead,
      cache_create: cumCacheCreate,
      total: cumInput + cumOutput,
      calls,
    },
  };
}

function findActiveCodexSessions(prices) {
  const results = [];
  const now = Date.now();
  for (const file of walkCodexSessionFiles(CODEX_SESSIONS_DIR)) {
    let stat;
    try { stat = fs.statSync(file); } catch { continue; }
    if (now - stat.mtimeMs > ACTIVE_SESSION_WINDOW_MS) continue;
    const info = readLastCodexUsage(file);
    if (!info) continue;
    const cumulative_cost_eur = calcCost({ engine: 'codex', model: info.model, ...info.cumulative }, prices);
    results.push({
      engine: 'codex', id: file, lastActivity: stat.mtimeMs,
      project: info.project, model: info.model,
      total_input: info.total_input, output: info.output, cache_read: info.cache_read,
      cache_create: info.cache_create, total: info.total, contextWindow: info.contextWindow,
      cumulative: info.cumulative,
      cumulative_cost_eur,
      compactionEstimates: [], compactionExtraTokens: 0, compactionExtraCost: 0,
      total_with_compaction: info.cumulative.total,
      cost_eur: cumulative_cost_eur,
    });
  }
  return results;
}

function findActiveSessions(toolLog, prices, tokenLog) {
  const sessionHints = buildSessionProjectHints(toolLog || []);
  return findActiveClaudeSessions(sessionHints, prices, tokenLog).concat(findActiveCodexSessions(prices))
    .sort((a, b) => b.lastActivity - a.lastActivity);
}

function loadCodexEntries() {
  const files = walkCodexSessionFiles(CODEX_SESSIONS_DIR);
  const all = [];
  for (const file of files) {
    let stat;
    try { stat = fs.statSync(file); } catch { continue; }
    const cached = codexFileCache.get(file);
    if (cached && cached.mtimeMs === stat.mtimeMs && cached.size === stat.size) {
      all.push(...cached.entries);
      continue;
    }
    const entries = parseCodexFile(file);
    codexFileCache.set(file, { mtimeMs: stat.mtimeMs, size: stat.size, entries });
    all.push(...entries);
  }
  return all;
}

function projectOf(e) {
  if (e.project) return e.project;
  if (e.cwd) return resolveProjectName(e.cwd);
  return 'Unbekannt';
}

// A tool call's target_path (the file/dir it actually touched) is a more specific signal than the
// session's cwd - prefer it so a root-level chat editing a project's files still counts there.
function projectOfToolEntry(t) {
  if (t.target_path) {
    const p = resolveProjectName(t.target_path);
    if (p !== UNASSIGNED && p !== 'Unbekannt') return p;
  }
  return resolveProjectName(t.cwd);
}

// Chats started at the workspace root (no specific project cwd) still often work on one project's
// files. Look at what that session's tool calls actually touched and, if they clearly point at one
// project, attribute the whole chat there instead of leaving it "Keinem Projekt zugewiesen".
function buildSessionProjectHints(toolLog) {
  const counts = new Map(); // session_id -> Map<project, count>
  for (const t of toolLog) {
    if (!t.target_path || !t.session_id) continue;
    const proj = resolveProjectName(t.target_path);
    if (proj === UNASSIGNED || proj === 'Unbekannt') continue;
    if (!counts.has(t.session_id)) counts.set(t.session_id, new Map());
    const m = counts.get(t.session_id);
    m.set(proj, (m.get(proj) || 0) + 1);
  }
  const hints = new Map();
  for (const [sid, m] of counts) {
    let best = null, bestCount = 0;
    for (const [proj, c] of m) { if (c > bestCount) { best = proj; bestCount = c; } }
    if (best) hints.set(sid, best);
  }
  return hints;
}

function projectForTokenEntry(e, hints) {
  const own = projectOf(e);
  if (own !== UNASSIGNED) return own;
  if (e.session_id && hints.has(e.session_id)) return hints.get(e.session_id);
  return own;
}

function dateStr(d) {
  return d.getFullYear() + '-' + String(d.getMonth()+1).padStart(2,'0') + '-' + String(d.getDate()).padStart(2,'0');
}

// Prefers live-scraped prices (prices.json .claude/.openai, kept fresh by get-claude-prices.ps1 /
// get-openai-prices.ps1) matched against the entry's model. Falls back to the manually-set flat
// rates from the Preis-Panel when there's no live match (e.g. unknown model, scrape not run yet).
// Normalizes an API model id to the key used in prices.json's claude.models map:
// claude-haiku-4-5-20251001 -> claude-haiku-4-5, claude-opus-5[1m] -> claude-opus-5
function normalizeClaudeModelId(model) {
  return String(model || '').toLowerCase().replace(/\[[^\]]*\]/g, '').replace(/-\d{8}$/, '');
}

function liveRatesFor(entry, p) {
  if (entry.engine === 'codex') {
    const m = entry.model && p.openai && p.openai.models && p.openai.models[entry.model];
    if (!m) return null;
    return { input: m.input, output: m.output, cacheRead: m.cache_read || 0, cacheWrite: m.cache_write != null ? m.cache_write : m.input };
  }
  if (!entry.model || !p.claude) return null;
  // Exact per-model id match first (claude.models, resolved from the running Claude Code binary's
  // catalog with docs-confirmed prices). Family fallback only for models missing from that map -
  // it picks newest-per-family and so can misprice a model the catalog doesn't know.
  const models = p.claude.models;
  const m = models && models[normalizeClaudeModelId(entry.model)];
  if (m) {
    return { input: m.input, output: m.output, cacheRead: m.cache_read, cacheWrite: m.cache_write };
  }
  if (!p.claude.families) return null;
  const family = entry.model.includes('opus') ? 'opus' : entry.model.includes('haiku') ? 'haiku' : entry.model.includes('sonnet') ? 'sonnet' : null;
  const fam = family && p.claude.families[family];
  if (!fam) return null;
  return { input: fam.price.input, output: fam.price.output, cacheRead: fam.price.cache_read, cacheWrite: fam.price.cache_write };
}

function calcCost(entry, p) {
  if (entry.cost_eur != null) return entry.cost_eur;
  const isCodex = entry.engine === 'codex';
  const rates = liveRatesFor(entry, p) || (isCodex
    ? { input: p.codex_input_per_m || 1.25, output: p.codex_output_per_m || 10, cacheRead: p.codex_cache_read_per_m || 0.125, cacheWrite: 0 }
    : { input: p.input_per_m || 3, output: p.output_per_m || 15, cacheRead: p.cache_read_per_m || 0.30, cacheWrite: p.cache_write_per_m || 3.75 });
  // total_input includes cache_read + cache_create (see hook.py / parseCodexFile) — subtract
  // them back out here so the fresh portion isn't billed twice, once at the input rate and
  // once at the cache rate.
  const freshInput = Math.max(0, (entry.total_input || 0) - (entry.cache_read || 0) - (entry.cache_create || 0));
  const i  = freshInput               / 1e6 * rates.input;
  const o  = (entry.output       || 0) / 1e6 * rates.output;
  const cr = (entry.cache_read   || 0) / 1e6 * rates.cacheRead;
  const cw = (entry.cache_create || 0) / 1e6 * rates.cacheWrite;
  return Math.round((i + o + cr + cw) * (p.usd_to_eur || 0.92) * 1e6) / 1e6;
}

// Codex entries never carry a precomputed cost_eur (only Claude's hook.ps1 writes one per turn) -
// the webview can't call calcCost itself (separate JS context), so turn lists sent to it need
// cost_eur filled in here first, or Codex rows silently render "0,00 €" in the Top-Turns tables.
function withCost(entries, p) {
  return entries.map(e => e.cost_eur != null ? e : { ...e, cost_eur: calcCost(e, p) });
}

function aggEntries(entries, p) {
  return {
    total:        entries.reduce((s,e) => s + (e.total       ||0), 0),
    input:        entries.reduce((s,e) => s + (e.total_input ||0), 0),
    output:       entries.reduce((s,e) => s + (e.output      ||0), 0),
    cache_read:   entries.reduce((s,e) => s + (e.cache_read  ||0), 0),
    cache_create: entries.reduce((s,e) => s + (e.cache_create||0), 0),
    cost_eur:     entries.reduce((s,e) => s + calcCost(e, p), 0),
    calls:        entries.length,
    agents:       entries.filter(e => e.source === 'subagent').length,
  };
}

// Per-model rollup within one engine, so clicking Claude or Codex can show which models actually
// drove the cost. Entries predating model logging land under "unbekannt" rather than being dropped.
function byModel(entries, prices) {
  const groups = new Map();
  for (const e of entries) {
    const key = e.model || 'unbekannt';
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(e);
  }
  return [...groups.entries()]
    .map(([model, es]) => ({ model, ...aggEntries(es, prices) }))
    .sort((a, b) => (b.cost_eur || 0) - (a.cost_eur || 0));
}

function byEngine(entries, prices) {
  const claude = entries.filter(e => e.engine !== 'codex');
  const codex  = entries.filter(e => e.engine === 'codex');
  return {
    claude: { ...aggEntries(claude, prices), models: byModel(claude, prices) },
    codex:  { ...aggEntries(codex,  prices), models: byModel(codex,  prices) },
  };
}

function computeStats(tokenLog, toolLog, prices) {
  if (!tokenLog.length) return { hasData: false };

  const sessionHints = buildSessionProjectHints(toolLog);
  const now        = new Date();
  const todayS     = dateStr(now);
  const weekStart  = new Date(now); weekStart.setDate(now.getDate() - ((now.getDay()+6)%7)); weekStart.setHours(0,0,0,0);
  const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
  const yearStart  = new Date(now.getFullYear(), 0, 1);

  const sorted = [...tokenLog].sort((a,b) => a.time.localeCompare(b.time));
  let sessionStart = 0;
  for (let i = sorted.length-1; i > 0; i--) {
    if (new Date(sorted[i].time) - new Date(sorted[i-1].time) > 7200000) { sessionStart = i; break; }
  }
  const sessionEntries = sorted.slice(sessionStart);

  const byDay = {};
  for (const e of tokenLog) {
    const day = e.time.split(' ')[0];
    if (!byDay[day]) byDay[day] = { entries: [] };
    byDay[day].entries.push(e);
  }
  for (const day of Object.keys(byDay)) {
    const d   = byDay[day];
    const agg = aggEntries(d.entries, prices);
    Object.assign(d, agg);
    const dayTools = toolLog.filter(t => t.time.startsWith(day));
    d.toolBreakdown = buildToolBreakdown(dayTools);
    d.topTurns = withCost(d.entries.slice().sort((a,b) => (b.total||0)-(a.total||0)).slice(0,5), prices);
    const dayByProject = {};
    for (const e of d.entries) {
      const proj = projectForTokenEntry(e, sessionHints);
      if (!dayByProject[proj]) dayByProject[proj] = [];
      dayByProject[proj].push(e);
    }
    d.projects = Object.entries(dayByProject)
      .map(([name, es]) => ({ name, ...aggEntries(es, prices) }))
      .sort((a, b) => (b.cost_eur || 0) - (a.cost_eur || 0));
  }

  const byProject = {};
  for (const e of tokenLog) {
    const proj = projectForTokenEntry(e, sessionHints);
    if (!byProject[proj]) byProject[proj] = [];
    byProject[proj].push(e);
  }
  const projects = Object.entries(byProject)
    .map(([name, entries]) => {
      const projToolLog = toolLog.filter(t => projectOfToolEntry(t) === name);
      return {
        name,
        ...aggEntries(entries, prices),
        engines: byEngine(entries, prices),
        topTurns: withCost(entries.slice().sort((a,b) => (b.total||0)-(a.total||0)).slice(0,5), prices),
        toolBreakdown: buildToolBreakdown(projToolLog),
      };
    })
    .sort((a, b) => (b.cost_eur || 0) - (a.cost_eur || 0));

  const sessionAgents = sessionEntries.filter(e => e.source === 'subagent');
  const sessionMain   = sessionEntries.filter(e => e.source !== 'subagent');
  const sessionToolLog = toolLog.filter(t => sessionEntries.length && t.time >= sessionEntries[0].time);
  const cr = (() => {
    const tot = sessionEntries.reduce((s,e) => s+(e.total_input||0),0);
    const c   = sessionEntries.reduce((s,e) => s+(e.cache_read ||0),0);
    return tot > 0 ? Math.round(c/tot*100) : 0;
  })();

  const todayEntries = tokenLog.filter(e => e.time.startsWith(todayS));
  const weekEntries  = tokenLog.filter(e => new Date(e.time) >= weekStart);
  const monthEntries = tokenLog.filter(e => new Date(e.time) >= monthStart);
  const yearEntries  = tokenLog.filter(e => new Date(e.time) >= yearStart);

  return {
    hasData: true,
    session: aggEntries(sessionEntries, prices),
    today:   aggEntries(todayEntries, prices),
    week:    aggEntries(weekEntries, prices),
    month:   aggEntries(monthEntries, prices),
    year:    aggEntries(yearEntries, prices),
    engines: {
      session: byEngine(sessionEntries, prices),
      today:   byEngine(todayEntries, prices),
      week:    byEngine(weekEntries, prices),
      month:   byEngine(monthEntries, prices),
      year:    byEngine(yearEntries, prices),
    },
    byDay,
    projects,
    topTurns: withCost(tokenLog.slice().sort((a,b) => (b.total||0)-(a.total||0)).slice(0,5), prices),
    toolBreakdown: buildToolBreakdown(sessionToolLog),
    subagentStats: {
      count:     sessionAgents.length,
      totalCost: sessionAgents.reduce((s,e) => s+calcCost(e,prices), 0),
      mainCost:  sessionMain.reduce((s,e) => s+calcCost(e,prices), 0),
      avgTokens: sessionAgents.length ? Math.round(sessionAgents.reduce((s,e) => s+(e.total||0),0)/sessionAgents.length) : 0,
    },
    cacheRate: cr,
  };
}

function buildToolBreakdown(toolLog) {
  const counts = {};
  for (const e of toolLog) counts[e.tool] = (counts[e.tool]||0) + 1;
  return Object.entries(counts).sort((a,b) => b[1]-a[1]).map(([tool,calls]) => ({ tool, calls }));
}

function getHtml() {
  return `<!DOCTYPE html>
<html lang="de">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
  *{box-sizing:border-box;margin:0;padding:0}
  body{font-family:var(--vscode-font-family);font-size:var(--vscode-font-size);color:var(--vscode-foreground);background:var(--vscode-sideBar-background);padding:10px}

  .cards{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin-bottom:10px}
  .card{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;padding:10px;text-align:center}
  .card.full{grid-column:span 2}
  .card-label{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground);margin-bottom:3px}
  .card-value{font-size:16px;font-weight:700;color:var(--vscode-textLink-foreground);font-family:monospace}
  .card-cost{font-size:11px;color:var(--vscode-descriptionForeground);margin-top:2px}
  .card-sub{font-size:9px;color:var(--vscode-descriptionForeground);margin-top:2px}

  .cache-wrap{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;padding:10px;margin-bottom:10px}
  .cache-header{display:flex;justify-content:space-between;align-items:center;margin-bottom:6px}
  .cache-label{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground)}
  .cache-pct{font-size:13px;font-weight:700;font-family:monospace}
  .cache-bar-bg{height:5px;background:var(--vscode-panel-border);border-radius:3px;overflow:hidden}
  .cache-bar-fill{height:100%;border-radius:3px;transition:width .5s ease}
  .cache-hint{font-size:9px;color:var(--vscode-descriptionForeground);margin-top:4px}

  /* COLLAPSIBLE PANEL */
  .panel-btn{width:100%;background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;color:var(--vscode-foreground);padding:8px 12px;font-size:11px;cursor:pointer;display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;transition:background .15s;gap:8px}
  .panel-btn:hover{background:var(--vscode-list-hoverBackground)}
  .panel-btn-left{display:flex;align-items:center;gap:7px}
  .info-icon{width:16px;height:16px;border-radius:50%;background:var(--vscode-textLink-foreground);color:var(--vscode-editor-background);font-size:10px;font-weight:700;display:flex;align-items:center;justify-content:center;flex-shrink:0;font-style:italic;font-family:Georgia,serif}
  .gear-icon{width:16px;height:16px;border-radius:50%;background:var(--vscode-descriptionForeground);color:var(--vscode-editor-background);font-size:10px;display:flex;align-items:center;justify-content:center;flex-shrink:0}
  .proj-icon{width:16px;height:16px;border-radius:50%;background:#4caf50;color:#fff;font-size:9px;font-weight:700;display:flex;align-items:center;justify-content:center;flex-shrink:0}
  .cal-panel-icon{width:16px;height:16px;border-radius:50%;background:#2196f3;color:#fff;font-size:9px;font-weight:700;display:flex;align-items:center;justify-content:center;flex-shrink:0}
  .chevron{font-size:9px;color:var(--vscode-descriptionForeground);transition:transform .2s;margin-left:auto}
  .chevron.open{transform:rotate(180deg)}
  .collapsible{display:none;margin-bottom:10px}
  .collapsible.open{display:block}

  .section{margin-bottom:12px}
  .section-title{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground);margin-bottom:6px;padding-left:2px}

  .table{width:100%;border-collapse:collapse;font-size:11px}
  .table th{text-align:left;color:var(--vscode-descriptionForeground);font-weight:500;font-size:9px;text-transform:uppercase;letter-spacing:1px;padding:3px 6px;border-bottom:1px solid var(--vscode-panel-border);position:sticky;top:0;background:var(--vscode-sideBar-background)}
  .table td{padding:4px 6px;border-bottom:1px solid rgba(128,128,128,.08)}
  .table tr:last-child td{border-bottom:none}
  .table tr:hover td{background:var(--vscode-list-hoverBackground)}
  .num{font-family:monospace;text-align:right}
  .tool-badge{display:inline-block;padding:1px 6px;border-radius:4px;font-size:9px;font-family:monospace;background:rgba(100,100,200,.15);color:var(--vscode-textLink-foreground)}

  .agent-box{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;padding:10px}
  .agent-row{display:flex;justify-content:space-between;align-items:center;padding:4px 0;font-size:11px}
  .agent-row:not(:last-child){border-bottom:1px solid rgba(128,128,128,.08)}
  .agent-label{color:var(--vscode-descriptionForeground)}
  .agent-val{font-family:monospace;font-weight:600}
  .agent-share{font-size:9px;color:var(--vscode-descriptionForeground);margin-top:6px;padding-top:6px;border-top:1px solid var(--vscode-panel-border)}

  /* PRICES */
  .prices-grid{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-bottom:10px}
  .price-field{display:flex;flex-direction:column;gap:3px}
  .price-label{font-size:9px;color:var(--vscode-descriptionForeground);text-transform:uppercase;letter-spacing:1px}
  .price-input{background:var(--vscode-input-background);border:1px solid var(--vscode-input-border,var(--vscode-panel-border));border-radius:4px;color:var(--vscode-input-foreground);padding:4px 7px;font-size:11px;font-family:monospace;width:100%}
  .price-input:focus{outline:1px solid var(--vscode-focusBorder);border-color:var(--vscode-focusBorder)}
  .preset-row{display:flex;gap:6px;margin-bottom:10px;flex-wrap:wrap}
  .preset-btn{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:5px;color:var(--vscode-foreground);padding:3px 10px;font-size:10px;cursor:pointer;transition:all .15s}
  .preset-btn:hover,.preset-btn.active{background:var(--vscode-textLink-foreground);color:var(--vscode-editor-background);border-color:var(--vscode-textLink-foreground)}
  .save-btn{width:100%;background:var(--vscode-textLink-foreground);border:none;border-radius:6px;color:var(--vscode-editor-background);padding:7px;font-size:11px;font-weight:600;cursor:pointer;transition:opacity .15s}
  .save-btn:hover{opacity:.85}
  .save-confirm{font-size:10px;color:#4caf50;text-align:center;margin-top:5px;display:none}

  /* CALENDAR */
  .cal-nav{display:flex;align-items:center;justify-content:space-between;margin-bottom:8px}
  .cal-nav button{background:none;border:1px solid var(--vscode-panel-border);color:var(--vscode-foreground);cursor:pointer;padding:3px 10px;border-radius:5px;font-size:12px}
  .cal-nav button:hover{background:var(--vscode-list-hoverBackground)}
  .cal-month{font-size:12px;font-weight:600}
  .cal-grid{display:grid;grid-template-columns:repeat(7,1fr);gap:2px}
  .cal-hdr{text-align:center;font-size:9px;color:var(--vscode-descriptionForeground);padding:2px 0;text-transform:uppercase}
  .cal-day{text-align:center;padding:5px 2px;border-radius:5px;font-size:11px;cursor:default;min-height:28px;display:flex;flex-direction:column;align-items:center;justify-content:center;border:1px solid transparent}
  .cal-day.has-data{border-color:rgba(100,100,255,.3);cursor:pointer}
  .cal-day.has-data:hover{background:var(--vscode-list-hoverBackground)}
  .cal-day.today{background:var(--vscode-textLink-foreground);color:var(--vscode-editor-background);font-weight:700}
  .cal-day.selected{outline:2px solid var(--vscode-focusBorder);outline-offset:1px}
  .cal-dot{width:4px;height:4px;border-radius:50%;background:var(--vscode-textLink-foreground);margin-top:2px}
  .cal-day.today .cal-dot{background:var(--vscode-editor-background)}

  /* DETAIL */
  .detail{background:var(--vscode-editor-background);border:1px solid var(--vscode-textLink-foreground);border-radius:8px;padding:12px;margin-top:10px;animation:fadeIn .2s ease}
  @keyframes fadeIn{from{opacity:0;transform:translateY(-4px)}to{opacity:1;transform:translateY(0)}}
  .detail-title{font-size:12px;font-weight:700;color:var(--vscode-textLink-foreground);margin-bottom:10px;display:flex;justify-content:space-between;align-items:center}
  .detail-close{background:none;border:none;color:var(--vscode-descriptionForeground);cursor:pointer;font-size:14px}
  .detail-close:hover{color:var(--vscode-foreground)}

  .badge{display:inline-block;padding:1px 5px;border-radius:10px;font-size:9px;font-family:monospace;margin-left:3px}
  .badge-main{background:rgba(0,150,255,.15);color:#4fc3f7}
  .badge-agent{background:rgba(180,0,255,.15);color:#ce93d8}
  .no-data{text-align:center;color:var(--vscode-descriptionForeground);font-size:12px;padding:24px;line-height:1.7}

  /* ACTIVE SESSIONS */
  .active-wrap{margin-bottom:10px}
  .active-title{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground);margin-bottom:6px;display:flex;align-items:center;gap:5px}
  .live-dot{width:6px;height:6px;border-radius:50%;background:#4caf50;animation:pulse 1.6s ease-in-out infinite}
  @keyframes pulse{0%,100%{opacity:1}50%{opacity:.35}}
  .active-card{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;padding:8px 10px;margin-bottom:6px}
  .active-row1{display:flex;justify-content:space-between;align-items:center;font-size:11px;margin-bottom:5px}
  .active-proj{display:flex;align-items:center;gap:6px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;max-width:65%}
  .active-model{font-size:9px;color:var(--vscode-descriptionForeground);font-family:monospace}
  .active-tokens{font-family:monospace;font-size:11px;font-weight:600}
  .active-cost{color:var(--vscode-descriptionForeground);margin-left:6px;font-weight:400}
  .active-bar-bg{height:4px;background:var(--vscode-panel-border);border-radius:2px;overflow:hidden}
  .active-bar-fill{height:100%;border-radius:2px}
  .active-detail{margin-top:8px;padding-top:8px;border-top:1px solid var(--vscode-panel-border)}
  .active-detail-grid{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin-bottom:6px}
  .active-detail-grid > div{display:flex;flex-direction:column;gap:1px}
  .active-detail-row{display:flex;justify-content:space-between;align-items:center;font-size:10px;margin-top:3px}
  .active-detail-label{font-size:9px;color:var(--vscode-descriptionForeground);text-transform:uppercase;letter-spacing:.5px}
  .active-detail-val{font-family:monospace;font-size:11px;font-weight:600}
  .active-detail-hint{font-size:9px;color:var(--vscode-descriptionForeground);margin-top:6px;line-height:1.5}

  /* ENGINE SPLIT */
  .engine-wrap{background:var(--vscode-editor-background);border:1px solid var(--vscode-panel-border);border-radius:8px;padding:10px;margin-bottom:10px}
  .engine-label{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground);margin-bottom:6px}
  .engine-row{display:flex;justify-content:space-between;align-items:center;padding:3px 0;font-size:11px}
  .engine-row:not(:last-child){border-bottom:1px solid rgba(128,128,128,.08)}
  .engine-name{display:flex;align-items:center;gap:6px;color:var(--vscode-foreground)}
  .engine-dot{width:8px;height:8px;border-radius:50%;flex-shrink:0}
  .engine-dot.claude{background:#ce7b4a}
  .engine-dot.codex{background:#10a37f}
  .engine-val{font-family:monospace;text-align:right}
  .engine-cost{color:var(--vscode-descriptionForeground);margin-left:6px}
  .engine-chevron{font-size:8px;color:var(--vscode-descriptionForeground);margin-left:4px}
  .engine-row:hover{background:var(--vscode-list-hoverBackground)}
  .engine-bar-bg{height:5px;background:var(--vscode-panel-border);border-radius:3px;overflow:hidden;margin-top:8px;display:flex}
  .engine-bar-claude{height:100%;background:#ce7b4a}
  .engine-bar-codex{height:100%;background:#10a37f}
</style>
</head>
<body>
<div id="app"><div class="no-data">Lade Token-Daten…</div></div>
<script>
const vscode = acquireVsCodeApi();
let stats = null;
let prices = null;

// Restore persisted state
const saved = vscode.getState() || {};
let currentMonth = saved.month ? new Date(saved.month) : new Date();
currentMonth.setDate(1);
let selectedDay  = saved.selectedDay || null;
let mehrOpen     = saved.mehrOpen    || false;
let projektOpen  = saved.projektOpen || false;
// Default open (unlike the other panels) so existing users don't lose the calendar they always
// had visible before this became collapsible - only respects an explicit prior choice to close it.
let kalenderOpen = saved.kalenderOpen !== undefined ? saved.kalenderOpen : true;
let selectedProject = saved.selectedProject || null;
let selectedActiveSession = saved.selectedActiveSession || null;
// engine-split key -> 'claude' | 'codex' | null, for the per-model breakdown
let expandedEngine = saved.expandedEngine || {};

window.addEventListener('message', e => {
  const msg = e.data;
  if (msg.command === 'stats')       { stats = msg.data; prices = msg.prices; render(); }
  if (msg.command === 'pricesSaved') { document.getElementById('saveConfirm').style.display = 'block'; setTimeout(()=>{ const el=document.getElementById('saveConfirm'); if(el) el.style.display='none'; }, 2000); }
});
vscode.postMessage({ command: 'getStats' });

function saveState() {
  vscode.setState({ month: currentMonth.toISOString(), selectedDay, mehrOpen, projektOpen, kalenderOpen, selectedProject, selectedActiveSession, expandedEngine });
}

function fmt(n) {
  if (!n) return '0';
  if (n >= 1e6) return (n/1e6).toFixed(2)+'M';
  if (n >= 1000) return (n/1000).toFixed(1)+'k';
  return Math.round(n).toString();
}
function fmtEur(e) {
  if (!e || e < 0.000001) return '0,00 €';
  if (e < 0.01) return '< 0,01 €';
  return e.toFixed(2).replace('.',',') + ' €';
}
function toDateStr(d) {
  return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+String(d.getDate()).padStart(2,'0');
}

function render() {
  if (!stats || !stats.hasData) {
    document.getElementById('app').innerHTML = '<div class="no-data">Noch keine Token-Daten.<br><br>Starte eine Claude Code Session.</div>';
    return;
  }
  const s  = stats;
  const cr = s.cacheRate || 0;
  const crColor = cr >= 80 ? '#4caf50' : cr >= 50 ? '#ff9800' : '#f44336';
  const crHint  = cr >= 80 ? 'Sehr effizient' : cr >= 50 ? 'Mittel — könnte besser genutzt werden' : 'Niedrig — wenig Cache-Nutzung';

  document.getElementById('app').innerHTML = \`
    \${renderActiveSessions(s.activeSessions)}
    <div class="cards">
      <div class="card full">
        <div class="card-label">Session</div>
        <div class="card-value">\${fmt(s.session.total)}</div>
        <div class="card-cost">\${fmtEur(s.session.cost_eur)}</div>
        <div class="card-sub">IN \${fmt(s.session.input)} · OUT \${fmt(s.session.output)} · \${s.session.calls} Calls</div>
      </div>
      <div class="card"><div class="card-label">Heute</div><div class="card-value">\${fmt(s.today.total)}</div><div class="card-cost">\${fmtEur(s.today.cost_eur)}</div></div>
      <div class="card"><div class="card-label">Woche</div><div class="card-value">\${fmt(s.week.total)}</div><div class="card-cost">\${fmtEur(s.week.cost_eur)}</div></div>
      <div class="card"><div class="card-label">Monat</div><div class="card-value">\${fmt(s.month.total)}</div><div class="card-cost">\${fmtEur(s.month.cost_eur)}</div></div>
      <div class="card"><div class="card-label">Jahr</div><div class="card-value">\${fmt(s.year.total)}</div><div class="card-cost">\${fmtEur(s.year.cost_eur)}</div></div>
    </div>

    <div class="cache-wrap">
      <div class="cache-header">
        <span class="cache-label">Cache-Effizienz (Session)</span>
        <span class="cache-pct" style="color:\${crColor}">\${cr}%</span>
      </div>
      <div class="cache-bar-bg"><div class="cache-bar-fill" style="width:\${cr}%;background:\${crColor}"></div></div>
      <div class="cache-hint">\${crHint}</div>
    </div>

    \${renderEngineSplit(s.engines.session, 'Session')}

    <button class="panel-btn" onclick="togglePanel('projekt')" style="margin-bottom:6px">
      <span class="panel-btn-left">
        <span class="proj-icon">P</span>
        <span>Projekte</span>
      </span>
      <span class="chevron\${projektOpen?' open':''}" id="chev-projekt">▼</span>
    </button>
    <div class="collapsible\${projektOpen?' open':''}" id="panel-projekt">
      \${renderProjectPanel(s)}
    </div>

    <button class="panel-btn" onclick="togglePanel('kalender')" style="margin-bottom:6px">
      <span class="panel-btn-left">
        <span class="cal-panel-icon">K</span>
        <span>Kalender</span>
      </span>
      <span class="chevron\${kalenderOpen?' open':''}" id="chev-kalender">▼</span>
    </button>
    <div class="collapsible\${kalenderOpen?' open':''}" id="panel-kalender">
      <div id="calendar"></div>
      <div id="detail"></div>
    </div>

    <button class="panel-btn" onclick="togglePanel('mehr')">
      <span class="panel-btn-left">
        <span class="info-icon">i</span>
        <span>Mehr Infos</span>
      </span>
      <span class="chevron\${mehrOpen?' open':''}" id="chev-mehr">▼</span>
    </button>
    <div class="collapsible\${mehrOpen?' open':''}" id="panel-mehr">
      \${renderMehrInfos(s, null)}
    </div>
  \`;

  renderCalendar();
  if (selectedDay && stats.byDay[selectedDay]) showDetail(selectedDay);
}

function togglePanel(id) {
  if (id === 'mehr') mehrOpen = !mehrOpen;
  if (id === 'projekt') projektOpen = !projektOpen;
  if (id === 'kalender') kalenderOpen = !kalenderOpen;
  const panel = document.getElementById('panel-' + id);
  const chev  = document.getElementById('chev-' + id);
  const isOpen = id === 'mehr' ? mehrOpen : id === 'projekt' ? projektOpen : kalenderOpen;
  if (panel) panel.className = 'collapsible' + (isOpen ? ' open' : '');
  if (chev)  chev.className  = 'chevron'     + (isOpen ? ' open' : '');
  saveState();
}

function fmtExact(n) {
  return Math.round(n||0).toLocaleString('de-DE');
}

function activeSessionPct(a) {
  return a.contextWindow ? Math.min(100, Math.round(a.total / a.contextWindow * 100)) : 0;
}

function activeSessionColor(pct) {
  return pct >= 90 ? '#f44336' : pct >= 70 ? '#ff9800' : '#4caf50';
}

function renderActiveSessionDetail(a) {
  const pct = activeSessionPct(a);
  const color = activeSessionColor(pct);
  const remaining = a.contextWindow ? Math.max(0, a.contextWindow - a.total) : null;
  const hint = pct >= 90
    ? 'Fast voll: Claude Code/Codex komprimiert den Verlauf jetzt automatisch (Zusammenfassung älterer Nachrichten) oder verlangt manuelles <code>/compact</code> - danach wird wieder Platz frei, aber Details aus dem komprimierten Teil gehen verloren.'
    : pct >= 70
    ? 'Kontext füllt sich - bei ~90% wird automatisch komprimiert. Mit <code>/compact</code> kannst du das selbst anstoßen, bevor es nötig wird.'
    : 'Noch reichlich Platz im Kontextfenster.';
  const c = a.cumulative || {};
  const compactionHtml = (a.compactionEstimates && a.compactionEstimates.length) ? \`
    <div class="active-detail-row" style="margin-top:4px">
      <span class="active-detail-label">+ \${a.compactionEstimates.length}× Kompression (geschätzt)</span>
      <span class="active-detail-val">~\${fmtExact(a.compactionExtraTokens)} Tokens · ~\${fmtEur(a.compactionExtraCost)}</span>
    </div>
    <div class="active-detail-hint">Anthropic gibt für den Kompressions-Call selbst keine echten Tokenzahlen raus - das ist eine Schätzung aus der Kontextgröße direkt davor plus Länge der Zusammenfassung.</div>
  \` : '';
  return \`
    <div class="active-detail">
      <div class="active-detail-row">
        <span class="active-detail-label">Ganzer Chat bisher (\${c.calls||0} Turns)</span>
        <span class="active-detail-val">\${fmtExact(a.total_with_compaction)} Tokens · \${fmtEur(a.cost_eur)}</span>
      </div>
      <div class="active-detail-grid" style="margin-top:4px">
        <div><span class="active-detail-label">Input (frisch)</span><span class="active-detail-val">\${fmtExact(c.total_input - c.cache_read - c.cache_create)}</span></div>
        <div><span class="active-detail-label">Output</span><span class="active-detail-val">\${fmtExact(c.output)}</span></div>
        <div><span class="active-detail-label">Cache-Read</span><span class="active-detail-val">\${fmtExact(c.cache_read)}</span></div>
        <div><span class="active-detail-label">Cache-Write</span><span class="active-detail-val">\${fmtExact(c.cache_create)}</span></div>
      </div>
      \${compactionHtml}
      <div class="active-detail-row" style="margin-top:6px;padding-top:6px;border-top:1px solid var(--vscode-panel-border)">
        <span class="active-detail-label">Kontext gerade\${a.engine==='claude'?' (Limit geschätzt)':''}</span>
        <span class="active-detail-val">\${fmtExact(a.total)} / \${a.engine==='claude'?'≈':''}\${a.contextWindow ? fmtExact(a.contextWindow) : '?'} (\${pct}%)\${remaining!=null?' · '+fmtExact(remaining)+' frei':''}</span>
      </div>
      <div class="active-bar-bg" style="margin-top:6px"><div class="active-bar-fill" style="width:\${pct}%;background:\${color}"></div></div>
      <div class="active-detail-hint">\${hint}</div>
    </div>
  \`;
}

function renderActiveSessions(sessions) {
  if (!sessions || !sessions.length) return '';
  const rows = sessions.map(a => {
    const pct = activeSessionPct(a);
    const color = activeSessionColor(pct);
    const isOpen = selectedActiveSession === a.id;
    // Codex ids are Windows paths; URL encoding keeps their backslashes safe in inline JS.
    const idAttr = encodeURIComponent(a.id);
    return \`
      <div class="active-card">
        <div class="active-row1" onclick="selectActiveSession('\${idAttr}')" style="cursor:pointer">
          <span class="active-proj">
            <span class="engine-dot \${a.engine}"></span>
            <span title="\${a.project}">\${a.project}</span>
            <span class="active-model">\${a.model||''}</span>
          </span>
          <span class="active-tokens">\${fmtExact(a.total_with_compaction)}<span class="active-cost">\${fmtEur(a.cost_eur)}</span></span>
        </div>
        <div class="active-bar-bg"><div class="active-bar-fill" style="width:\${pct}%;background:\${color}"></div></div>
        \${isOpen ? renderActiveSessionDetail(a) : ''}
      </div>
    \`;
  }).join('');
  return \`
    <div class="active-wrap">
      <div class="active-title"><span class="live-dot"></span>Aktive Chats (\${sessions.length})</div>
      \${rows}
    </div>
  \`;
}

function selectActiveSession(encodedId) {
  const id = decodeURIComponent(encodedId);
  selectedActiveSession = selectedActiveSession === id ? null : id;
  saveState();
  render();
}

function renderModelRows(models) {
  if (!models || !models.length) {
    return '<tr><td colspan="3" style="color:var(--vscode-descriptionForeground);font-size:10px;padding:6px">Keine Modell-Daten</td></tr>';
  }
  return models.map(m => \`<tr>
    <td style="max-width:130px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="\${m.model}">\${m.model}</td>
    <td class="num">\${fmt(m.total)}</td>
    <td class="num">\${fmtEur(m.cost_eur)}</td>
  </tr>\`).join('');
}

// label is also the toggle key, so several engine-splits (Session/Heute/Projekt/...) can be open
// independently instead of sharing one global state.
function renderEngineSplit(eng, label) {
  if (!eng) return '';
  const c = eng.claude, x = eng.codex;
  if (!c.calls && !x.calls) return '';
  const totalCost = (c.cost_eur||0) + (x.cost_eur||0);
  const claudePct = totalCost > 0 ? Math.round((c.cost_eur||0) / totalCost * 100) : (c.calls ? 100 : 0);
  const key = String(label).replace(/[^a-zA-Z0-9]/g, '');
  const openEngine = expandedEngine[key];
  const modelTable = models => \`
    <table class="table" style="margin-top:4px">
      <thead><tr><th>Modell</th><th class="num">Tokens</th><th class="num">Kosten</th></tr></thead>
      <tbody>\${renderModelRows(models)}</tbody>
    </table>\`;
  return \`
    <div class="engine-wrap">
      <div class="engine-label">Claude vs. Codex (\${label})</div>
      <div class="engine-row" onclick="toggleEngineModels('\${key}','claude')" style="cursor:pointer">
        <span class="engine-name"><span class="engine-dot claude"></span>Claude<span class="engine-chevron">\${openEngine==='claude'?'▲':'▼'}</span></span>
        <span class="engine-val">\${fmt(c.total)}<span class="engine-cost">\${fmtEur(c.cost_eur)}</span></span>
      </div>
      \${openEngine === 'claude' ? modelTable(c.models) : ''}
      <div class="engine-row" onclick="toggleEngineModels('\${key}','codex')" style="cursor:pointer">
        <span class="engine-name"><span class="engine-dot codex"></span>Codex<span class="engine-chevron">\${openEngine==='codex'?'▲':'▼'}</span></span>
        <span class="engine-val">\${fmt(x.total)}<span class="engine-cost">\${fmtEur(x.cost_eur)}</span></span>
      </div>
      \${openEngine === 'codex' ? modelTable(x.models) : ''}
      <div class="engine-bar-bg">
        <div class="engine-bar-claude" style="width:\${claudePct}%"></div>
        <div class="engine-bar-codex" style="width:\${100-claudePct}%"></div>
      </div>
    </div>
  \`;
}

function toggleEngineModels(key, engine) {
  expandedEngine[key] = expandedEngine[key] === engine ? null : engine;
  saveState();
  render();
}

function renderMehrInfos(s, dayData) {
  const tools = dayData ? dayData.toolBreakdown : s.toolBreakdown;
  const turns = dayData ? dayData.topTurns      : s.topTurns;
  const ag    = dayData ? null                  : s.subagentStats;

  const toolRows = (tools && tools.length)
    ? tools.map(t => \`<tr><td><span class="tool-badge">\${t.tool}</span></td><td class="num">\${t.calls}</td></tr>\`).join('')
    : '<tr><td colspan="2" style="color:var(--vscode-descriptionForeground);font-size:10px;padding:6px">Kommen nach dem nächsten Call</td></tr>';

  const turnRows = (turns && turns.length)
    ? turns.map(t => \`<tr>
        <td>\${t.time?t.time.split(' ')[1]:'--'} <span class="badge \${t.source==='subagent'?'badge-agent':'badge-main'}">\${t.source||'main'}</span></td>
        <td class="num">\${fmt(t.total)}</td>
        <td class="num" style="color:var(--vscode-descriptionForeground)">\${fmtEur(t.cost_eur||0)}</td>
      </tr>\`).join('')
    : '<tr><td colspan="3" style="color:var(--vscode-descriptionForeground);font-size:10px;padding:6px">Keine Daten</td></tr>';

  const agHtml = ag ? \`
    <div class="section">
      <div class="section-title">Subagents (Session)</div>
      <div class="agent-box">
        <div class="agent-row"><span class="agent-label">Gespawnt</span><span class="agent-val">\${ag.count}×</span></div>
        <div class="agent-row"><span class="agent-label">Ø Tokens/Agent</span><span class="agent-val">\${fmt(ag.avgTokens)}</span></div>
        <div class="agent-row"><span class="agent-label">Agent-Kosten</span><span class="agent-val">\${fmtEur(ag.totalCost)}</span></div>
        <div class="agent-row"><span class="agent-label">Main-Kosten</span><span class="agent-val">\${fmtEur(ag.mainCost)}</span></div>
        \${ag.totalCost+ag.mainCost>0?\`<div class="agent-share">Agents = \${Math.round(ag.totalCost/(ag.totalCost+ag.mainCost)*100)}% der Session-Kosten</div>\`:''}
      </div>
    </div>
  \` : '';

  const dayProjHtml = (dayData && dayData.projects && dayData.projects.length > 1) ? \`
    <div class="section">
      <div class="section-title">Projekte (Tag)</div>
      <table class="table">
        <thead><tr><th>Projekt</th><th class="num">Tokens</th><th class="num">Kosten</th></tr></thead>
        <tbody>\${dayData.projects.map(p => \`<tr><td style="max-width:110px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="\${p.name}">\${p.name}</td><td class="num">\${fmt(p.total)}</td><td class="num">\${fmtEur(p.cost_eur)}</td></tr>\`).join('')}</tbody>
      </table>
    </div>
  \` : '';

  const enginePeriods = (!dayData && s.engines) ? \`
    \${renderEngineSplit(s.engines.today, 'Heute')}
    \${renderEngineSplit(s.engines.week,  'Woche')}
    \${renderEngineSplit(s.engines.month, 'Monat')}
    \${renderEngineSplit(s.engines.year,  'Jahr')}
  \` : '';

  return \`
    \${dayProjHtml}
    \${enginePeriods}
    <div class="section">
      <div class="section-title">Tool-Breakdown</div>
      <table class="table"><thead><tr><th>Tool</th><th class="num">Calls</th></tr></thead><tbody>\${toolRows}</tbody></table>
    </div>
    <div class="section">
      <div class="section-title">Längste Turns (Top 5)</div>
      <table class="table"><thead><tr><th>Zeit</th><th class="num">Tokens</th><th class="num">Kosten</th></tr></thead><tbody>\${turnRows}</tbody></table>
    </div>
    \${agHtml}
  \`;
}

function renderProjectPanel(s) {
  if (!s.projects || !s.projects.length || (s.projects.length === 1 && s.projects[0].name === 'Unbekannt')) {
    return '<div style="color:var(--vscode-descriptionForeground);font-size:11px;padding:8px 4px">Kein <code>project</code>-Feld im Token-Log gefunden.<br>Hook-Skripte müssen das Feld <code>project</code> schreiben (z.B. basename des cwd).</div>';
  }
  const rows = s.projects.map(p => \`
    <tr class="proj-row" onclick="selectProject('\${p.name.replace(/'/g,"\\\\'")}')" style="cursor:pointer">
      <td style="max-width:110px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="\${p.name}">\${p.name}</td>
      <td class="num">\${fmt(p.total)}</td>
      <td class="num">\${fmtEur(p.cost_eur)}</td>
      <td class="num">\${p.calls}</td>
    </tr>
  \`).join('');
  const scrollStyle = s.projects.length > 5 ? 'max-height:190px;overflow-y:auto' : '';
  return \`
    <div style="\${scrollStyle}">
      <table class="table">
        <thead><tr><th>Projekt</th><th class="num">Tokens</th><th class="num">Kosten</th><th class="num">Calls</th></tr></thead>
        <tbody>\${rows}</tbody>
      </table>
    </div>
    <div id="project-detail">\${selectedProject ? renderProjectDetail(s, selectedProject) : ''}</div>
  \`;
}

function renderProjectDetail(s, name) {
  const p = s.projects.find(x => x.name === name);
  if (!p) return '';
  const turnRows = (p.topTurns && p.topTurns.length)
    ? p.topTurns.map(t => \`<tr>
        <td>\${t.time?t.time.split(' ')[1]:'--'} <span class="badge \${t.source==='subagent'?'badge-agent':'badge-main'}">\${t.source||'main'}</span></td>
        <td class="num">\${fmt(t.total)}</td>
        <td class="num" style="color:var(--vscode-descriptionForeground)">\${fmtEur(t.cost_eur||0)}</td>
      </tr>\`).join('')
    : '<tr><td colspan="3" style="color:var(--vscode-descriptionForeground);font-size:10px;padding:6px">Keine Daten</td></tr>';
  const toolRows = (p.toolBreakdown && p.toolBreakdown.length)
    ? p.toolBreakdown.map(t => \`<tr><td><span class="tool-badge">\${t.tool}</span></td><td class="num">\${t.calls}</td></tr>\`).join('')
    : '<tr><td colspan="2" style="color:var(--vscode-descriptionForeground);font-size:10px;padding:6px">Keine Tool-Daten</td></tr>';
  return \`
    <div class="detail">
      <div class="detail-title">
        <span>\${name}</span>
        <button class="detail-close" onclick="selectProject('\${name.replace(/'/g,"\\\\'")}')">✕</button>
      </div>
      \${renderEngineSplit(p.engines, 'Projekt')}
      <div class="section">
        <div class="section-title">Längste Turns (Top 5)</div>
        <table class="table"><thead><tr><th>Zeit</th><th class="num">Tokens</th><th class="num">Kosten</th></tr></thead><tbody>\${turnRows}</tbody></table>
      </div>
      <div class="section">
        <div class="section-title">Tool-Breakdown</div>
        <table class="table"><thead><tr><th>Tool</th><th class="num">Calls</th></tr></thead><tbody>\${toolRows}</tbody></table>
      </div>
    </div>
  \`;
}

function selectProject(name) {
  selectedProject = selectedProject === name ? null : name;
  saveState();
  const el = document.getElementById('project-detail');
  if (el) el.innerHTML = selectedProject ? renderProjectDetail(stats, selectedProject) : '';
}

function renderCalendar() {
  const cal = document.getElementById('calendar');
  if (!cal || !stats) return;
  const year  = currentMonth.getFullYear();
  const month = currentMonth.getMonth();
  const todayS = toDateStr(new Date());
  const monthName = currentMonth.toLocaleString('de-DE', { month:'long', year:'numeric' });

  let html = \`<div class="cal-nav">
    <button onclick="prevMonth()">‹</button>
    <span class="cal-month">\${monthName}</span>
    <button onclick="nextMonth()">›</button>
  </div><div class="cal-grid">\`;

  ['Mo','Di','Mi','Do','Fr','Sa','So'].forEach(d => { html += \`<div class="cal-hdr">\${d}</div>\`; });

  let dow = new Date(year, month, 1).getDay();
  dow = dow === 0 ? 6 : dow - 1;
  for (let i = 0; i < dow; i++) html += '<div class="cal-day"></div>';

  const daysInMonth = new Date(year, month+1, 0).getDate();
  for (let d = 1; d <= daysInMonth; d++) {
    const ds  = \`\${year}-\${String(month+1).padStart(2,'0')}-\${String(d).padStart(2,'0')}\`;
    const has = stats.byDay[ds];
    const isTd  = ds === todayS;
    const isSel = ds === selectedDay;
    let cls = 'cal-day' + (has?' has-data':'') + (isTd?' today':'') + (isSel?' selected':'');
    html += \`<div class="\${cls}" \${has?'onclick="selectDay(\\\''+ds+'\\\')"':''}>\${d}\${has?'<div class="cal-dot"></div>':''}</div>\`;
  }
  html += '</div>';
  cal.innerHTML = html;
}

function selectDay(ds) {
  if (!stats || !stats.byDay[ds]) return;
  selectedDay = selectedDay === ds ? null : ds;
  saveState();
  renderCalendar();
  const det = document.getElementById('detail');
  if (!det) return;
  selectedDay ? showDetail(selectedDay) : (det.innerHTML = '');
}

function showDetail(ds) {
  const d   = stats.byDay[ds];
  const det = document.getElementById('detail');
  if (!d || !det) return;
  const label = new Date(ds+'T12:00:00').toLocaleDateString('de-DE', { weekday:'long', day:'numeric', month:'long', year:'numeric' });
  const cr = d.total_input>0 ? Math.round((d.cache_read||0)/d.total_input*100) : 0;
  const crColor = cr>=80?'#4caf50':cr>=50?'#ff9800':'#f44336';

  det.innerHTML = \`<div class="detail">
    <div class="detail-title">
      <span>\${label}</span>
      <button class="detail-close" onclick="selectDay('\${ds}')">✕</button>
    </div>
    <div class="cards" style="margin-bottom:8px">
      <div class="card full"><div class="card-label">Gesamt</div><div class="card-value">\${fmt(d.total)}</div><div class="card-cost">\${fmtEur(d.cost_eur)}</div><div class="card-sub">\${d.calls} Calls · \${d.agents} Agents</div></div>
      <div class="card"><div class="card-label">Input</div><div class="card-value">\${fmt(d.input)}</div></div>
      <div class="card"><div class="card-label">Output</div><div class="card-value">\${fmt(d.output)}</div></div>
    </div>
    <div class="cache-wrap" style="margin-bottom:8px">
      <div class="cache-header"><span class="cache-label">Cache-Effizienz</span><span class="cache-pct" style="color:\${crColor}">\${cr}%</span></div>
      <div class="cache-bar-bg"><div class="cache-bar-fill" style="width:\${cr}%;background:\${crColor}"></div></div>
    </div>
    \${renderMehrInfos(stats, d)}
  </div>\`;
}

function prevMonth() {
  currentMonth.setMonth(currentMonth.getMonth()-1);
  selectedDay = null;
  saveState();
  renderCalendar();
  const det = document.getElementById('detail');
  if (det) det.innerHTML = '';
}
function nextMonth() {
  currentMonth.setMonth(currentMonth.getMonth()+1);
  selectedDay = null;
  saveState();
  renderCalendar();
  const det = document.getElementById('detail');
  if (det) det.innerHTML = '';
}
</script>
</body>
</html>`;
}

module.exports = { activate };
