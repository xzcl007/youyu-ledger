import { LedgerRepository } from '../data/LedgerRepository';
import {
  Budget,
  CategoryStat,
  Insight,
  InsightEvidence,
  Txn,
  TxType,
  formatMoney,
  monthKey
} from '../model/LedgerModels';

export class InsightService {
  localInsights(repo: LedgerRepository, month: string): Insight[] {
    const result: Insight[] = [];
    const stats: CategoryStat[] = repo.categoryStats(month);
    const summary = repo.summary(month);

    if (stats.length > 0) {
      const top: CategoryStat = stats[0];
      const avg: number = this.averageOfPreviousMonths(repo, top.categoryId, month, 3);
      const evidences: InsightEvidence[] = this.evidencesForCategory(repo, top.categoryId, month);
      let detail: string = `${month} ${top.name}支出 ${formatMoney(top.amountCents)}，共 ${top.count} 笔，占本月支出 ${top.percent}%。`;
      if (avg > 0) {
        const diff: number = Math.round(((top.amountCents - avg) * 100) / avg);
        detail += diff > 0
          ? `较近三个月均值增加 ${diff}%。`
          : `较近三个月均值下降 ${Math.abs(diff)}%。`;
      }
      detail += '金额与笔数由本地账本统计，未由大模型计算。';
      result.push({
        id: 'insight_top_category',
        title: `${top.name}是本月主要支出`,
        detail: detail,
        evidences: evidences
      });
    }

    const duplicates: Txn[] = repo.duplicates();
    if (duplicates.length > 0) {
      const evidences: InsightEvidence[] = [];
      for (let i: number = 0; i < Math.min(duplicates.length, 5); i++) {
        const t: Txn = duplicates[i];
        evidences.push({
          txnId: t.id,
          title: t.merchant.length > 0 ? t.merchant : t.note,
          meta: `${repo.categoryName(t.categoryId)} · ${monthKey(t.occurredAt)}`,
          amountCents: t.amountCents
        });
      }
      result.push({
        id: 'insight_duplicate',
        title: `发现 ${duplicates.length} 笔疑似重复账单`,
        detail: '这些账单金额相同且时间接近，请逐笔核对后再决定是否删除。系统不会自动删除任何账单。',
        evidences: evidences
      });
    }

    for (const budget of repo.budgets) {
      if (budget.month !== month) {
        continue;
      }
      const spent: number = repo.budgetUsage(month, budget.categoryId);
      if (spent * 100 >= budget.limitCents * 80) {
        const evidences: InsightEvidence[] = this.evidencesForCategory(repo, budget.categoryId, month);
        result.push({
          id: `insight_budget_${budget.id}`,
          title: `${repo.categoryName(budget.categoryId)}预算即将用完`,
          detail: `已使用 ${formatMoney(spent)}，预算 ${formatMoney(budget.limitCents)}。建议只压缩非必要支出，而不是停掉全部同类消费。`,
          evidences: evidences
        });
      }
    }

    result.push({
      id: 'insight_summary',
      title: '本月账本概览',
      detail: `收入 ${formatMoney(summary.incomeCents)}，支出 ${formatMoney(summary.expenseCents)}，退款 ${formatMoney(summary.refundCents)}，结余 ${formatMoney(summary.balanceCents)}。转账不计入收支。`,
      evidences: []
    });
    return result;
  }

