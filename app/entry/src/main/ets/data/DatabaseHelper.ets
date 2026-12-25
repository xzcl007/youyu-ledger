import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  Account,
  AppSettings,
  Budget,
  Category,
  RecurringRule,
  SourceType,
  Txn,
  TxType,
  defaultAccounts,
  defaultCategories,
  defaultSettings
} from '../model/LedgerModels';

const DB_NAME: string = 'youyu_ledger.db';
const DB_VERSION: number = 1;

const SCHEMA: string[] = [
  `CREATE TABLE IF NOT EXISTS account (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    balance_cents INTEGER NOT NULL,
    included INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS category (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    parent_id TEXT NOT NULL,
    icon TEXT NOT NULL,
    type TEXT NOT NULL,
    sort INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS txn (
    id TEXT PRIMARY KEY,
    type TEXT NOT NULL,
    amount_cents INTEGER NOT NULL,
    category_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    to_account_id TEXT NOT NULL,
    note TEXT NOT NULL,
    merchant TEXT NOT NULL,
    occurred_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    refund_of TEXT NOT NULL,
    status TEXT NOT NULL,
    source TEXT NOT NULL,
    receipt_path TEXT NOT NULL,
    deleted INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE INDEX IF NOT EXISTS idx_txn_occurred ON txn(occurred_at DESC)`,
  `CREATE INDEX IF NOT EXISTS idx_txn_type ON txn(type)`,
  `CREATE INDEX IF NOT EXISTS idx_txn_category ON txn(category_id)`,
  `CREATE TABLE IF NOT EXISTS budget (
    id TEXT PRIMARY KEY,
    month TEXT NOT NULL,
    category_id TEXT NOT NULL,
    limit_cents INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS recurring_rule (
    id TEXT PRIMARY KEY,
    template_id TEXT NOT NULL,
    day_of_month INTEGER NOT NULL,
    next_run_at INTEGER NOT NULL,
    enabled INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS app_meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
  )`
];

export class DatabaseHelper {
  private store: relationalStore.RdbStore | undefined = undefined;

