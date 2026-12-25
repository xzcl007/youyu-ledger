import { SourceType, TxType } from '../model/LedgerModels';
import { NewTxnInput } from '../data/LedgerRepository';

export interface ParsedDraft {
  input: NewTxnInput;
  confidence: number;
  explanation: string;
}

interface KeywordRule {
  keyword: string;
  categoryId: string;
}

const CATEGORY_RULES: KeywordRule[] = [
  { keyword: '咖啡', categoryId: 'c_0_3' },
  { keyword: '拿铁', categoryId: 'c_0_3' },
  { keyword: '早餐', categoryId: 'c_0_0' },
  { keyword: '午餐', categoryId: 'c_0_1' },
  { keyword: '晚饭', categoryId: 'c_0_2' },
  { keyword: '晚餐', categoryId: 'c_0_2' },
  { keyword: '聚餐', categoryId: 'c_0_4' },
  { keyword: '吃饭', categoryId: 'c_0' },
  { keyword: '打车', categoryId: 'c_1_2' },
  { keyword: '地铁', categoryId: 'c_1_1' },
  { keyword: '公交', categoryId: 'c_1_0' },
  { keyword: '加油', categoryId: 'c_1_3' },
  { keyword: '停车', categoryId: 'c_1_4' },
  { keyword: '超市', categoryId: 'c_2_0' },
  { keyword: '衣服', categoryId: 'c_2_1' },
  { keyword: '房租', categoryId: 'c_3_0' },
  { keyword: '水电', categoryId: 'c_3_1' },
  { keyword: '物业', categoryId: 'c_3_2' },
  { keyword: '电影', categoryId: 'c_4_0' },
  { keyword: '会员', categoryId: 'c_4_3' },
  { keyword: '药品', categoryId: 'c_5_1' },
  { keyword: '门诊', categoryId: 'c_5_0' },
  { keyword: '书', categoryId: 'c_6_0' },
  { keyword: '话费', categoryId: 'c_7_0' },
  { keyword: '红包', categoryId: 'c_8_0' },
  { keyword: '礼物', categoryId: 'c_8_2' },
  { keyword: '工资', categoryId: 'income_salary' },
  { keyword: '奖金', categoryId: 'income_bonus' }
];

export class SmartInputParser {
  parse(text: string): ParsedDraft {
    const trimmed: string = text.trim();
    const amountCents: number = this.extractAmount(trimmed);
    const type: TxType = this.extractType(trimmed);
    const categoryId: string = this.extractCategory(trimmed, type);
    const accountId: string = this.extractAccount(trimmed);
    const occurredAt: number = this.extractTime(trimmed);
    const merchant: string = this.extractMerchant(trimmed);
    const note: string = trimmed;
    const confidence: number = amountCents > 0 ? (categoryId.length > 0 ? 0.9 : 0.7) : 0.2;
    return {
      input: {
        type: type,
        amountCents: amountCents,
        categoryId: categoryId,
        accountId: accountId,
        toAccountId: '',
        note: note,
        merchant: merchant,
        occurredAt: occurredAt,
        source: SourceType.TEXT,
        receiptPath: '',
        refundOf: ''
      },
      confidence: confidence,
      explanation: amountCents > 0 ? '已提取金额、分类和账户，请确认后保存' : '未识别到金额，请手动补充'
    };
  }

  parseReceiptText(text: string): ParsedDraft {
    const amountCents: number = this.extractReceiptAmount(text);
    const merchant: string = this.extractMerchant(text);
    const draft: ParsedDraft = this.parse(text);
    if (amountCents > 0) {
      draft.input.amountCents = amountCents;
    }
    if (merchant.length > 0) {
      draft.input.merchant = merchant;
    }
    draft.input.source = SourceType.OCR;
    draft.explanation = '识别结果仅供参考，请逐项确认后保存';
    return draft;
  }

  private extractAmount(text: string): number {
    const patterns: RegExp[] = [
      /(?:¥|￥)\s*(\d+(?:\.\d{1,2})?)/,
      /(\d+(?:\.\d{1,2})?)\s*(?:元|块钱|块)/
    ];
    for (const regex of patterns) {
      const match: RegExpMatchArray | null = text.match(regex);
      if (match !== null && match[1] !== undefined) {
        const value: number = Number.parseFloat(match[1]);
        if (!Number.isNaN(value)) {
          return Math.round(value * 100);
        }
      }
    }
    return 0;
  }

  private extractReceiptAmount(text: string): number {
    const lines: string[] = text.split(/\r?\n/);
    for (let i: number = lines.length - 1; i >= 0; i--) {
      if (lines[i].includes('合计') || lines[i].includes('总计') || lines[i].includes('实付')) {
        const value: number = this.extractAmount(lines[i]);
        if (value > 0) {
          return value;
        }
      }
    }
    return this.extractAmount(text);
  }

  private extractType(text: string): TxType {
    if (text.includes('工资') || text.includes('收入') || text.includes('报销到账')) {
      return TxType.INCOME;
    }
    if (text.includes('转账') || text.includes('转给')) {
      return TxType.TRANSFER;
    }
    if (text.includes('退款') || text.includes('退回')) {
      return TxType.REFUND;
    }
    return TxType.EXPENSE;
  }

  private extractCategory(text: string, type: TxType): string {
    if (type !== TxType.EXPENSE) {
      if (type === TxType.INCOME) {
        return 'income_other';
      }
      return 'c_9_0';
    }
    for (const rule of CATEGORY_RULES) {
      if (text.includes(rule.keyword)) {
        return rule.categoryId;
      }
    }
    return 'c_9_0';
  }

  private extractAccount(text: string): string {
    if (text.includes('微信')) {
      return 'acc_wechat';
    }
    if (text.includes('支付宝')) {
      return 'acc_alipay';
    }
    if (text.includes('银行') || text.includes('卡')) {
      return 'acc_bank';
    }
    if (text.includes('现金')) {
      return 'acc_cash';
    }
    return 'acc_wechat';
  }

  private extractTime(text: string): number {
    const now: number = Date.now();
    if (text.includes('昨天')) {
      return now - 24 * 3600 * 1000;
    }
    if (text.includes('前天')) {
      return now - 2 * 24 * 3600 * 1000;
    }
    return now;
  }

  private extractMerchant(text: string): string {
    const parts: string[] = text.split(/[\s,，。；;]+/);
    for (const part of parts) {
      if (part.length >= 2 && part.length <= 12 && !/\d/.test(part)) {
        return part;
      }
    }
    return '';
  }
}
