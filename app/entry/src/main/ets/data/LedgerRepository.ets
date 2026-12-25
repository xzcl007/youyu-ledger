import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { DatabaseHelper } from './DatabaseHelper';
import {
  Account,
  AppSettings,
  Budget,
  Category,
  CategoryStat,
  LedgerBackup,
  MonthSummary,
  RecurringRule,
  SourceType,
  TrendPoint,
  Txn,
  TxType,
  defaultSettings,
  monthKey
} from '../model/LedgerModels';

export interface NewTxnInput {
  type: TxType;
  amountCents: number;
  categoryId: string;
  accountId: string;
  toAccountId: string;
  note: string;
  merchant: string;
  occurredAt: number;
  source: SourceType;
  receiptPath: string;
  refundOf: string;
}

export class LedgerRepository {
  private db: DatabaseHelper;
  categories: Category[] = [];
  accounts: Account[] = [];
  txns: Txn[] = [];
  budgets: Budget[] = [];
  rules: RecurringRule[] = [];
  settings: AppSettings = defaultSettings();

  constructor(db: DatabaseHelper) {
    this.db = db;
  }

  async init(context: common.Context): Promise<void> {
    await this.db.init(context);
    await this.reload();
  }

  async reload(): Promise<void> {
    this.categories = await this.db.listCategories();
    this.accounts = await this.db.listAccounts();
    this.txns = await this.db.listTxns();
    this.budgets = await this.db.listBudgets();
    this.rules = await this.db.listRules();
    const raw: string = await this.db.loadSetting('settings');
    if (raw.length > 0) {
      const saved: AppSettings = JSON.parse(raw) as AppSettings;
      const defaults: AppSettings = defaultSettings();
      this.settings = {
        cloudAiEnabled: saved.cloudAiEnabled ?? defaults.cloudAiEnabled,
        appLockEnabled: saved.appLockEnabled ?? defaults.appLockEnabled,
        autoCategoryEnabled: saved.autoCategoryEnabled ?? defaults.autoCategoryEnabled,
        notificationEnabled: saved.notificationEnabled ?? defaults.notificationEnabled,
        lastBackupAt: saved.lastBackupAt ?? defaults.lastBackupAt,
        aiEndpoint: saved.aiEndpoint ?? defaults.aiEndpoint,
        aiApiKey: saved.aiApiKey ?? defaults.aiApiKey,
        aiModel: saved.aiModel ?? defaults.aiModel,
        lockPin: saved.lockPin ?? defaults.lockPin
      };
    }
  }

  async createTxn(input: NewTxnInput, status: string = ''): Promise<Txn> {
    if (input.amountCents <= 0) {
      throw new Error('金额必须大于 0');
    }
    if (input.type === TxType.TRANSFER && input.toAccountId.length === 0) {
      throw new Error('转账必须选择转入账户');
    }
    if (input.type === TxType.TRANSFER && input.accountId === input.toAccountId) {
      throw new Error('转出和转入账户不能相同');
    }
    const now: number = Date.now();
    const txn: Txn = {
      id: util.generateRandomUUID(true),
      type: input.type,
      amountCents: input.amountCents,
      categoryId: input.categoryId,
      accountId: input.accountId,
      toAccountId: input.toAccountId,
      note: input.note,
      merchant: input.merchant,
      occurredAt: input.occurredAt,
      createdAt: now,
      refundOf: input.refundOf,
      status: status,
      source: input.source,
      receiptPath: input.receiptPath,
      deleted: false
    };
    this.db.beginTransaction();
    try {
      await this.applyBalance(txn, 1);
      await this.db.saveTxn(txn);
      this.db.commit();
    } catch (error) {
      this.db.rollBack();
      const e: BusinessError = error as BusinessError;
      throw new Error(`数据库事务失败: ${e.message}`);
    }
    await this.reload();
    return txn;
  }

