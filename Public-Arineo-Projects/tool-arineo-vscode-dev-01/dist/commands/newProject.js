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
exports.newProjectCommand = newProjectCommand;
const vscode = __importStar(require("vscode"));
const path = __importStar(require("path"));
const fs = __importStar(require("fs"));
async function newProjectCommand() {
    // Konfigurierten Pfad prüfen
    const config = vscode.workspace.getConfiguration('arineo-tools');
    let scriptPath = config.get('newProjectScriptPath') ?? '';
    // Automatisch im Workspace suchen (mehrere bekannte Pfade)
    if (!scriptPath) {
        const candidates = [
            path.join('scripts', 'new-project.sh'),
            path.join('scripts', 'create-new-project.sh'),
            path.join('scripts', 'new-projects-script', 'create-new-project.sh'),
        ];
        const workspaceFolders = vscode.workspace.workspaceFolders;
        if (workspaceFolders) {
            outer: for (const folder of workspaceFolders) {
                for (const rel of candidates) {
                    const candidate = path.join(folder.uri.fsPath, rel);
                    if (fs.existsSync(candidate)) {
                        scriptPath = candidate;
                        break outer;
                    }
                }
            }
        }
    }
    if (!scriptPath || !fs.existsSync(scriptPath)) {
        const result = await vscode.window.showErrorMessage('new-project.sh nicht gefunden. Pfad manuell angeben?', 'Durchsuchen', 'Abbrechen');
        if (result === 'Durchsuchen') {
            const uri = await vscode.window.showOpenDialog({
                canSelectFiles: true,
                canSelectFolders: false,
                filters: { 'Shell Scripts': ['sh'] },
                title: 'new-project.sh auswählen'
            });
            if (uri && uri[0]) {
                scriptPath = uri[0].fsPath;
                await config.update('newProjectScriptPath', scriptPath, vscode.ConfigurationTarget.Workspace);
            }
            else {
                return;
            }
        }
        else {
            return;
        }
    }
    const terminal = vscode.window.createTerminal('Arineo: Neues Projekt');
    terminal.show();
    terminal.sendText(`bash "${scriptPath}"`);
}
