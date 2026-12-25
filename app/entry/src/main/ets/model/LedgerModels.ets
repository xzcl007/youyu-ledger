export enum TxType {
  EXPENSE = 'expense',
  INCOME = 'income',
  TRANSFER = 'transfer',
  REFUND = 'refund'
}

export enum SourceType {
  MANUAL = 'manual',
  TEXT = 'text',
  OCR = 'ocr',
  RECURRING = 'recurring',
  IMPORT = 'import'
}

export interface Category {
  id: string;
  name: string;
  parentId: string;
  icon: string;
  type: TxType;
  sort: number;
}

export interface Account {
  id: string;
  name: string;
  type: string;
  balanceCents: number;
  included: boolean;
}

export interface Txn {
  id: string;
  type: TxType;
  amountCents: number;
  categoryId: string;
  accountId: string;
  toAccountId: string;
  note: string;
  merchant: string;
  occurredAt: number;
  createdAt: number;
  refundOf: string;
  status: string;
  source: SourceType;
  receiptPath: string;
  deleted: boolean;
}

export interface Budget {
  id: string;
  month: string;
  categoryId: string;
  limitCents: number;
}

export interface RecurringRule {
  id: string;
  templateId: string;
  dayOfMonth: number;
  nextRunAt: number;
  enabled: boolean;
}

export interface AppSettings {
  cloudAiEnabled: boolean;
  appLockEnabled: boolean;
  autoCategoryEnabled: boolean;
  notificationEnabled: boolean;
  lastBackupAt: number;
  aiEndpoint: string;
  aiApiKey: string;
  aiModel: string;
  lockPin: string;
}

export interface CategoryStat {
  categoryId: string;
  name: string;
  amountCents: number;
  count: number;
  percent: number;
}

export interface MonthSummary {
  month: string;
  expenseCents: number;
  incomeCents: number;
  refundCents: number;
  transferCents: number;
  balanceCents: number;
  txnCount: number;
}

export interface TrendPoint {
  label: string;
  expenseCents: number;
  incomeCents: number;
}

export interface InsightEvidence {
  txnId: string;
  title: string;
  meta: string;
  amountCents: number;
}

export interface Insight {
  id: string;
  title: string;
  detail: string;
  evidences: InsightEvidence[];
}

export interface LedgerBackup {
  version: number;
  exportedAt: number;
  accounts: Account[];
  categories: Category[];
  txns: Txn[];
  budgets: Budget[];
  rules: RecurringRule[];
  settings: AppSettings;
}

export function monthKey(timestamp: number): string {
  const d: Date = new Date(timestamp);
  const m: string = (d.getMonth() + 1).toString().padStart(2, '0');
  return `${d.getFullYear()}-${m}`;
}

export function formatMoney(cents: number): string {
  const sign: string = cents < 0 ? '-' : '';
  const abs: number = Math.abs(cents);
  const yuan: number = Math.floor(abs / 100);
  const fen: number = abs % 100;
  const yuanText: string = yuan.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${sign}¥${yuanText}.${fen.toString().padStart(2, '0')}`;
}

export function formatDate(timestamp: number): string {
  const d: Date = new Date(timestamp);
  return `${d.getFullYear()}-${(d.getMonth() + 1).toString().padStart(2, '0')}-${d.getDate().toString().padStart(2, '0')}`;
}

export function defaultCategories(): Category[] {
  const roots: string[] = [
    '餐饮', '交通', '购物', '居住', '娱乐', '医疗', '教育', '通讯', '人情', '其他'
  ];
  const icons: string[] = [
    '餐', '行', '购', '住', '乐', '医', '学', '讯', '礼', '他'
  ];
  const children: string[][] = [
    ['早餐', '午餐', '晚餐', '咖啡', '聚餐'],
    ['公交', '地铁', '打车', '加油', '停车'],
    ['日用', '服饰', '数码', '家居', '美妆'],
    ['房租', '水电', '物业', '燃气', '维修'],
    ['电影', '游戏', '旅行', '会员', '运动'],
    ['门诊', '药品', '检查', '疫苗', '牙科'],
    ['书籍', '课程', '培训', '考试', '文具'],
    ['话费', '宽带', '流量', '短信', '设备'],
    ['红包', '请客', '礼物', '份子钱', '赡养'],
    ['杂项', '手续费', '捐赠', '罚款', '待分类']
  ];
  const result: Category[] = [];
  for (let i: number = 0; i < roots.length; i++) {
    result.push({
      id: `c_${i}`,
      name: roots[i],
      parentId: '',
      icon: icons[i],
      type: TxType.EXPENSE,
      sort: i
    });
    for (let j: number = 0; j < children[i].length; j++) {
      result.push({
        id: `c_${i}_${j}`,
        name: children[i][j],
        parentId: `c_${i}`,
        icon: icons[i],
        type: TxType.EXPENSE,
        sort: i * 10 + j
      });
    }
  }
  result.push({ id: 'income_salary', name: '工资', parentId: '', icon: '薪', type: TxType.INCOME, sort: 100 });
  result.push({ id: 'income_bonus', name: '奖金', parentId: '', icon: '奖', type: TxType.INCOME, sort: 101 });
  result.push({ id: 'income_other', name: '其他收入', parentId: '', icon: '收', type: TxType.INCOME, sort: 102 });
  return result;
}

export function defaultAccounts(): Account[] {
  return [
    { id: 'acc_cash', name: '现金', type: 'cash', balanceCents: 0, included: true },
    { id: 'acc_bank', name: '银行卡', type: 'bank', balanceCents: 0, included: true },
    { id: 'acc_wechat', name: '微信', type: 'wechat', balanceCents: 0, included: true },
    { id: 'acc_alipay', name: '支付宝', type: 'alipay', balanceCents: 0, included: true }
  ];
}

export function defaultSettings(): AppSettings {
  return {
    cloudAiEnabled: false,
    appLockEnabled: false,
    autoCategoryEnabled: true,
    notificationEnabled: true,
    lastBackupAt: 0,
    aiEndpoint: '',
    aiApiKey: '',
    aiModel: 'deepseek-chat',
    lockPin: ''
  };
}
