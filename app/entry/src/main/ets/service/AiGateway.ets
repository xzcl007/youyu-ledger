import { http } from '@kit.NetworkKit';
import { LedgerRepository } from '../data/LedgerRepository';
import { CategoryStat, MonthSummary, TrendPoint } from '../model/LedgerModels';

export interface AiPayload {
  month: string;
  summary: MonthSummary;
  categories: CategoryStat[];
  trend: TrendPoint[];
  duplicateCount: number;
  privacyNote: string;
}

interface GatewayResponse {
  text?: string;
}

interface AiHeaders {
  'Content-Type': string;
  'Authorization'?: string;
}

interface ChatMessage {
  role: string;
  content: string;
}

interface ChatChoice {
  message?: ChatMessage;
}

interface ChatCompletionResponse {
  choices?: ChatChoice[];
}

const INSTRUCTION: string = '请基于给定的聚合统计结果，用简洁中文解释消费变化并给出可执行建议。不要自行计算金额，不要编造数据中不存在的账单。';

export class AiGateway {
  buildPayload(repo: LedgerRepository, month: string): AiPayload {
    return {
      month: month,
      summary: repo.summary(month),
      categories: repo.categoryStats(month),
      trend: repo.trend(3),
      duplicateCount: repo.duplicates().length,
      privacyNote: '仅发送聚合统计与分类名称，不发送账单备注、商户明细、凭证图片或账户余额。'
    };
  }

  previewPayload(repo: LedgerRepository, month: string): string {
    return JSON.stringify(this.buildPayload(repo, month), null, 2);
  }

  /**
   * 两种调用模式：
   * 1) 填了 API Key：直连 OpenAI 兼容的 chat/completions 接口（Authorization: Bearer <key>）；
   * 2) 未填 Key：走自建网关协议（POST {instruction, localText, payload}，返回 {text}）。
   * 地址为空或失败时由调用方回退到本地结论。
   */
  async enhance(
    payload: AiPayload,
    localText: string,
    endpoint: string,
    apiKey: string,
    model: string
  ): Promise<string> {
    const url: string = endpoint.trim();
    if (url.length === 0) {
      return localText;
    }
    const key: string = apiKey.trim();
    const useDirect: boolean = key.length > 0;
    let headers: AiHeaders = { 'Content-Type': 'application/json' };
    let body: string = '';
    if (useDirect) {
      const modelName: string = model.trim().length > 0 ? model.trim() : 'deepseek-chat';
      headers = {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${key}`
      };
      const messages: ChatMessage[] = [
        { role: 'system', content: INSTRUCTION },
        { role: 'user', content: `本月聚合统计（JSON）：${JSON.stringify(payload)}\n本地结论：${localText}` }
      ];
      body = JSON.stringify({ model: modelName, stream: false, messages: messages });
    } else {
      body = JSON.stringify({ instruction: INSTRUCTION, localText: localText, payload: payload });
    }

    const httpRequest: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await httpRequest.request(url, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: body,
        connectTimeout: 15000,
        readTimeout: 30000
      });
      if (response.responseCode !== 200) {
        throw new Error(this.describeError(response.responseCode, useDirect));
      }
      const result: string = response.result as string;
      const text: string = useDirect ? this.readChat(result) : this.readGateway(result);
      return text.length > 0 ? text : localText;
    } finally {
      httpRequest.destroy();
    }
  }

  private describeError(code: number, useDirect: boolean): string {
    if (code === 401 || code === 403) {
      return useDirect
        ? `AI 接口鉴权失败（${code}），请检查 API Key`
        : `AI 网关拒绝访问（${code}）`;
    }
    if (code === 404) {
      return 'AI 接口地址不存在（404），请检查地址是否写全';
    }
    if (code === 429) {
      return 'AI 请求过于频繁或额度不足（429）';
    }
    return `AI 服务返回 ${code}`;
  }

  private readChat(result: string): string {
    const data: ChatCompletionResponse = JSON.parse(result) as ChatCompletionResponse;
    if (data.choices !== undefined && data.choices.length > 0) {
      const msg: ChatMessage | undefined = data.choices[0].message;
      if (msg !== undefined && msg.content !== undefined && msg.content.length > 0) {
        return msg.content;
      }
    }
    return '';
  }

  private readGateway(result: string): string {
    const data: GatewayResponse = JSON.parse(result) as GatewayResponse;
    return data.text !== undefined ? data.text : '';
  }
}
