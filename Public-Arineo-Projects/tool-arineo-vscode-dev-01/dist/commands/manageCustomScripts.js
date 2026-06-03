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
exports.addCustomScriptCommand = addCustomScriptCommand;
exports.removeCustomScriptCommand = removeCustomScriptCommand;
const vscode = __importStar(require("vscode"));
async function getScripts() {
    return vscode.workspace.getConfiguration('arineo-tools').get('customScripts') ?? [];
}
async function saveScripts(scripts) {
    await vscode.workspace.getConfiguration('arineo-tools').update('customScripts', scripts, vscode.ConfigurationTarget.Global);
}
async function addCustomScriptCommand() {
    const name = await vscode.window.showInputBox({
        title: 'Script-Button hinzufügen (1/3)',
        prompt: 'Anzeigename des Buttons',
        placeHolder: 'z.B. Tests ausführen'
    });
    if (!name) {
        return;
    }
    const script = await vscode.window.showInputBox({
        title: 'Script-Button hinzufügen (2/3)',
        prompt: 'Shell-Befehl oder Pfad zum Script',
        placeHolder: 'z.B. npm test  oder  bash scripts/deploy.sh'
    });
    if (!script) {
        return;
    }
    const description = await vscode.window.showInputBox({
        title: 'Script-Button hinzufügen (3/3)',
        prompt: 'Kurzbeschreibung (optional, Enter zum Überspringen)',
        placeHolder: 'z.B. Alle Tests starten'
    });
    const scripts = await getScripts();
    scripts.push({ name, script, description: description || undefined });
    await saveScripts(scripts);
    vscode.window.showInformationMessage(`Button „${name}" wurde hinzugefügt.`);
}
async function removeCustomScriptCommand(item) {
    const scripts = await getScripts();
    if (scripts.length === 0) {
        vscode.window.showInformationMessage('Keine Custom Scripts vorhanden.');
        return;
    }
    // Wenn direkt über Rechtsklick auf ein Item aufgerufen
    if (item?.label) {
        const updated = scripts.filter(s => s.name !== item.label);
        await saveScripts(updated);
        vscode.window.showInformationMessage(`Button „${item.label}" wurde entfernt.`);
        return;
    }
    // Sonst QuickPick zur Auswahl öffnen
    const picked = await vscode.window.showQuickPick(scripts.map(s => ({ label: s.name, description: s.script })), { title: 'Welchen Button entfernen?', placeHolder: 'Script auswählen...' });
    if (!picked) {
        return;
    }
    const updated = scripts.filter(s => s.name !== picked.label);
    await saveScripts(updated);
    vscode.window.showInformationMessage(`Button „${picked.label}" wurde entfernt.`);
}
