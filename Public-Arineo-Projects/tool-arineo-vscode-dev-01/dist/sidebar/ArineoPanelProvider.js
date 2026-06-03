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
exports.ArineoPanelProvider = exports.ArineoTreeItem = void 0;
const vscode = __importStar(require("vscode"));
class ArineoTreeItem extends vscode.TreeItem {
    constructor(label, command, description, iconId) {
        super(label, vscode.TreeItemCollapsibleState.None);
        this.label = label;
        this.command = command;
        this.description = description;
        this.tooltip = description ?? label;
        this.description = description;
        if (command) {
            this.command = command;
        }
        if (iconId) {
            this.iconPath = new vscode.ThemeIcon(iconId);
        }
    }
}
exports.ArineoTreeItem = ArineoTreeItem;
class ArineoPanelProvider {
    constructor() {
        this._onDidChangeTreeData = new vscode.EventEmitter();
        this.onDidChangeTreeData = this._onDidChangeTreeData.event;
    }
    refresh() {
        this._onDidChangeTreeData.fire();
    }
    getTreeItem(element) {
        return element;
    }
    getChildren() {
        const items = [];
        // Feste Buttons
        items.push(new ArineoTreeItem('Aider starten (Ask)', { command: 'arineo.runAider', title: 'Aider starten (Ask)' }, 'Startet aider --ask im Workspace', 'comment-discussion'));
        items.push(new ArineoTreeItem('Neues Projekt anlegen', { command: 'arineo.newProject', title: 'Neues Projekt anlegen' }, 'Startet den new-project.sh Wizard', 'add'));
        items.push(new ArineoTreeItem('Master → Dev', { command: 'arineo.gitSync', title: 'Master → Dev' }, 'Remote-Master pullen und in Dev mergen', 'sync'));
        items.push(new ArineoTreeItem('Branch pushen', { command: 'arineo.gitPush', title: 'Branch pushen' }, 'Aktuellen Branch zu origin pushen', 'cloud-upload'));
        items.push(new ArineoTreeItem('Pull Request erstellen', { command: 'arineo.gitPr', title: 'Pull Request erstellen' }, 'PR für aktuellen Branch anlegen (gh CLI)', 'git-pull-request'));
        // Custom Scripts aus Settings
        const config = vscode.workspace.getConfiguration('arineo-tools');
        const customScripts = config.get('customScripts') ?? [];
        if (customScripts.length > 0) {
            items.push(new ArineoTreeItem('── Custom Scripts ──', undefined, undefined, 'dash'));
        }
        for (const entry of customScripts) {
            const item = new ArineoTreeItem(entry.name, {
                command: 'arineo.runCustomScript',
                title: entry.name,
                arguments: [entry.script]
            }, entry.description ?? entry.script, 'play');
            item.contextValue = 'customScript';
            items.push(item);
        }
        return items;
    }
}
exports.ArineoPanelProvider = ArineoPanelProvider;