  answerQuestion(question: string, repo: LedgerRepository, month: string): string {
    const summary = repo.summary(month);
    if (question.includes('超支') || question.includes('预算')) {
      let worst: Budget | undefined = undefined;
      let ratio: number = 0;
      for (const budget of repo.budgets) {
        if (budget.month !== month || budget.limitCents <= 0) {
          continue;
        }
        const current: number = repo.budgetUsage(month, budget.categoryId) / budget.limitCents;
        if (current > ratio) {
          ratio = current;
          worst = budget;
        }
      }
      if (worst === undefined) {
        return `${month} 还没有设置分类预算。可先给餐饮、购物等主要分类设置预算，再观察超支情况。`;
      }
      return `${month} ${repo.categoryName(worst.categoryId)}预算使用率为 ${Math.round(ratio * 100)}%，是当前最容易超支的分类。已使用 ${formatMoney(repo.budgetUsage(month, worst.categoryId))}，预算 ${formatMoney(worst.limitCents)}。`;
    }
    if (question.includes('固定') || question.includes('订阅')) {
      return this.recurringAnswer(repo, month);
    }
    if (question.includes('异常') || question.includes('重复')) {
      const count: number = repo.duplicates().length;
      return count === 0
        ? '未发现金额相同且时间接近的疑似重复账单。'
        : `发现 ${count} 笔疑似重复账单，已在洞察页列出证据，请逐笔核对。`;
    }
    if (question.includes('存') || question.includes('节省')) {
      const yearly: number = 30 * 365 * 100;
      return `如果每天少花 30 元，一年理论上可多存 ${formatMoney(yearly)}。这是确定性计算，未考虑收入变化和实际执行情况。`;
    }
    return `${month} 收入 ${formatMoney(summary.incomeCents)}，支出 ${formatMoney(summary.expenseCents)}，结余 ${formatMoney(summary.balanceCents)}。你可以在洞察页查看分类占比和每条结论对应的账单。`;
  }

  private recurringAnswer(repo: LedgerRepository, month: string): string {
    const counts: Map<string, number> = new Map<string, number>();
    for (const t of repo.txns) {
      if (t.deleted || t.type !== TxType.EXPENSE || t.merchant.length === 0) {
        continue;
      }
      const key: string = `${t.merchant}|${monthKey(t.occurredAt).slice(0, 7)}`;
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    const merchants: Map<string, number> = new Map<string, number>();
    for (const t of repo.txns) {
      if (t.deleted || t.type !== TxType.EXPENSE || t.merchant.length === 0) {
        continue;
      }
      let months: number = 0;
      for (let i: number = 1; i <= 6; i++) {
        if (counts.has(`${t.merchant}|${this.shiftMonth(month, -i)}`)) {
          months++;
        }
      }
      if (months >= 2) {
        merchants.set(t.merchant, months);
      }
    }
    if (merchants.size === 0) {
      return '近六个月未发现连续出现的同一商户支出。';
    }
    const names: string[] = [];
    merchants.forEach((value: number, key: string) => {
      names.push(`${key}（${value} 个月）`);
    });
    return `近六个月反复出现的商户：${names.slice(0, 5).join('、')}。建议核对是否属于忘记取消的订阅。`;
  }

  private averageOfPreviousMonths(repo: LedgerRepository, categoryId: string, month: string, count: number): number {
    let total: number = 0;
    let valid: number = 0;
    for (let i: number = 1; i <= count; i++) {
      const key: string = this.shiftMonth(month, -i);
      const stats: CategoryStat[] = repo.categoryStats(key);
      const found: CategoryStat | undefined = stats.find((s: CategoryStat) => s.categoryId === categoryId);
      if (found !== undefined && found.amountCents > 0) {
        total += found.amountCents;
        valid++;
      }
    }
    return valid === 0 ? 0 : Math.round(total / valid);
  }

  private evidencesForCategory(repo: LedgerRepository, categoryId: string, month: string): InsightEvidence[] {
    const txns: Txn[] = repo.txns.filter((t: Txn) =>
      !t.deleted && t.type === TxType.EXPENSE && monthKey(t.occurredAt) === month && repo.rootCategoryPublic(t.categoryId) === categoryId
    );
    txns.sort((a: Txn, b: Txn) => b.amountCents - a.amountCents);
    const result: InsightEvidence[] = [];
    for (let i: number = 0; i < Math.min(txns.length, 6); i++) {
      const t: Txn = txns[i];
      result.push({
        txnId: t.id,
        title: t.merchant.length > 0 ? t.merchant : t.note,
        meta: `${repo.categoryName(t.categoryId)} · ${monthKey(t.occurredAt)}`,
        amountCents: t.amountCents
      });
    }
    return result;
  }

  private shiftMonth(month: string, delta: number): string {
    const parts: string[] = month.split('-');
    const date: Date = new Date(Number.parseInt(parts[0], 10), Number.parseInt(parts[1], 10) - 1 + delta, 1);
    return monthKey(date.getTime());
  }
}