  async init(context: common.Context): Promise<void> {
    if (this.store !== undefined) {
      return;
    }
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S4,
      encrypt: true
    };
    try {
      const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
      this.store = store;
      if (store.version !== DB_VERSION) {
        store.version = DB_VERSION;
      }
      for (const sql of SCHEMA) {
        await store.executeSql(sql, []);
      }
      await this.seed();
    } catch (error) {
      const e: Error = error as Error;
      throw new Error(`初始化账本数据库失败: ${e.message}`);
    }
  }

  getStore(): relationalStore.RdbStore {
    if (this.store === undefined) {
      throw new Error('数据库尚未初始化');
    }
    return this.store;
  }

  private async seed(): Promise<void> {
    const count: number = await this.count('category');
    const accountCount: number = await this.count('account');
    const metaCount: number = await this.count('app_meta');
    if (count > 0 && accountCount > 0 && metaCount > 0) {
      return;
    }
    this.beginTransaction();
    try {
      if (count === 0) {
        const categories: Category[] = defaultCategories();
        for (const c of categories) {
          await this.execute(
            `INSERT OR IGNORE INTO category(id,name,parent_id,icon,type,sort) VALUES(?,?,?,?,?,?)`,
            [c.id, c.name, c.parentId, c.icon, c.type, c.sort]
          );
        }
      }
      if (accountCount === 0) {
        const accounts: Account[] = defaultAccounts();
        for (const a of accounts) {
          await this.execute(
            `INSERT OR IGNORE INTO account(id,name,type,balance_cents,included) VALUES(?,?,?,?,?)`,
            [a.id, a.name, a.type, a.balanceCents, a.included ? 1 : 0]
          );
        }
      }
      if (metaCount === 0) {
        const settings: AppSettings = defaultSettings();
        await this.saveSetting('settings', JSON.stringify(settings));
      }
      this.commit();
    } catch (error) {
      this.rollBack();
      const e: BusinessError = error as BusinessError;
      throw new Error(`写入默认数据失败: ${e.message}`);
    }
  }

  async count(table: string): Promise<number> {
    const rs: relationalStore.ResultSet = await this.getStore().querySql(`SELECT COUNT(*) AS c FROM ${table}`, []);
    let result: number = 0;
    if (rs.goToFirstRow()) {
      result = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return result;
  }

  async execute(sql: string, args: relationalStore.ValueType[]): Promise<void> {
    await this.getStore().executeSql(sql, args);
  }

  beginTransaction(): void {
    this.getStore().beginTransaction();
  }

  commit(): void {
    this.getStore().commit();
  }

  rollBack(): void {
    this.getStore().rollBack();
  }

  async query(sql: string, args: relationalStore.ValueType[]): Promise<relationalStore.ResultSet> {
    return await this.getStore().querySql(sql, args);
  }

  async loadSetting(key: string): Promise<string> {
    const rs: relationalStore.ResultSet = await this.query('SELECT value FROM app_meta WHERE key=?', [key]);
    let value: string = '';
    if (rs.goToFirstRow()) {
      value = rs.getString(rs.getColumnIndex('value'));
    }
    rs.close();
    return value;
  }

  async saveSetting(key: string, value: string): Promise<void> {
    await this.execute(
      `INSERT OR REPLACE INTO app_meta(key,value) VALUES(?,?)`,
      [key, value]
    );
  }

  async listCategories(): Promise<Category[]> {
    const rs: relationalStore.ResultSet = await this.query('SELECT * FROM category ORDER BY sort ASC', []);
    const result: Category[] = [];
    while (rs.goToNextRow()) {
      result.push({
        id: rs.getString(rs.getColumnIndex('id')),
        name: rs.getString(rs.getColumnIndex('name')),
        parentId: rs.getString(rs.getColumnIndex('parent_id')),
        icon: rs.getString(rs.getColumnIndex('icon')),
        type: this.toTxType(rs.getString(rs.getColumnIndex('type'))),
        sort: rs.getLong(rs.getColumnIndex('sort'))
      });
    }
    rs.close();
    return result;
  }

  async listAccounts(): Promise<Account[]> {
    const rs: relationalStore.ResultSet = await this.query('SELECT * FROM account ORDER BY rowid ASC', []);
    const result: Account[] = [];
    while (rs.goToNextRow()) {
      result.push({
        id: rs.getString(rs.getColumnIndex('id')),
        name: rs.getString(rs.getColumnIndex('name')),
        type: rs.getString(rs.getColumnIndex('type')),
        balanceCents: rs.getLong(rs.getColumnIndex('balance_cents')),
        included: rs.getLong(rs.getColumnIndex('included')) === 1
      });
    }
    rs.close();
    return result;
  }

  async listTxns(): Promise<Txn[]> {
    const rs: relationalStore.ResultSet = await this.query('SELECT * FROM txn ORDER BY occurred_at DESC', []);
    const result: Txn[] = [];
    while (rs.goToNextRow()) {
      result.push(this.toTxn(rs));
    }
    rs.close();
    return result;
  }

  async listBudgets(): Promise<Budget[]> {
    const rs: relationalStore.ResultSet = await this.query('SELECT * FROM budget ORDER BY month DESC', []);
    const result: Budget[] = [];
    while (rs.goToNextRow()) {
      result.push({
        id: rs.getString(rs.getColumnIndex('id')),
        month: rs.getString(rs.getColumnIndex('month')),
        categoryId: rs.getString(rs.getColumnIndex('category_id')),
        limitCents: rs.getLong(rs.getColumnIndex('limit_cents'))
      });
    }
    rs.close();
    return result;
  }

  async listRules(): Promise<RecurringRule[]> {
    const rs: relationalStore.ResultSet = await this.query('SELECT * FROM recurring_rule ORDER BY next_run_at ASC', []);
    const result: RecurringRule[] = [];
    while (rs.goToNextRow()) {
      result.push({
        id: rs.getString(rs.getColumnIndex('id')),
        templateId: rs.getString(rs.getColumnIndex('template_id')),
        dayOfMonth: rs.getLong(rs.getColumnIndex('day_of_month')),
        nextRunAt: rs.getLong(rs.getColumnIndex('next_run_at')),
        enabled: rs.getLong(rs.getColumnIndex('enabled')) === 1
      });
    }
    rs.close();
    return result;
  }

  saveTxn(txn: Txn): Promise<void> {
    return this.execute(
      `INSERT OR REPLACE INTO txn(
        id,type,amount_cents,category_id,account_id,to_account_id,note,merchant,
        occurred_at,created_at,refund_of,status,source,receipt_path,deleted
      ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      [
        txn.id, txn.type, txn.amountCents, txn.categoryId, txn.accountId, txn.toAccountId,
        txn.note, txn.merchant, txn.occurredAt, txn.createdAt, txn.refundOf, txn.status,
        txn.source, txn.receiptPath, txn.deleted ? 1 : 0
      ]
    );
  }

  saveAccount(account: Account): Promise<void> {
    return this.execute(
      `INSERT OR REPLACE INTO account(id,name,type,balance_cents,included) VALUES(?,?,?,?,?)`,
      [account.id, account.name, account.type, account.balanceCents, account.included ? 1 : 0]
    );
  }

  saveBudget(budget: Budget): Promise<void> {
    return this.execute(
      `INSERT OR REPLACE INTO budget(id,month,category_id,limit_cents) VALUES(?,?,?,?)`,
      [budget.id, budget.month, budget.categoryId, budget.limitCents]
    );
  }

  saveRule(rule: RecurringRule): Promise<void> {
    return this.execute(
      `INSERT OR REPLACE INTO recurring_rule(id,template_id,day_of_month,next_run_at,enabled) VALUES(?,?,?,?,?)`,
      [rule.id, rule.templateId, rule.dayOfMonth, rule.nextRunAt, rule.enabled ? 1 : 0]
    );
  }

  async clearAllLedgerData(): Promise<void> {
    await this.execute('DELETE FROM txn', []);
    await this.execute('DELETE FROM budget', []);
    await this.execute('DELETE FROM recurring_rule', []);
  }

  private toTxType(value: string): TxType {
    if (value === TxType.INCOME) {
      return TxType.INCOME;
    }
    if (value === TxType.TRANSFER) {
      return TxType.TRANSFER;
    }
    if (value === TxType.REFUND) {
      return TxType.REFUND;
    }
    return TxType.EXPENSE;
  }

  private toSource(value: string): SourceType {
    if (value === SourceType.TEXT) {
      return SourceType.TEXT;
    }
    if (value === SourceType.OCR) {
      return SourceType.OCR;
    }
    if (value === SourceType.RECURRING) {
      return SourceType.RECURRING;
    }
    if (value === SourceType.IMPORT) {
      return SourceType.IMPORT;
    }
    return SourceType.MANUAL;
  }

  private toTxn(rs: relationalStore.ResultSet): Txn {
    return {
      id: rs.getString(rs.getColumnIndex('id')),
      type: this.toTxType(rs.getString(rs.getColumnIndex('type'))),
      amountCents: rs.getLong(rs.getColumnIndex('amount_cents')),
      categoryId: rs.getString(rs.getColumnIndex('category_id')),
      accountId: rs.getString(rs.getColumnIndex('account_id')),
      toAccountId: rs.getString(rs.getColumnIndex('to_account_id')),
      note: rs.getString(rs.getColumnIndex('note')),
      merchant: rs.getString(rs.getColumnIndex('merchant')),
      occurredAt: rs.getLong(rs.getColumnIndex('occurred_at')),
      createdAt: rs.getLong(rs.getColumnIndex('created_at')),
      refundOf: rs.getString(rs.getColumnIndex('refund_of')),
      status: rs.getString(rs.getColumnIndex('status')),
      source: this.toSource(rs.getString(rs.getColumnIndex('source'))),
      receiptPath: rs.getString(rs.getColumnIndex('receipt_path')),
      deleted: rs.getLong(rs.getColumnIndex('deleted')) === 1
    };
  }
}
