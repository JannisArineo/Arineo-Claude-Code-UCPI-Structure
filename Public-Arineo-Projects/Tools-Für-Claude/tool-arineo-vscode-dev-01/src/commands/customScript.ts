import * as vscode from 'vscode';

export function runCustomScriptCommand(scriptPath: string): void {
  if (!scriptPath) {
    vscode.window.showErrorMessage('Kein Script-Pfad übergeben.');
    return;
  }

  const terminal = vscode.window.createTerminal(`Arineo: ${scriptPath}`);
  terminal.show();
  terminal.sendText(scriptPath);
}
