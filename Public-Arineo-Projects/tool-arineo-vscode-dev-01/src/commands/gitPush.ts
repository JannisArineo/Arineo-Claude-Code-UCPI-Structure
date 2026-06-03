import * as vscode from 'vscode';

export function gitPushCommand(): void {
  const terminal = vscode.window.createTerminal('Arineo: Branch pushen');
  terminal.show();
  // Aktuellen Branch ermitteln und pushen
  terminal.sendText(
    'BRANCH=$(git rev-parse --abbrev-ref HEAD) && ' +
    'echo "Pushe Branch: $BRANCH" && ' +
    'git push -u origin "$BRANCH" && ' +
    'echo "✔ Branch $BRANCH erfolgreich gepusht."'
  );
}
