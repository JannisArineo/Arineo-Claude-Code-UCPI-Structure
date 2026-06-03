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
exports.gitPrCommand = gitPrCommand;
const vscode = __importStar(require("vscode"));
const child_process_1 = require("child_process");
async function gitPrCommand() {
    const workspaceRoot = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
    if (!workspaceRoot) {
        vscode.window.showErrorMessage('Kein Workspace geöffnet.');
        return;
    }
    // gh CLI verfügbar?
    try {
        (0, child_process_1.execSync)('gh --version', { stdio: 'ignore' });
    }
    catch {
        vscode.window.showErrorMessage('gh CLI nicht gefunden. Installiere es unter https://cli.github.com');
        return;
    }
    // Aktuellen Branch und letzten Commit ermitteln
    let branch = '';
    let lastCommit = '';
    try {
        branch = (0, child_process_1.execSync)('git rev-parse --abbrev-ref HEAD', { cwd: workspaceRoot }).toString().trim();
        lastCommit = (0, child_process_1.execSync)('git log -1 --pretty=%s', { cwd: workspaceRoot }).toString().trim();
    }
    catch {
        vscode.window.showErrorMessage('Git-Informationen konnten nicht gelesen werden.');
        return;
    }
    if (branch === 'master' || branch === 'main') {
        vscode.window.showWarningMessage(`Du bist auf '${branch}' — PR von diesem Branch anlegen?`);
    }
    // PR-Titel vorausfüllen mit letztem Commit
    const title = await vscode.window.showInputBox({
        title: 'Pull Request erstellen',
        prompt: 'PR-Titel',
        value: lastCommit,
        ignoreFocusOut: true,
    });
    if (!title) {
        return;
    }
    // Optionale Beschreibung
    const body = await vscode.window.showInputBox({
        title: 'Pull Request erstellen',
        prompt: 'Beschreibung (optional, Enter zum Überspringen)',
        ignoreFocusOut: true,
    });
    // PR im Terminal erstellen (sichtbar für den Nutzer)
    const terminal = vscode.window.createTerminal('Arineo: PR erstellen');
    terminal.show();
    const bodyArg = body ? `--body "${body.replace(/"/g, '\\"')}"` : '--body ""';
    terminal.sendText(`gh pr create --title "${title.replace(/"/g, '\\"')}" ${bodyArg} --base master && ` +
        `echo "" && echo "PR erfolgreich erstellt." && gh pr view --web`);
}
