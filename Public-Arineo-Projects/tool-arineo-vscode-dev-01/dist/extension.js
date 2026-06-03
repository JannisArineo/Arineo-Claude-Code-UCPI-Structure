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
exports.activate = activate;
exports.deactivate = deactivate;
const vscode = __importStar(require("vscode"));
const ArineoPanelProvider_1 = require("./sidebar/ArineoPanelProvider");
const newProject_1 = require("./commands/newProject");
const gitSync_1 = require("./commands/gitSync");
const gitPush_1 = require("./commands/gitPush");
const gitPr_1 = require("./commands/gitPr");
const customScript_1 = require("./commands/customScript");
const manageCustomScripts_1 = require("./commands/manageCustomScripts");
const aider_1 = require("./commands/aider");
function activate(context) {
    const provider = new ArineoPanelProvider_1.ArineoPanelProvider();
    context.subscriptions.push(vscode.window.registerTreeDataProvider('arineoToolsView', provider), vscode.commands.registerCommand('arineo.refreshView', () => provider.refresh()), vscode.commands.registerCommand('arineo.runAider', () => (0, aider_1.runAiderCommand)()), vscode.commands.registerCommand('arineo.newProject', () => (0, newProject_1.newProjectCommand)()), vscode.commands.registerCommand('arineo.gitSync', () => (0, gitSync_1.gitSyncCommand)()), vscode.commands.registerCommand('arineo.gitPush', () => (0, gitPush_1.gitPushCommand)()), vscode.commands.registerCommand('arineo.gitPr', () => (0, gitPr_1.gitPrCommand)()), vscode.commands.registerCommand('arineo.runCustomScript', (scriptPath) => (0, customScript_1.runCustomScriptCommand)(scriptPath)), vscode.commands.registerCommand('arineo.addCustomScript', () => (0, manageCustomScripts_1.addCustomScriptCommand)()), vscode.commands.registerCommand('arineo.removeCustomScript', (item) => (0, manageCustomScripts_1.removeCustomScriptCommand)(item)), 
    // Sidebar bei Änderungen an Custom Scripts aktualisieren
    vscode.workspace.onDidChangeConfiguration(e => {
        if (e.affectsConfiguration('arineo-tools.customScripts')) {
            provider.refresh();
        }
    }));
}
function deactivate() { }
