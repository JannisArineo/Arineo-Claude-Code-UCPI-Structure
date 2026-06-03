import * as vscode from 'vscode';
import * as path from 'path';
import * as fs from 'fs';

export async function newProjectCommand(): Promise<void> {
  // Konfigurierten Pfad prüfen
  const config = vscode.workspace.getConfiguration('arineo-tools');
  let scriptPath: string = config.get('newProjectScriptPath') ?? '';

  // Automatisch im Workspace suchen
  if (!scriptPath) {
    const workspaceFolders = vscode.workspace.workspaceFolders;
    if (workspaceFolders) {
      for (const folder of workspaceFolders) {
        const candidate = path.join(folder.uri.fsPath, 'scripts', 'new-project.sh');
        if (fs.existsSync(candidate)) {
          scriptPath = candidate;
          break;
        }
      }
    }
  }

  if (!scriptPath || !fs.existsSync(scriptPath)) {
    const result = await vscode.window.showErrorMessage(
      'new-project.sh nicht gefunden. Pfad manuell angeben?',
      'Durchsuchen',
      'Abbrechen'
    );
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
      } else {
        return;
      }
    } else {
      return;
    }
  }

  const terminal = vscode.window.createTerminal('Arineo: Neues Projekt');
  terminal.show();
  terminal.sendText(`bash "${scriptPath}"`);
}