  async setDeleted(txnId: string, deleted: boolean): Promise<void> {
    const target: Txn | undefined = this.txns.find((t: Txn) => t.id === txnId);
    if (target === undefined) {
      return;
    }
    if (target.deleted === deleted) {
      return;
    }
    this.db.beginTransaction();
    try {
      const sign: number = deleted ? -1 : 1;
      await this.applyBalance(target, sign);
      target.deleted = deleted;
      await this.db.saveTxn(target);
      this.db.commit();
    } catch (error) {
      this.db.rollBack();
      const e: BusinessError = error as BusinessError;
      throw new Error(`数据库事务失败: ${e.message}`);
    }
    await this.reload();
  }

  async setBudget(month: string, categoryId: string, limitCents: number): Promise<void> {
    const budget: Budget = {
      id: `b_${month}_${categoryId}`,
      month: month,
      categoryId: categoryId,
      limitCents: limitCents
    };
    await this.db.saveBudget(budget);
    await this.reload();
  }

  async addRecurring(template: Txn, dayOfMonth: number): Promise<void> {
    const rule: RecurringRule = {
      id: util.generateRandomUUID(true),
      templateId: template.id,
      dayOfMonth: Math.min(28, Math.max(1, dayOfMonth)),
      nextRunAt: Date.now() + 30 * 24 * 3600 * 1000,
      enabled: true
    };
    await this.db.saveRule(rule);
    await this.reload();
  }

  async toggleRule(ruleId: string, enabled: boolean): Promise<void> {
    const rule: RecurringRule | undefined = this.rules.find((r: RecurringRule) => r.id === ruleId);
    if (rule === undefined) {
      return;
    }
    rule.enabled = enabled;
    await this.db.saveRule(rule);
    await this.reload();
  }

  async runDueRules(): Promise<number> {
    const now: number = Date.now();
    let created: number = 0;
    for (const rule of this.rules) {
      if (!rule.enabled || rule.nextRunAt > now) {
        continue;
      }
      const template: Txn | undefined = this.txns.find((t: Txn) => t.id === rule.templateId);
      if (template === undefined) {
        continue;
      }
      const month: string = monthKey(now);
      const marker: string = `${rule.id}:${month}`;
      const exists: boolean = this.txns.some((t: Txn) => !t.deleted && t.status === marker);
      if (!exists) {
        await this.createTxn({
          type: template.type,
          amountCents: template.amountCents,
          categoryId: template.categoryId,
          accountId: template.accountId,
          toAccountId: template.toAccountId,
          note: template.note,
          merchant: template.merchant,
          occurredAt: now,
          source: SourceType.RECURRING,
          receiptPath: '',
          refundOf: ''
        }, marker);
        created++;
      }
      rule.nextRunAt = this.nextMonthTime(now, rule.dayOfMonth);
      await this.db.saveRule(rule);
    }
    await this.reload();
    return created;
  }

  async saveSettings(settings: AppSettings): Promise<void> {
    this.settings = settings;
    await this.db.saveSetting('settings', JSON.stringify(settings));
  }

  summary(month: string): MonthSummary {
    let expense: number = 0;
    let income: number = 0;
    let refund: number = 0;
    let transfer: number = 0;
    let count: number = 0;
    for (const t of this.txns) {
      if (t.deleted || monthKey(t.occurredAt) !== month) {
        continue;
      }
      count++;
      if (t.type === TxType.EXPENSE) {
        expense += t.amountCents;
      } else if (t.type === TxType.INCOME) {
        income += t.amountCents;
      } else if (t.type === TxType.REFUND) {
        refund += t.amountCents;
      } else if (t.type === TxType.TRANSFER) {
        transfer += t.amountCents;
      }
    }
    return {
      month: month,
      expenseCents: expense,
      incomeCents: income,
      refundCents: refund,
      transferCents: transfer,
      balanceCents: income + refund - expense,
      txnCount: count
    };
  }

