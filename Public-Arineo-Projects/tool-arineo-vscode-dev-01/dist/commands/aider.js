"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
Object.defineProperty(exports, "__esModule", { value: true });
exports.runAiderCommand = runAiderCommand;
const vscode = __importStar(require("vscode"));
const child_process_1 = require("child_process");
const CLOUD_MODELS = [
    { label: 'Claude Sonnet 4.5', description: 'Anthropic', flag: '--model claude-sonnet-4-5' },
    { label: 'Claude Opus 4.5', description: 'Anthropic', flag: '--model claude-opus-4-5' },
    { label: 'Claude Haiku 4.5', description: 'Anthropic', flag: '--model claude-haiku-4-5' },
    { label: 'GPT-4o', description: 'OpenAI', flag: '--model gpt-4o' },
    { label: 'GPT-4 Turbo', description: 'OpenAI', flag: '--model gpt-4-turbo' },
    { label: 'DeepSeek', description: 'DeepSeek', flag: '--model deepseek' },
    { label: 'Standard (kein Flag)', description: '', flag: '' },
];
function getOllamaModels() {
    try {
        const output = (0, child_process_1.execSync)('ollama list', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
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
    }
    catch {
        return [];
    }
}
async function runAiderCommand() {
    try {
        (0, child_process_1.execSync)('which aider', { stdio: 'ignore' });
    }
    catch {
        const result = await vscode.window.showErrorMessage('aider ist nicht im PATH gefunden. Bitte zuerst installieren: pip install aider-chat', 'Dokumentation öffnen');
        if (result === 'Dokumentation öffnen') {
            vscode.env.openExternal(vscode.Uri.parse('https://aider.chat/docs/install.html'));
        }
        return;
    }
    const ollamaModels = getOllamaModels();
    const allModels = [
        ...ollamaModels,
        ...(ollamaModels.length > 0 ? [{ label: '── Cloud Modelle ──', description: '', flag: '__separator__' }] : []),
        ...CLOUD_MODELS,
    ];
    const picked = await vscode.window.showQuickPick(allModels.map(m => ({ label: m.label, description: m.description })), { placeHolder: 'Welches Modell soll Aider verwenden?' });
    if (!picked || picked.label.startsWith('──')) {
        return;
    }
    const model = allModels.find(m => m.label === picked.label);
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
