import { fileIo } from '@kit.CoreFileKit';
import { buffer } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { LedgerRepository } from '../data/LedgerRepository';

export class BackupService {
  async writeText(context: common.Context, fileName: string, content: string): Promise<string> {
    const path: string = `${context.filesDir}/${fileName}`;
    const flags: number = fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC;
    const file: fileIo.File = await fileIo.open(path, flags);
    try {
      await fileIo.write(file.fd, content);
    } finally {
      await fileIo.close(file);
    }
    return path;
  }

  readText(context: common.Context, fileName: string): string {
    const path: string = `${context.filesDir}/${fileName}`;
    const stat: fileIo.Stat = fileIo.statSync(path);
    const data: ArrayBuffer = new ArrayBuffer(stat.size);
    const file: fileIo.File = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    try {
      fileIo.readSync(file.fd, data);
    } finally {
      fileIo.closeSync(file);
    }
    return buffer.from(data).toString('utf8');
  }

  async backup(repo: LedgerRepository, context: common.Context): Promise<string> {
    const fileName: string = `youyu_backup_${Date.now()}.json`;
    const path: string = await this.writeText(context, fileName, repo.backupJson());
    const settings = repo.settings;
    settings.lastBackupAt = Date.now();
    await repo.saveSettings(settings);
    return path;
  }

  async exportCsv(repo: LedgerRepository, context: common.Context): Promise<string> {
    return await this.writeText(context, 'youyu_ledger.csv', repo.csv());
  }

  async restore(repo: LedgerRepository, context: common.Context, fileName: string): Promise<void> {
    const content: string = this.readText(context, fileName);
    await repo.restoreBackup(content);
  }

  listBackups(context: common.Context): string[] {
    try {
      return fileIo.listFileSync(context.filesDir).filter((name: string) => name.startsWith('youyu_backup_') && name.endsWith('.json'));
    } catch (error) {
      return [];
    }
  }
}
