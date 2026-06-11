import * as vscode from 'vscode';
import { execSync } from 'child_process';

export async function gitPrCommand(): Promise<void> {
  const workspaceRoot = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
  if (!workspaceRoot) {
    vscode.window.showErrorMessage('Kein Workspace geöffnet.');
    return;
  }

  // gh CLI verfügbar?
  try {
    execSync('gh --version', { stdio: 'ignore' });
  } catch {
    vscode.window.showErrorMessage('gh CLI nicht gefunden. Installiere es unter https://cli.github.com');
    return;
  }

  // Aktuellen Branch und letzten Commit ermitteln
  let branch = '';
  let lastCommit = '';
  try {
    branch = execSync('git rev-parse --abbrev-ref HEAD', { cwd: workspaceRoot }).toString().trim();
    lastCommit = execSync('git log -1 --pretty=%s', { cwd: workspaceRoot }).toString().trim();
  } catch {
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
  if (!title) { return; }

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
  terminal.sendText(
    `gh pr create --title "${title.replace(/"/g, '\\"')}" ${bodyArg} --base master && ` +
    `echo "" && echo "PR erfolgreich erstellt." && gh pr view --web`
  );
}