  categoryStats(month: string): CategoryStat[] {
    const totals: Map<string, number> = new Map<string, number>();
    const counts: Map<string, number> = new Map<string, number>();
    let total: number = 0;
    for (const t of this.txns) {
      if (t.deleted || monthKey(t.occurredAt) !== month) {
        continue;
      }
      if (t.type !== TxType.EXPENSE && t.type !== TxType.REFUND) {
        continue;
      }
      const rootId: string = this.rootCategoryId(t.categoryId);
      const delta: number = t.type === TxType.EXPENSE ? t.amountCents : -t.amountCents;
      totals.set(rootId, (totals.get(rootId) ?? 0) + delta);
      counts.set(rootId, (counts.get(rootId) ?? 0) + 1);
      total += delta;
    }
    const result: CategoryStat[] = [];
    for (const category of this.categories) {
      if (category.parentId.length > 0) {
        continue;
      }
      const value: number = totals.get(category.id) ?? 0;
      if (value === 0) {
        continue;
      }
      result.push({
        categoryId: category.id,
        name: category.name,
        amountCents: value,
        count: counts.get(category.id) ?? 0,
        percent: total === 0 ? 0 : Math.round((value * 100) / total)
      });
    }
    result.sort((a: CategoryStat, b: CategoryStat) => b.amountCents - a.amountCents);
    return result;
  }

  trend(monthsCount: number): TrendPoint[] {
    const result: TrendPoint[] = [];
    const base: Date = new Date();
    for (let i: number = monthsCount - 1; i >= 0; i--) {
      const d: Date = new Date(base.getFullYear(), base.getMonth() - i, 1);
      const key: string = monthKey(d.getTime());
      const s: MonthSummary = this.summary(key);
      result.push({
        label: `${d.getMonth() + 1}月`,
        expenseCents: s.expenseCents,
        incomeCents: s.incomeCents
      });
    }
    return result;
  }

  duplicates(): Txn[] {
    const suspects: Txn[] = [];
    const active: Txn[] = this.txns.filter((t: Txn) => !t.deleted && t.type === TxType.EXPENSE);
    for (let i: number = 0; i < active.length; i++) {
      for (let j: number = i + 1; j < active.length; j++) {
        const a: Txn = active[i];
        const b: Txn = active[j];
        const sameAmount: boolean = a.amountCents === b.amountCents;
        const sameTarget: boolean = a.merchant.length > 0 && a.merchant === b.merchant;
        const closeTime: boolean = Math.abs(a.occurredAt - b.occurredAt) < 10 * 60 * 1000;
        if (sameAmount && closeTime && (sameTarget || a.note === b.note)) {
          suspects.push(b);
          break;
        }
      }
    }
    return suspects;
  }

  budgetUsage(month: string, categoryId: string): number {
    let spent: number = 0;
    for (const t of this.txns) {
      if (t.deleted || monthKey(t.occurredAt) !== month || t.type !== TxType.EXPENSE) {
        continue;
      }
      if (this.rootCategoryId(t.categoryId) === categoryId) {
        spent += t.amountCents;
      }
    }
    return spent;
  }

  backupJson(): string {
    const safeSettings: AppSettings = {
      cloudAiEnabled: this.settings.cloudAiEnabled,
      appLockEnabled: false,
      autoCategoryEnabled: this.settings.autoCategoryEnabled,
      notificationEnabled: this.settings.notificationEnabled,
      lastBackupAt: this.settings.lastBackupAt,
      aiEndpoint: this.settings.aiEndpoint,
      aiApiKey: '',
      aiModel: this.settings.aiModel,
      lockPin: ''
    };
    const backup: LedgerBackup = {
      version: 1,
      exportedAt: Date.now(),
      accounts: this.accounts,
      categories: this.categories,
      txns: this.txns,
      budgets: this.budgets,
      rules: this.rules,
      settings: safeSettings
    };
    return JSON.stringify(backup);
  }

