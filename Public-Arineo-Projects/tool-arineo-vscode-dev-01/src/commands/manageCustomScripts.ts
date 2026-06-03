import * as vscode from 'vscode';
import { ArineoTreeItem } from '../sidebar/ArineoPanelProvider';

type CustomScript = { name: string; script: string; description?: string };

async function getScripts(): Promise<CustomScript[]> {
  return vscode.workspace.getConfiguration('arineo-tools').get<CustomScript[]>('customScripts') ?? [];
}

async function saveScripts(scripts: CustomScript[]): Promise<void> {
  await vscode.workspace.getConfiguration('arineo-tools').update(
    'customScripts',
    scripts,
    vscode.ConfigurationTarget.Global
  );
}

export async function addCustomScriptCommand(): Promise<void> {
  const name = await vscode.window.showInputBox({
    title: 'Script-Button hinzufügen (1/3)',
    prompt: 'Anzeigename des Buttons',
    placeHolder: 'z.B. Tests ausführen'
  });
  if (!name) { return; }

  const script = await vscode.window.showInputBox({
    title: 'Script-Button hinzufügen (2/3)',
    prompt: 'Shell-Befehl oder Pfad zum Script',
    placeHolder: 'z.B. npm test  oder  bash scripts/deploy.sh'
  });
  if (!script) { return; }

  const description = await vscode.window.showInputBox({
    title: 'Script-Button hinzufügen (3/3)',
    prompt: 'Kurzbeschreibung (optional, Enter zum Überspringen)',
    placeHolder: 'z.B. Alle Tests starten'
  });

  const scripts = await getScripts();
  scripts.push({ name, script, description: description || undefined });
  await saveScripts(scripts);
  vscode.window.showInformationMessage(`Button „${name}" wurde hinzugefügt.`);
}

export async function removeCustomScriptCommand(item?: ArineoTreeItem): Promise<void> {
  const scripts = await getScripts();

  if (scripts.length === 0) {
    vscode.window.showInformationMessage('Keine Custom Scripts vorhanden.');
    return;
  }

  // Wenn direkt über Rechtsklick auf ein Item aufgerufen
  if (item?.label) {
    const updated = scripts.filter(s => s.name !== item.label);
    await saveScripts(updated);
    vscode.window.showInformationMessage(`Button „${item.label}" wurde entfernt.`);
    return;
  }

  // Sonst QuickPick zur Auswahl öffnen
  const picked = await vscode.window.showQuickPick(
    scripts.map(s => ({ label: s.name, description: s.script })),
    { title: 'Welchen Button entfernen?', placeHolder: 'Script auswählen...' }
  );
  if (!picked) { return; }

  const updated = scripts.filter(s => s.name !== picked.label);
  await saveScripts(updated);
  vscode.window.showInformationMessage(`Button „${picked.label}" wurde entfernt.`);
}
