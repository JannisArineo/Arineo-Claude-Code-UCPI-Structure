import * as vscode from 'vscode';
import { execSync } from 'child_process';

interface ModelEntry {
  label: string;
  description: string;
  flag: string;
}

const CLOUD_MODELS: ModelEntry[] = [
  { label: 'Claude Sonnet 4.5',    description: 'Anthropic',  flag: '--model claude-sonnet-4-5' },
  { label: 'Claude Opus 4.5',      description: 'Anthropic',  flag: '--model claude-opus-4-5' },
  { label: 'Claude Haiku 4.5',     description: 'Anthropic',  flag: '--model claude-haiku-4-5' },
  { label: 'GPT-4o',               description: 'OpenAI',     flag: '--model gpt-4o' },
  { label: 'GPT-4 Turbo',          description: 'OpenAI',     flag: '--model gpt-4-turbo' },
  { label: 'DeepSeek',             description: 'DeepSeek',   flag: '--model deepseek' },
  { label: 'Standard (kein Flag)', description: '',            flag: '' },
];

function getOllamaModels(): ModelEntry[] {
  try {
    const output = execSync('ollama list', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    return output
      .split('\n')
      .slice(1)
      .map(line => line.trim().split(/\s+/)[0])
      .filter(name => !!name)
      .map(name => ({
        label: name,
        description: 'Lokal (Ollama)',
        flag: `--model ollama/${name}`
      }));
  } catch {
    return [];
  }
}

export async function runAiderCommand(): Promise<void> {
  try {
    execSync('which aider', { stdio: 'ignore' });
  } catch {
    const result = await vscode.window.showErrorMessage(
      'aider ist nicht im PATH gefunden. Bitte zuerst installieren: pip install aider-chat',
      'Dokumentation öffnen'
    );
    if (result === 'Dokumentation öffnen') {
      vscode.env.openExternal(vscode.Uri.parse('https://aider.chat/docs/install.html'));
    }
    return;
  }

  const ollamaModels = getOllamaModels();
  const allModels: ModelEntry[] = [
    ...ollamaModels,
    ...(ollamaModels.length > 0 ? [{ label: '── Cloud Modelle ──', description: '', flag: '__separator__' }] : []),
    ...CLOUD_MODELS,
  ];

  const picked = await vscode.window.showQuickPick(
    allModels.map(m => ({ label: m.label, description: m.description })),
    { placeHolder: 'Welches Modell soll Aider verwenden?' }
  );
  if (!picked || picked.label.startsWith('──')) {
    return;
  }

  const model = allModels.find(m => m.label === picked.label)!;
  const isOllama = model.flag.includes('ollama/');
  const cmd = model.flag ? `aider ${model.flag}` : 'aider';

  const workspaceFolder = vscode.workspace.workspaceFolders?.[0];
  const terminal = vscode.window.createTerminal({
    name: `Aider (${picked.label})`,
    cwd: workspaceFolder?.uri.fsPath,
    env: isOllama ? { OLLAMA_API_BASE: 'http://localhost:11434' } : undefined
  });
  terminal.show();
  terminal.sendText(cmd);
}
