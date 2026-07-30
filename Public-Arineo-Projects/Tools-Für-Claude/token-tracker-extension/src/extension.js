const vscode = require('vscode');
const fs = require('fs');
const path = require('path');
const os = require('os');

const TRACKER_DIR      = path.join(os.homedir(), 'token-tracker');
const LOG_FILE         = path.join(TRACKER_DIR, 'token-log.json');
const TOOL_FILE        = path.join(TRACKER_DIR, 'tool-log.json');
const PRICES_FILE      = path.join(TRACKER_DIR, 'prices.json');
const CODEX_SESSIONS_DIR = path.join(os.homedir(), '.codex', 'sessions');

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
      if (msg.command === 'getStats')   this._sendStats();
      if (msg.command === 'savePrices') this._savePrices(msg.prices);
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
    this._view.webview.postMessage({ command: 'stats', data: stats, prices });
  }

  _savePrices(prices) {
    try {
      const existing = loadJson(PRICES_FILE) || {};
      const updated = Object.assign(existing, prices);
      fs.writeFileSync(PRICES_FILE, JSON.stringify(updated, null, 2), 'utf8');
      this._sendStats();
      this._view.webview.postMessage({ command: 'pricesSaved' });
    } catch (e) {
      vscode.window.showErrorMessage('Preise konnten nicht gespeichert werden: ' + e.message);
    }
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

// Parses one Codex CLI rollout file into token-log-shaped entries.
// Codex's token_count events report cumulative + last-turn usage directly (no hooks available),
// so each event becomes one "turn" entry analogous to a Claude Stop-hook entry.
function parseCodexFile(file) {
  let raw;
  try { raw = fs.readFileSync(file, 'utf8'); } catch { return []; }
  const lines = raw.split('\n');
  let project = 'Unbekannt';
  const entries = [];

  for (const line of lines) {
    if (!line.trim()) continue;
    let d;
    try { d = JSON.parse(line); } catch { continue; }

    if (d.type === 'session_meta' && d.payload && d.payload.cwd) {
      project = path.basename(String(d.payload.cwd).replace(/[\\/]+$/, '')) || 'Unbekannt';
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
      const output      = last.output_tokens || 0;
      entries.push({
        time,
        total: totalInput + output,
        total_input: totalInput,
        output,
        cache_read: cacheRead,
        cache_create: 0,
        source: 'main',
        project,
        engine: 'codex',
      });
    }
  }
  return entries;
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
  if (e.cwd) return path.basename(String(e.cwd).replace(/[\\/]+$/, '')) || 'Unbekannt';
  return 'Unbekannt';
}

function dateStr(d) {
  return d.getFullYear() + '-' + String(d.getMonth()+1).padStart(2,'0') + '-' + String(d.getDate()).padStart(2,'0');
}

function calcCost(entry, p) {
  if (entry.cost_eur != null) return entry.cost_eur;
  const isCodex = entry.engine === 'codex';
  const rates = isCodex
    ? { input: p.codex_input_per_m || 1.25, output: p.codex_output_per_m || 10, cacheRead: p.codex_cache_read_per_m || 0.125, cacheWrite: 0 }
    : { input: p.input_per_m || 3, output: p.output_per_m || 15, cacheRead: p.cache_read_per_m || 0.30, cacheWrite: p.cache_write_per_m || 3.75 };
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

function byEngine(entries, prices) {
  const claude = entries.filter(e => e.engine !== 'codex');
  const codex  = entries.filter(e => e.engine === 'codex');
  return { claude: aggEntries(claude, prices), codex: aggEntries(codex, prices) };
}

function computeStats(tokenLog, toolLog, prices) {
  if (!tokenLog.length) return { hasData: false };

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
    d.topTurns = d.entries.slice().sort((a,b) => (b.total||0)-(a.total||0)).slice(0,5);
    const dayByProject = {};
    for (const e of d.entries) {
      const proj = projectOf(e);
      if (!dayByProject[proj]) dayByProject[proj] = [];
      dayByProject[proj].push(e);
    }
    d.projects = Object.entries(dayByProject)
      .map(([name, es]) => ({ name, ...aggEntries(es, prices) }))
      .sort((a, b) => (b.cost_eur || 0) - (a.cost_eur || 0));
  }

  const byProject = {};
  for (const e of tokenLog) {
    const proj = projectOf(e);
    if (!byProject[proj]) byProject[proj] = [];
    byProject[proj].push(e);
  }
  const projects = Object.entries(byProject)
    .map(([name, entries]) => ({ name, ...aggEntries(entries, prices) }))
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
    topTurns: tokenLog.slice().sort((a,b) => (b.total||0)-(a.total||0)).slice(0,5),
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
  .chevron{font-size:9px;color:var(--vscode-descriptionForeground);transition:transform .2s;margin-left:auto}
  .chevron.open{transform:rotate(180deg)}
  .collapsible{display:none;margin-bottom:10px}
  .collapsible.open{display:block}

  .section{margin-bottom:12px}
  .section-title{font-size:9px;text-transform:uppercase;letter-spacing:1.5px;color:var(--vscode-descriptionForeground);margin-bottom:6px;padding-left:2px}

  .table{width:100%;border-collapse:collapse;font-size:11px}
  .table th{text-align:left;color:var(--vscode-descriptionForeground);font-weight:500;font-size:9px;text-transform:uppercase;letter-spacing:1px;padding:3px 6px;border-bottom:1px solid var(--vscode-panel-border)}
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
let preisOpen    = saved.preisOpen   || false;
let projektOpen  = saved.projektOpen || false;

window.addEventListener('message', e => {
  const msg = e.data;
  if (msg.command === 'stats')       { stats = msg.data; prices = msg.prices; render(); }
  if (msg.command === 'pricesSaved') { document.getElementById('saveConfirm').style.display = 'block'; setTimeout(()=>{ const el=document.getElementById('saveConfirm'); if(el) el.style.display='none'; }, 2000); }
});
vscode.postMessage({ command: 'getStats' });

function saveState() {
  vscode.setState({ month: currentMonth.toISOString(), selectedDay, mehrOpen, preisOpen, projektOpen });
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

    <button class="panel-btn" onclick="togglePanel('preis')" style="margin-bottom:6px">
      <span class="panel-btn-left">
        <span class="gear-icon">⚙</span>
        <span>Modell-Preise</span>
      </span>
      <span class="chevron\${preisOpen?' open':''}" id="chev-preis">▼</span>
    </button>
    <div class="collapsible\${preisOpen?' open':''}" id="panel-preis">
      \${renderPreisPanel()}
    </div>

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

    <div class="section-title" style="margin-top:4px">Kalender</div>
    <div id="calendar"></div>
    <div id="detail"></div>
  \`;

  renderCalendar();
  if (selectedDay && stats.byDay[selectedDay]) showDetail(selectedDay);
}

function togglePanel(id) {
  if (id === 'mehr') mehrOpen = !mehrOpen;
  if (id === 'preis') preisOpen = !preisOpen;
  if (id === 'projekt') projektOpen = !projektOpen;
  const panel = document.getElementById('panel-' + id);
  const chev  = document.getElementById('chev-' + id);
  const isOpen = id === 'mehr' ? mehrOpen : id === 'preis' ? preisOpen : projektOpen;
  if (panel) panel.className = 'collapsible' + (isOpen ? ' open' : '');
  if (chev)  chev.className  = 'chevron'     + (isOpen ? ' open' : '');
  saveState();
}

function renderEngineSplit(eng, label) {
  if (!eng) return '';
  const c = eng.claude, x = eng.codex;
  if (!c.calls && !x.calls) return '';
  const totalCost = (c.cost_eur||0) + (x.cost_eur||0);
  const claudePct = totalCost > 0 ? Math.round((c.cost_eur||0) / totalCost * 100) : (c.calls ? 100 : 0);
  return \`
    <div class="engine-wrap">
      <div class="engine-label">Claude vs. Codex (\${label})</div>
      <div class="engine-row">
        <span class="engine-name"><span class="engine-dot claude"></span>Claude</span>
        <span class="engine-val">\${fmt(c.total)}<span class="engine-cost">\${fmtEur(c.cost_eur)}</span></span>
      </div>
      <div class="engine-row">
        <span class="engine-name"><span class="engine-dot codex"></span>Codex</span>
        <span class="engine-val">\${fmt(x.total)}<span class="engine-cost">\${fmtEur(x.cost_eur)}</span></span>
      </div>
      <div class="engine-bar-bg">
        <div class="engine-bar-claude" style="width:\${claudePct}%"></div>
        <div class="engine-bar-codex" style="width:\${100-claudePct}%"></div>
      </div>
    </div>
  \`;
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

function renderPreisPanel() {
  const p = prices || {};
  const presetNames = ['Sonnet 4.6', 'Opus 4.8', 'Haiku 4.5'];
  const currentPreset = p.preset || 'Sonnet 4.6';
  const codexPresetNames = ['GPT-5 (Codex)', 'GPT-5 mini (Codex)'];
  const currentCodexPreset = p.codexPreset || 'GPT-5 (Codex)';

  const presetBtns = presetNames.map(name =>
    \`<button class="preset-btn\${name===currentPreset?' active':''}" onclick="applyPreset('\${name}')">\${name}</button>\`
  ).join('');
  const codexPresetBtns = codexPresetNames.map(name =>
    \`<button class="preset-btn codex-preset-btn\${name===currentCodexPreset?' active':''}" onclick="applyCodexPreset('\${name}')">\${name}</button>\`
  ).join('');

  return \`
    <div class="section">
      <div class="section-title">Claude – Preset</div>
      <div class="preset-row">\${presetBtns}</div>
      <div class="section-title">Claude – Preise (USD / 1M Tokens)</div>
      <div class="prices-grid">
        <div class="price-field"><label class="price-label">Input</label><input class="price-input" id="p-input" type="number" step="0.01" value="\${p.input_per_m||3}"></div>
        <div class="price-field"><label class="price-label">Output</label><input class="price-input" id="p-output" type="number" step="0.01" value="\${p.output_per_m||15}"></div>
        <div class="price-field"><label class="price-label">Cache Read</label><input class="price-input" id="p-cr" type="number" step="0.01" value="\${p.cache_read_per_m||0.30}"></div>
        <div class="price-field"><label class="price-label">Cache Write</label><input class="price-input" id="p-cw" type="number" step="0.01" value="\${p.cache_write_per_m||3.75}"></div>
      </div>

      <div class="section-title">Codex – Preset</div>
      <div class="preset-row">\${codexPresetBtns}</div>
      <div class="section-title">Codex – Preise (USD / 1M Tokens)</div>
      <div class="prices-grid">
        <div class="price-field"><label class="price-label">Input</label><input class="price-input" id="p-codex-input" type="number" step="0.01" value="\${p.codex_input_per_m||1.25}"></div>
        <div class="price-field"><label class="price-label">Output</label><input class="price-input" id="p-codex-output" type="number" step="0.01" value="\${p.codex_output_per_m||10}"></div>
        <div class="price-field"><label class="price-label">Cache Read</label><input class="price-input" id="p-codex-cr" type="number" step="0.01" value="\${p.codex_cache_read_per_m||0.125}"></div>
      </div>

      <div class="price-field" style="margin-bottom:10px">
        <label class="price-label">USD → EUR Kurs</label>
        <input class="price-input" id="p-eur" type="number" step="0.001" value="\${p.usd_to_eur||0.92}">
      </div>
      <button class="save-btn" onclick="savePrices()">Speichern & neu berechnen</button>
      <div class="save-confirm" id="saveConfirm">✓ Gespeichert</div>
    </div>
  \`;
}

function renderProjectPanel(s) {
  if (!s.projects || !s.projects.length || (s.projects.length === 1 && s.projects[0].name === 'Unbekannt')) {
    return '<div style="color:var(--vscode-descriptionForeground);font-size:11px;padding:8px 4px">Kein <code>project</code>-Feld im Token-Log gefunden.<br>Hook-Skripte müssen das Feld <code>project</code> schreiben (z.B. basename des cwd).</div>';
  }
  const rows = s.projects.map(p => \`
    <tr>
      <td style="max-width:110px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="\${p.name}">\${p.name}</td>
      <td class="num">\${fmt(p.total)}</td>
      <td class="num">\${fmtEur(p.cost_eur)}</td>
      <td class="num">\${p.calls}</td>
    </tr>
  \`).join('');
  return \`
    <table class="table">
      <thead><tr><th>Projekt</th><th class="num">Tokens</th><th class="num">Kosten</th><th class="num">Calls</th></tr></thead>
      <tbody>\${rows}</tbody>
    </table>
  \`;
}

function applyPreset(name) {
  if (!prices || !prices.presets || !prices.presets[name]) return;
  const p = prices.presets[name];
  const set = (id, val) => { const el = document.getElementById(id); if (el) el.value = val; };
  set('p-input',  p.input_per_m);
  set('p-output', p.output_per_m);
  set('p-cr',     p.cache_read_per_m);
  set('p-cw',     p.cache_write_per_m);
  // Update active button (Claude presets only)
  document.querySelectorAll('.preset-btn:not(.codex-preset-btn)').forEach(b => b.classList.toggle('active', b.textContent === name));
}

function applyCodexPreset(name) {
  if (!prices || !prices.codexPresets || !prices.codexPresets[name]) return;
  const p = prices.codexPresets[name];
  const set = (id, val) => { const el = document.getElementById(id); if (el) el.value = val; };
  set('p-codex-input',  p.input_per_m);
  set('p-codex-output', p.output_per_m);
  set('p-codex-cr',     p.cache_read_per_m);
  document.querySelectorAll('.codex-preset-btn').forEach(b => b.classList.toggle('active', b.textContent === name));
}

function savePrices() {
  const get = id => { const el = document.getElementById(id); return el ? parseFloat(el.value) || 0 : 0; };
  let preset = 'Custom';
  document.querySelectorAll('.preset-btn:not(.codex-preset-btn)').forEach(b => { if (b.classList.contains('active')) preset = b.textContent; });
  let codexPreset = 'Custom';
  document.querySelectorAll('.codex-preset-btn').forEach(b => { if (b.classList.contains('active')) codexPreset = b.textContent; });
  vscode.postMessage({ command: 'savePrices', prices: {
    preset,
    input_per_m:       get('p-input'),
    output_per_m:      get('p-output'),
    cache_read_per_m:  get('p-cr'),
    cache_write_per_m: get('p-cw'),
    codexPreset,
    codex_input_per_m:      get('p-codex-input'),
    codex_output_per_m:     get('p-codex-output'),
    codex_cache_read_per_m: get('p-codex-cr'),
    usd_to_eur: get('p-eur'),
  }});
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
