import * as vscode from 'vscode';

export function gitSyncCommand(): void {
  const terminal = vscode.window.createTerminal('Arineo: Master → Dev');
  terminal.show();
  terminal.sendText(
    'git fetch origin && ' +
    'git checkout master && ' +
    'git pull origin master && ' +
    'git checkout dev && ' +
    'git merge master && ' +
    'git push origin dev && ' +
    'echo "✔ Dev ist auf dem Stand von Master."'
  );
}
