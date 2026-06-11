import * as vscode from 'vscode';

export async function gitPushCommand(): Promise<void> {
  const message = await vscode.window.showInputBox({
    prompt: 'Commit-Message eingeben',
    placeHolder: 'z.B. feat: neues Feature hinzugefügt',
    ignoreFocusOut: true
  });
  if (!message) {
    return;
  }

  const terminal = vscode.window.createTerminal('Arineo: Branch pushen');
  terminal.show();
  terminal.sendText(
    'BRANCH=$(git rev-parse --abbrev-ref HEAD) && ' +
    'git add -A && ' +
    `git commit -m "${message.replace(/"/g, '\\"')}" && ` +
    'git push -u origin "$BRANCH" && ' +
    'echo "✔ Branch $BRANCH erfolgreich gepusht."'
  );
}