  async restoreBackup(json: string): Promise<void> {
    const backup: LedgerBackup = JSON.parse(json) as LedgerBackup;
    if (backup.version !== 1) {
      throw new Error('不支持的备份版本');
    }
    this.db.beginTransaction();
    try {
      await this.db.clearAllLedgerData();
      for (const account of backup.accounts) {
        await this.db.saveAccount(account);
      }
      for (const category of backup.categories) {
        await this.db.execute(
          `INSERT OR REPLACE INTO category(id,name,parent_id,icon,type,sort) VALUES(?,?,?,?,?,?)`,
          [category.id, category.name, category.parentId, category.icon, category.type, category.sort]
        );
      }
      for (const txn of backup.txns) {
        await this.db.saveTxn(txn);
      }
      for (const budget of backup.budgets) {
        await this.db.saveBudget(budget);
      }
      for (const rule of backup.rules) {
        await this.db.saveRule(rule);
      }
      await this.db.saveSetting('settings', JSON.stringify(backup.settings));
      this.db.commit();
    } catch (error) {
      this.db.rollBack();
      const e: BusinessError = error as BusinessError;
      throw new Error(`数据库事务失败: ${e.message}`);
    }
    await this.reload();
  }

  csv(): string {
    const lines: string[] = ['日期,类型,金额(元),分类,账户,商户,备注'];
    for (const t of this.txns) {
      if (t.deleted) {
        continue;
      }
      const categoryName: string = this.categoryName(t.categoryId);
      const accountName: string = this.accountName(t.accountId);
      const amount: string = (t.amountCents / 100).toFixed(2);
      lines.push([
        new Date(t.occurredAt).toISOString().slice(0, 10),
        t.type,
        amount,
        this.escapeCsv(categoryName),
        this.escapeCsv(accountName),
        this.escapeCsv(t.merchant),
        this.escapeCsv(t.note)
      ].join(','));
    }
    return lines.join('\n');
  }

  categoryName(id: string): string {
    const category: Category | undefined = this.categories.find((c: Category) => c.id === id);
    return category === undefined ? '未分类' : category.name;
  }

  accountName(id: string): string {
    const account: Account | undefined = this.accounts.find((a: Account) => a.id === id);
    return account === undefined ? '未知账户' : account.name;
  }

  rootCategoryPublic(categoryId: string): string {
    return this.rootCategoryId(categoryId);
  }

  private rootCategoryId(categoryId: string): string {
    const category: Category | undefined = this.categories.find((c: Category) => c.id === categoryId);
    if (category === undefined) {
      return categoryId;
    }
    return category.parentId.length === 0 ? category.id : category.parentId;
  }

  private nextMonthTime(from: number, day: number): number {
    const d: Date = new Date(from);
    const next: Date = new Date(d.getFullYear(), d.getMonth() + 1, Math.min(day, 28), 9, 0, 0, 0);
    return next.getTime();
  }

  private async applyBalance(txn: Txn, sign: number): Promise<void> {
    if (txn.type === TxType.TRANSFER) {
      await this.adjustAccount(txn.accountId, -txn.amountCents * sign);
      await this.adjustAccount(txn.toAccountId, txn.amountCents * sign);
      return;
    }
    const delta: number = txn.type === TxType.EXPENSE
      ? -txn.amountCents * sign
      : txn.amountCents * sign;
    await this.adjustAccount(txn.accountId, delta);
  }

  private async adjustAccount(accountId: string, delta: number): Promise<void> {
    const account: Account | undefined = this.accounts.find((a: Account) => a.id === accountId);
    if (account === undefined) {
      return;
    }
    account.balanceCents += delta;
    await this.db.saveAccount(account);
  }

  private escapeCsv(value: string): string {
    if (value.includes(',') || value.includes('"') || value.includes('\n')) {
      return `"${value.replace(/"/g, '""')}"`;
    }
    return value;
  }
}
