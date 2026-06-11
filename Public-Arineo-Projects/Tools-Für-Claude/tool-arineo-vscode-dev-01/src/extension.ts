import * as vscode from 'vscode';
import { ArineoPanelProvider } from './sidebar/ArineoPanelProvider';
import { newProjectCommand } from './commands/newProject';
import { gitSyncCommand } from './commands/gitSync';
import { gitPushCommand } from './commands/gitPush';
import { gitPrCommand } from './commands/gitPr';
import { runCustomScriptCommand } from './commands/customScript';
import { addCustomScriptCommand, removeCustomScriptCommand } from './commands/manageCustomScripts';
import { runAiderCommand } from './commands/aider';
import { ArineoTreeItem } from './sidebar/ArineoPanelProvider';

export function activate(context: vscode.ExtensionContext): void {
  const provider = new ArineoPanelProvider();

  context.subscriptions.push(
    vscode.window.registerTreeDataProvider('arineoToolsView', provider),

    vscode.commands.registerCommand('arineo.refreshView', () => provider.refresh()),

    vscode.commands.registerCommand('arineo.runAider', () => runAiderCommand()),

    vscode.commands.registerCommand('arineo.newProject', () => newProjectCommand()),

    vscode.commands.registerCommand('arineo.gitSync', () => gitSyncCommand()),

    vscode.commands.registerCommand('arineo.gitPush', () => gitPushCommand()),


    vscode.commands.registerCommand('arineo.gitPr', () => gitPrCommand()),

    vscode.commands.registerCommand('arineo.runCustomScript', (scriptPath: string) =>
      runCustomScriptCommand(scriptPath)
    ),

    vscode.commands.registerCommand('arineo.addCustomScript', () => addCustomScriptCommand()),

    vscode.commands.registerCommand('arineo.removeCustomScript', (item: ArineoTreeItem) =>
      removeCustomScriptCommand(item)
    ),

    // Sidebar bei Änderungen an Custom Scripts aktualisieren
    vscode.workspace.onDidChangeConfiguration(e => {
      if (e.affectsConfiguration('arineo-tools.customScripts')) {
        provider.refresh();
      }
    })
  );
}

export function deactivate(): void {}
