import * as vscode from 'vscode';

export class ArineoTreeItem extends vscode.TreeItem {
  constructor(
    public readonly label: string,
    public readonly command?: vscode.Command,
    public readonly description?: string,
    iconId?: string
  ) {
    super(label, vscode.TreeItemCollapsibleState.None);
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

export class ArineoPanelProvider implements vscode.TreeDataProvider<ArineoTreeItem> {
  private _onDidChangeTreeData = new vscode.EventEmitter<ArineoTreeItem | undefined | void>();
  readonly onDidChangeTreeData = this._onDidChangeTreeData.event;

  refresh(): void {
    this._onDidChangeTreeData.fire();
  }

  getTreeItem(element: ArineoTreeItem): vscode.TreeItem {
    return element;
  }

  getChildren(): ArineoTreeItem[] {
    const items: ArineoTreeItem[] = [];

    // Feste Buttons
    items.push(new ArineoTreeItem(
      'Aider starten (Ask)',
      { command: 'arineo.runAider', title: 'Aider starten (Ask)' },
      'Startet aider --ask im Workspace',
      'comment-discussion'
    ));

    items.push(new ArineoTreeItem(
      'Neues Projekt anlegen',
      { command: 'arineo.newProject', title: 'Neues Projekt anlegen' },
      'Startet den new-project.sh Wizard',
      'add'
    ));

    items.push(new ArineoTreeItem(
      'Master → Dev',
      { command: 'arineo.gitSync', title: 'Master → Dev' },
      'Remote-Master pullen und in Dev mergen',
      'sync'
    ));

    items.push(new ArineoTreeItem(
      'Branch pushen',
      { command: 'arineo.gitPush', title: 'Branch pushen' },
      'Aktuellen Branch zu origin pushen',
      'cloud-upload'
    ));

    items.push(new ArineoTreeItem(
      'Pull Request erstellen',
      { command: 'arineo.gitPr', title: 'Pull Request erstellen' },
      'PR für aktuellen Branch anlegen (gh CLI)',
      'git-pull-request'
    ));

    // Custom Scripts aus Settings
    const config = vscode.workspace.getConfiguration('arineo-tools');
    const customScripts: { name: string; script: string; description?: string }[] =
      config.get('customScripts') ?? [];

    if (customScripts.length > 0) {
      items.push(new ArineoTreeItem('── Custom Scripts ──', undefined, undefined, 'dash'));
    }

    for (const entry of customScripts) {
      const item = new ArineoTreeItem(
        entry.name,
        {
          command: 'arineo.runCustomScript',
          title: entry.name,
          arguments: [entry.script]
        },
        entry.description ?? entry.script,
        'play'
      );
      item.contextValue = 'customScript';
      items.push(item);
    }

    return items;
  }
}
