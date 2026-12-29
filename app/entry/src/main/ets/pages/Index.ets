import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  Account,
  AppSettings,
  Budget,
  Category,
  CategoryStat,
  Insight,
  InsightEvidence,
  MonthSummary,
  RecurringRule,
  SourceType,
  Txn,
  TxType,
  defaultSettings,
  formatDate,
  formatMoney,
  monthKey
} from '../model/LedgerModels';
import { DatabaseHelper } from '../data/DatabaseHelper';
import { LedgerRepository, NewTxnInput } from '../data/LedgerRepository';
import { SmartInputParser, ParsedDraft } from '../service/SmartInputParser';
import { InsightService } from '../service/InsightService';
import { AiGateway } from '../service/AiGateway';
import { BackupService } from '../service/BackupService';
import { OcrService } from '../service/OcrService';

interface LedgerOption {
  value: string;
}

const ACCENT: string = '#2E7CF6';
const ACCENT_DARK: string = '#1B5FD0';
const ACCENT_SOFT: string = '#E8F2FF';
const LEMON: string = '#FFAD4D';
const PAGE_BG: string = '#F5F9FF';
const TEXT: string = '#16233A';
const MUTED: string = '#607089';
const LINE: string = '#DCE7F5';
const EXPENSE: string = '#EF5F4C';
const INCOME: string = '#12B886';

@Entry
@Component
struct Index {
  private db: DatabaseHelper = new DatabaseHelper();
  private repo: LedgerRepository = new LedgerRepository(this.db);
  private parser: SmartInputParser = new SmartInputParser();
  private insightService: InsightService = new InsightService();
  private aiGateway: AiGateway = new AiGateway();
  private backupService: BackupService = new BackupService();
  private ocrService: OcrService = new OcrService();

  @State writingFile: boolean = false;
  @State ready: boolean = false;
  @State initError: string = '';
  @State locked: boolean = false;
  @State pinInput: string = '';
  @State activeTab: number = 0;
  @State currentMonth: string = monthKey(Date.now());
  @State txns: Txn[] = [];
  @State accounts: Account[] = [];
  @State categories: Category[] = [];
  @State budgets: Budget[] = [];
  @State rules: RecurringRule[] = [];
  @State settings: AppSettings = defaultSettings();
  @State summary: MonthSummary = {
    month: '', expenseCents: 0, incomeCents: 0, refundCents: 0,
    transferCents: 0, balanceCents: 0, txnCount: 0
  };
  @State insights: Insight[] = [];

  @State sheet: string = '';
  @State toastText: string = '';
  @State selectedTxnId: string = '';
  @State activeInsightId: string = '';
  @State privacyPreview: string = '';
  @State question: string = '';
  @State answer: string = '';

  @State typeIndex: number = 0;
  @State amountText: string = '';
  @State noteText: string = '';
  @State merchantText: string = '';
  @State categoryIndex: number = 0;
  @State accountIndex: number = 0;
  @State toAccountIndex: number = 0;
  @State refundSourceIndex: number = 0;
  @State occurredAt: number = Date.now();
  @State activeSource: SourceType = SourceType.MANUAL;

  @State textInput: string = '';
  @State parsed: ParsedDraft = {
    input: {
      type: TxType.EXPENSE, amountCents: 0, categoryId: '', accountId: 'acc_wechat',
      toAccountId: '', note: '', merchant: '', occurredAt: Date.now(),
      source: SourceType.TEXT, receiptPath: '', refundOf: ''
    },
    confidence: 0,
    explanation: ''
  };
  @State ocrText: string = '';
  @State budgetCategoryIndex: number = 0;
  @State budgetLimitText: string = '';
  @State aiEndpointInput: string = '';
  @State aiApiKeyInput: string = '';
  @State aiModelInput: string = 'deepseek-chat';
  @State pinSettingInput: string = '';
  @State searchText: string = '';
  @State billFilter: number = 0;

  private get context(): common.Context {
    const stored: common.Context | undefined = AppStorage.get<common.Context>('abilityContext');
    if (stored !== undefined) {
      return stored;
    }
    return this.getUIContext().getHostContext() as common.Context;
  }

  private resolveContext(): common.Context {
    const stored: common.Context | undefined = AppStorage.get<common.Context>('abilityContext');
    if (stored !== undefined) {
      return stored;
    }
    try {
      const ctx: common.Context | undefined = this.getUIContext().getHostContext();
      if (ctx !== undefined && ctx !== null) {
        return ctx;
      }
    } catch (error) {
      hilog.warn(0x5101, 'YouyuLedger', `getHostContext failed: ${(error as Error).message}`);
    }
    throw new Error('无法获取应用上下文');
  }

  async aboutToAppear(): Promise<void> {
    await this.bootstrap();
  }

  private async bootstrap(): Promise<void> {
    this.initError = '';
    try {
      const ctx: common.Context = this.resolveContext();
      hilog.info(0x5101, 'YouyuLedger', `bootstrap start, dbDir=${ctx.databaseDir}`);
      await this.repo.init(ctx);
      await this.reload();
      this.ready = true;
      if (this.settings.appLockEnabled && this.settings.lockPin.length > 0) {
        this.locked = true;
      }
      hilog.info(0x5101, 'YouyuLedger', 'bootstrap ready');
    } catch (error) {
      const e: Error = error as Error;
      const msg: string = e.message.length > 0 ? e.message : '未知错误';
      hilog.error(0x5101, 'YouyuLedger', `bootstrap failed: ${msg}`);
      this.initError = msg;
      this.toast(`初始化失败：${msg}`);
    }
  }

  aboutToDisappear(): void {
    this.ocrService.release();
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.Header()
        if (this.ready) {
          Tabs({ barPosition: BarPosition.End, index: this.activeTab }) {
            TabContent() {
              this.HomeContent()
            }.tabBar('首页')
            TabContent() {
              this.BillsContent()
            }.tabBar('账单')
            TabContent() {
              this.InsightsContent()
            }.tabBar('洞察')
            TabContent() {
              this.SettingsContent()
            }.tabBar('我的')
          }
          .width('100%')
          .layoutWeight(1)
          .barBackgroundColor('#FFFFFF')
          .onChange((index: number) => {
            this.activeTab = index;
          })
        } else {
          Column({ space: 10 }) {
            if (this.initError.length > 0) {
              Text('本地账本打开失败').fontSize(15).fontColor(TEXT).fontWeight(FontWeight.Medium)
              Text(this.initError).fontSize(12).fontColor(MUTED).textAlign(TextAlign.Center)
                .padding({ left: 32, right: 32 })
              Button('重试').height(36).fontSize(13).backgroundColor(ACCENT).fontColor('#FFFFFF')
                .borderRadius(18).onClick(() => { this.bootstrap(); })
            } else {
              Text('正在打开本地账本…').fontSize(14).fontColor(MUTED)
            }
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(PAGE_BG)

      if (this.locked) {
        this.LockView()
      }
      if (this.sheet.length > 0 && !this.locked) {
        this.SheetLayer()
      }
      if (this.toastText.length > 0) {
        Column() {
          Text(this.toastText)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor('#1C2B4A')
            .borderRadius(12)
        }
        .width('100%')
        .padding({ bottom: 90 })
        .justifyContent(FlexAlign.End)
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(200)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  Header() {
    Row({ space: 10 }) {
      Image($r('app.media.app_icon'))
        .width(34)
        .height(34)
        .borderRadius(10)
      Column() {
        Text('有余记账')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(TEXT)
        Text(this.currentMonth + ' · 本地账本')
          .fontSize(11)
          .fontColor(MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      Blank()
      Button('+ 记一笔')
        .height(36)
        .fontSize(13)
        .backgroundColor(ACCENT)
        .fontColor('#FFFFFF')
        .borderRadius(18)
        .onClick(() => this.openManual(SourceType.MANUAL))
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 12, bottom: 12 })
    .backgroundColor(PAGE_BG)
  }

  @Builder
  HomeContent() {
    Scroll() {
      Column({ space: 12 }) {
        Column() {
          Text('本月结余').fontSize(12).fontColor('#C9DEFA')
          Text(formatMoney(this.summary.balanceCents))
            .fontSize(32)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .margin({ top: 4, bottom: 10 })
          Row() {
            Text(`支出 ${formatMoney(this.summary.expenseCents)}`).fontSize(12).fontColor('#FFFFFF')
            Text(`收入 ${formatMoney(this.summary.incomeCents)}`).fontSize(12).fontColor('#FFFFFF')
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
        .width('100%')
        .padding(18)
        .borderRadius(20)
        .backgroundColor('#1B4BC2')

        Row({ space: 10 }) {
          this.QuickAction('手动', (): void => this.openManual(SourceType.MANUAL))
          this.QuickAction('一句话', (): void => { this.textInput = ''; this.sheet = 'text'; })
          this.QuickAction('小票', (): void => { this.sheet = 'ocr'; })
        }
        .width('100%')

        this.BudgetSection()
        this.AiCard()
        Column() {
          Row() {
            Text('最近账单').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
            Blank()
            Text('查看全部 >').fontSize(12).fontColor(ACCENT_DARK).onClick(() => { this.activeTab = 1; })
          }.width('100%')
          ForEach(this.recentTxns(), (t: Txn) => { this.TxnRow(t) }, (t: Txn) => t.id)
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor('#FFFFFF')
        .border({ width: 1, color: LINE })

        Text('提示：转账不计收支，退款关联原账单；所有智能录入都需要你确认。')
          .fontSize(11)
          .fontColor(MUTED)
          .padding({ bottom: 20 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  QuickAction(label: string, action: () => void) {
    Column() {
      Text(label).fontSize(12).fontColor(ACCENT_DARK)
    }
    .width('33%')
    .height(64)
    .borderRadius(14)
    .backgroundColor(ACCENT_SOFT)
    .justifyContent(FlexAlign.Center)
    .onClick(action)
  }

  @Builder
  BudgetSection() {
    Column() {
      Row() {
        Text('预算进度').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
        Blank()
        Text('设置').fontSize(12).fontColor(ACCENT_DARK).onClick(() => { this.sheet = 'budget'; })
      }.width('100%')
      if (this.budgets.length === 0) {
        Text('还没有分类预算。给餐饮、购物设置预算后，这里会显示进度。')
          .fontSize(12).fontColor(MUTED).margin({ top: 8 })
      }
      ForEach(this.budgets.filter((b: Budget) => b.month === this.currentMonth), (b: Budget) => {
        Column() {
          Row() {
            Text(this.categoryName(b.categoryId)).fontSize(12).fontColor(TEXT)
            Blank()
            Text(`${formatMoney(this.repo.budgetUsage(this.currentMonth, b.categoryId))} / ${formatMoney(b.limitCents)}`)
              .fontSize(11).fontColor(MUTED)
          }.width('100%')
          this.ProgressBar(this.repo.budgetUsage(this.currentMonth, b.categoryId), b.limitCents)
        }.width('100%').margin({ top: 10 })
      }, (b: Budget) => b.id)
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor('#FFFFFF')
    .border({ width: 1, color: LINE })
  }

  @Builder
  ProgressBar(value: number, limit: number) {
    Stack() {
      Row().width('100%').height(7).borderRadius(4).backgroundColor('#E6F0FF')
      Row()
        .width(limit === 0 ? 0 : Math.min(100, Math.round((value * 100) / limit)) + '%')
        .height(7)
        .borderRadius(4)
        .backgroundColor(value > limit ? EXPENSE : ACCENT)
    }
    .width('100%')
    .margin({ top: 6 })
  }

  @Builder
  AiCard() {
    Column() {
      Text('本地洞察').fontSize(11).fontWeight(FontWeight.Bold).fontColor(ACCENT_DARK)
      Text(this.insights.length > 0 ? this.insights[0].title : '记几笔账后，这里会生成消费解读')
        .fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT).margin({ top: 6 })
      Text(this.insights.length > 0 ? this.insights[0].detail : '金额和结论来自本地统计，不依赖网络。')
        .fontSize(12).fontColor(MUTED).margin({ top: 6 })
      Button('查看依据')
        .height(32).fontSize(12).backgroundColor(ACCENT).fontColor('#FFFFFF')
        .borderRadius(16).margin({ top: 10 })
        .onClick(() => {
          if (this.insights.length > 0) {
            this.activeInsightId = this.insights[0].id;
            this.sheet = 'evidence';
          }
        })
    }
    .width('100%')
    .padding(16)
    .borderRadius(16)
    .backgroundColor(ACCENT_SOFT)
    .border({ width: 1, color: '#C9DDFB' })
  }

  @Builder
  TxnRow(t: Txn) {
    Row({ space: 10 }) {
      Column() {
        Text(this.categoryIcon(t)).fontSize(13).fontColor(ACCENT_DARK)
      }
      .width(36).height(36).borderRadius(12).backgroundColor('#EAF3FF')
      .justifyContent(FlexAlign.Center)
      Column() {
        Text(t.merchant.length > 0 ? t.merchant : (t.note.length > 0 ? t.note : this.categoryName(t.categoryId)))
          .fontSize(13).fontColor(TEXT)
        Text(`${this.categoryName(t.categoryId)} · ${t.accountId}`)
          .fontSize(10).fontColor(MUTED)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.txnAmountText(t))
        .fontSize(13).fontWeight(FontWeight.Bold)
        .fontColor(this.txnAmountColor(t))
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .onClick(() => { this.selectedTxnId = t.id; this.sheet = 'detail'; })
  }

  @Builder
  BillsContent() {
    Column() {
      Row({ space: 6 }) {
        ForEach(['全部', '支出', '收入', '转账', '回收站'], (label: string, index: number) => {
          Text(label)
            .fontSize(12)
            .fontColor(this.billFilter === index ? '#FFFFFF' : MUTED)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(this.billFilter === index ? ACCENT : ACCENT_SOFT)
            .onClick(() => { this.billFilter = index; })
        }, (label: string) => label)
      }.width('100%').padding({ left: 16, right: 16, top: 10 })

      TextInput({ placeholder: '搜索商户、备注或分类', text: this.searchText })
        .height(40)
        .fontSize(13)
        .backgroundColor('#FFFFFF')
        .borderRadius(12)
        .margin({ left: 16, right: 16, top: 10, bottom: 6 })
        .onChange((value: string) => { this.searchText = value; })

      List() {
        ForEach(this.filteredTxns(), (t: Txn) => {
          ListItem() { this.TxnRow(t) }
        }, (t: Txn) => t.id)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  InsightsContent() {
    Scroll() {
      Column({ space: 12 }) {
        Column() {
          Row() {
            Text(this.currentMonth + ' 洞察').fontSize(16).fontWeight(FontWeight.Bold).fontColor(TEXT)
            Blank()
            Text('上月').fontSize(12).fontColor(ACCENT_DARK).onClick(() => this.shiftMonth(-1))
            Text('下月').fontSize(12).fontColor(ACCENT_DARK).onClick(() => this.shiftMonth(1))
          }.width('100%')
          Text(`支出 ${formatMoney(this.summary.expenseCents)} · 结余 ${formatMoney(this.summary.balanceCents)}`)
            .fontSize(12).fontColor(MUTED).margin({ top: 6 })
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        Column() {
          Text('分类占比').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          ForEach(this.repo.categoryStats(this.currentMonth), (s: CategoryStat) => {
            Column() {
              Row() {
                Text(s.name).fontSize(12).fontColor(TEXT)
                Blank()
                Text(`${formatMoney(s.amountCents)} · ${s.percent}%`).fontSize(11).fontColor(MUTED)
              }.width('100%')
              this.ProgressBar(s.amountCents, this.summary.expenseCents)
            }.width('100%').margin({ top: 10 })
          }, (s: CategoryStat) => s.categoryId)
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        ForEach(this.insights, (insight: Insight) => {
          Column() {
            Text(insight.title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(TEXT)
            Text(insight.detail).fontSize(12).fontColor(MUTED).margin({ top: 6 })
            Row() {
              Button('查看依据').height(30).fontSize(11).backgroundColor(ACCENT_SOFT)
                .fontColor(ACCENT_DARK).borderRadius(15)
                .onClick(() => { this.activeInsightId = insight.id; this.sheet = 'evidence'; })
              if (this.settings.cloudAiEnabled) {
                Button('云端润色').height(30).fontSize(11).backgroundColor(ACCENT)
                  .fontColor('#FFFFFF').borderRadius(15).margin({ left: 8 })
                  .onClick(() => this.enhanceInsight(insight))
              }
            }.margin({ top: 10 })
          }
          .width('100%').padding(14).borderRadius(16)
          .backgroundColor(ACCENT_SOFT).border({ width: 1, color: '#C9DDFB' })
        }, (insight: Insight) => insight.id)

        Column() {
          Text('问一问账本').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          TextInput({ placeholder: '例如：这个月哪类消费最容易超支？', text: this.question })
            .height(42).fontSize(13).margin({ top: 8 }).backgroundColor('#FFFFFF').borderRadius(12)
            .onChange((value: string) => { this.question = value; })
          Button('提问').height(36).fontSize(12).backgroundColor(ACCENT)
            .fontColor('#FFFFFF').borderRadius(18).margin({ top: 8 })
            .onClick(() => { this.answer = this.insightService.answerQuestion(this.question, this.repo, this.currentMonth); })
          if (this.answer.length > 0) {
            Text(this.answer).fontSize(12).fontColor(TEXT).margin({ top: 10 }).padding(12)
              .backgroundColor('#FFFFFF').borderRadius(12)
          }
        }
        .width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })
        .margin({ bottom: 20 })
      }
      .width('100%').padding({ left: 16, right: 16, top: 8 })
    }
    .width('100%').scrollBar(BarState.Off)
  }

  @Builder
  SettingsContent() {
    Scroll() {
      Column({ space: 12 }) {
        Column() {
          Text('账户余额').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          ForEach(this.accounts, (a: Account) => {
            Row() {
              Text(a.name).fontSize(13).fontColor(TEXT)
              Blank()
              Text(formatMoney(a.balanceCents)).fontSize(13).fontColor(TEXT)
            }.width('100%').padding({ top: 8, bottom: 8 })
          }, (a: Account) => a.id)
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        Column() {
          Text('隐私与 AI').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Row() {
            Text('增强 AI（云端润色）').fontSize(13).fontColor(TEXT).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.settings.cloudAiEnabled })
              .onChange((value: boolean) => {
                if (value) {
                  this.privacyPreview = this.aiGateway.previewPayload(this.repo, this.currentMonth);
                  this.sheet = 'privacy';
                } else {
                  this.settings.cloudAiEnabled = false;
                  this.repo.saveSettings(this.settings);
                  this.toast('已关闭云端 AI');
                }
              })
          }.width('100%').margin({ top: 10 })
          Text('默认关闭。开启前会逐项展示发送范围，可以只发送汇总数据。')
            .fontSize(11).fontColor(MUTED)
          Button('预览发送内容').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
            .fontColor(ACCENT_DARK).borderRadius(17).margin({ top: 8 })
            .onClick(() => { this.privacyPreview = this.aiGateway.previewPayload(this.repo, this.currentMonth); this.sheet = 'privacy'; })
          TextInput({ placeholder: 'AI 接口地址（如 https://api.deepseek.com/chat/completions）', text: this.aiEndpointInput })
            .height(40).fontSize(12).margin({ top: 8 }).backgroundColor('#FFFFFF').borderRadius(12)
            .onChange((value: string) => { this.aiEndpointInput = value; })
          TextInput({ placeholder: 'AI API Key（仅存本机加密数据库，不进备份）', text: this.aiApiKeyInput })
            .height(40).fontSize(12).margin({ top: 6 }).backgroundColor('#FFFFFF').borderRadius(12)
            .type(InputType.Password)
            .onChange((value: string) => { this.aiApiKeyInput = value; })
          TextInput({ placeholder: '模型名称，如 deepseek-chat', text: this.aiModelInput })
            .height(40).fontSize(12).margin({ top: 6 }).backgroundColor('#FFFFFF').borderRadius(12)
            .onChange((value: string) => { this.aiModelInput = value; })
          Text('填了 Key 走 OpenAI 兼容的 chat/completions 直连；留空则按网关协议调用自建服务。')
            .fontSize(10).fontColor(MUTED).margin({ top: 4 })
          Button('保存 AI 配置').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
            .fontColor(ACCENT_DARK).borderRadius(17).margin({ top: 6 })
            .onClick(() => {
              this.settings.aiEndpoint = this.aiEndpointInput.trim();
              this.settings.aiApiKey = this.aiApiKeyInput.trim();
              const modelName: string = this.aiModelInput.trim();
              this.settings.aiModel = modelName.length > 0 ? modelName : 'deepseek-chat';
              this.aiModelInput = this.settings.aiModel;
              this.repo.saveSettings(this.settings);
              this.toast('AI 配置已保存（Key 仅存本机）');
            })
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        Column() {
          Text('应用锁').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Row() {
            Text('启动时输入 PIN').fontSize(13).fontColor(TEXT).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.settings.appLockEnabled })
              .onChange((value: boolean) => {
                if (value && this.settings.lockPin.length === 0) {
                  this.toast('请先设置 4 位 PIN');
                  return;
                }
                this.settings.appLockEnabled = value;
                this.repo.saveSettings(this.settings);
              })
          }.width('100%').margin({ top: 10 })
          TextInput({ placeholder: '设置 4 位数字 PIN', text: this.pinSettingInput })
            .height(40).fontSize(12).margin({ top: 8 }).backgroundColor('#FFFFFF').borderRadius(12)
            .onChange((value: string) => { this.pinSettingInput = value; })
          Button('保存 PIN').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
            .fontColor(ACCENT_DARK).borderRadius(17).margin({ top: 6 })
            .onClick(() => {
              if (this.pinSettingInput.length < 4) {
                this.toast('PIN 至少 4 位');
                return;
              }
              this.settings.lockPin = this.pinSettingInput;
              this.repo.saveSettings(this.settings);
              this.toast('PIN 已保存到加密数据库');
            })
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        Column() {
          Text('周期账单').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          ForEach(this.rules, (rule: RecurringRule) => {
            Row() {
              Text(`${this.templateName(rule.templateId)} · 每月 ${rule.dayOfMonth} 日`)
                .fontSize(12).fontColor(TEXT).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: rule.enabled })
                .onChange((value: boolean) => this.repo.toggleRule(rule.id, value))
            }.width('100%').padding({ top: 8, bottom: 8 })
          }, (rule: RecurringRule) => rule.id)
          if (this.rules.length === 0) {
            Text('在账单详情里可以把一笔账单设为每月重复。').fontSize(11).fontColor(MUTED)
          }
          Button('检查并执行到期账单').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
            .fontColor(ACCENT_DARK).borderRadius(17).margin({ top: 8 })
            .onClick(async () => {
              const count: number = await this.repo.runDueRules();
              await this.reload();
              this.toast(count > 0 ? `已生成 ${count} 笔周期账单` : '没有到期账单');
            })
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })

        Column() {
          Text('数据与备份').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Row({ space: 8 }) {
            Button('本地备份').height(34).fontSize(12).backgroundColor(ACCENT)
              .fontColor('#FFFFFF').borderRadius(17)
              .enabled(!this.writingFile)
              .onClick(async () => {
                this.writingFile = true;
                try {
                  await this.backupService.backup(this.repo, this.context);
                  await this.reload();
                  this.toast('备份已保存到应用文件目录');
                } finally {
                  this.writingFile = false;
                }
              })
            Button('导出 CSV').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
              .fontColor(ACCENT_DARK).borderRadius(17)
              .enabled(!this.writingFile)
              .onClick(async () => {
                this.writingFile = true;
                try {
                  await this.backupService.exportCsv(this.repo, this.context);
                  this.toast('CSV 已导出到应用文件目录');
                } finally {
                  this.writingFile = false;
                }
              })
          }.margin({ top: 10 })
          Button('恢复最近备份').height(34).fontSize(12).backgroundColor(ACCENT_SOFT)
            .fontColor(ACCENT_DARK).borderRadius(17).margin({ top: 8 })
            .enabled(!this.writingFile)
            .onClick(async () => {
              const files: string[] = this.backupService.listBackups(this.context).sort().reverse();
              if (files.length === 0) {
                this.toast('没有可用备份');
                return;
              }
              await this.backupService.restore(this.repo, this.context, files[0]);
              await this.reload();
              this.toast('备份已恢复');
            })
          if (this.settings.lastBackupAt > 0) {
            Text(`上次备份：${formatDate(this.settings.lastBackupAt)}`)
              .fontSize(11).fontColor(MUTED).margin({ top: 8 })
          }
        }.width('100%').padding(14).borderRadius(16).backgroundColor('#FFFFFF').border({ width: 1, color: LINE })
        .margin({ bottom: 20 })
      }
      .width('100%').padding({ left: 16, right: 16, top: 8 })
    }
    .width('100%').scrollBar(BarState.Off)
  }

  @Builder
  SheetLayer() {
    Column() {
      Column() {
        Row() {
          Text(this.sheetTitle()).fontSize(16).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Blank()
          Text('关闭').fontSize(13).fontColor(ACCENT_DARK).onClick(() => { this.sheet = ''; })
        }.width('100%')

        if (this.sheet === 'manual') {
          this.ManualForm()
        }
        if (this.sheet === 'text') {
          this.TextForm()
        }
        if (this.sheet === 'ocr') {
          this.OcrForm()
        }
        if (this.sheet === 'detail') {
          this.DetailContent()
        }
        if (this.sheet === 'evidence') {
          this.EvidenceContent()
        }
        if (this.sheet === 'privacy') {
          this.PrivacyContent()
        }
        if (this.sheet === 'budget') {
          this.BudgetForm()
        }
      }
      .width('100%')
      .constraintSize({ maxHeight: '86%' })
      .padding(18)
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor('#FFFFFF')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.End)
    .backgroundColor('rgba(12,24,48,0.42)')
    .zIndex(150)
    .onClick(() => { this.sheet = ''; })
  }

  @Builder
  ManualForm() {
    Scroll() {
      Column({ space: 10 }) {
        Row({ space: 6 }) {
          ForEach(['支出', '收入', '转账', '退款'], (label: string, index: number) => {
            Text(label)
              .fontSize(12)
              .fontColor(this.typeIndex === index ? '#FFFFFF' : MUTED)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(14)
              .backgroundColor(this.typeIndex === index ? ACCENT : ACCENT_SOFT)
              .onClick(() => { this.typeIndex = index; this.categoryIndex = 0; })
          }, (label: string) => label)
        }.width('100%')

        TextInput({ placeholder: '金额，例如 35.50', text: this.amountText })
          .height(46).fontSize(20).type(InputType.Number)
          .backgroundColor('#F4F8FF').borderRadius(12)
          .onChange((value: string) => { this.amountText = value; })

        if (this.typeIndex !== 2) {
          Column({ space: 4 }) {
            Text('分类').fontSize(11).fontColor(MUTED)
            Select(this.categoryOptions())
              .selected(this.categoryIndex)
              .onSelect((index: number) => { this.categoryIndex = index; })
              .width('100%').height(44)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        Column({ space: 4 }) {
          Text(this.typeIndex === 2 ? '转出账户' : '账户').fontSize(11).fontColor(MUTED)
          Select(this.accountOptions())
            .selected(this.accountIndex)
            .onSelect((index: number) => { this.accountIndex = index; })
            .width('100%').height(44)
        }.width('100%').alignItems(HorizontalAlign.Start)

        if (this.typeIndex === 2) {
          Column({ space: 4 }) {
            Text('转入账户').fontSize(11).fontColor(MUTED)
            Select(this.toAccountOptions())
              .selected(this.toAccountIndex)
              .onSelect((index: number) => { this.toAccountIndex = index; })
              .width('100%').height(44)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        if (this.typeIndex === 3) {
          Column({ space: 4 }) {
            Text('关联原账单（可选）').fontSize(11).fontColor(MUTED)
            Select(this.refundOptions())
              .selected(this.refundSourceIndex)
              .onSelect((index: number) => {
                this.refundSourceIndex = index;
                this.linkRefundCategory(index);
              })
              .width('100%').height(44)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        TextInput({ placeholder: '商户（可选）', text: this.merchantText })
          .height(42).fontSize(13).backgroundColor('#F4F8FF').borderRadius(12)
          .onChange((value: string) => { this.merchantText = value; })
        TextInput({ placeholder: '备注', text: this.noteText })
          .height(42).fontSize(13).backgroundColor('#F4F8FF').borderRadius(12)
          .onChange((value: string) => { this.noteText = value; })

        Text(`来源：${this.sourceName(this.activeSource)} · 时间：${formatDate(this.occurredAt)}`)
          .fontSize(11).fontColor(MUTED)
        Button('确认保存').width('100%').height(46).fontSize(14)
          .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
          .onClick(() => this.saveFromForm())
      }
      .width('100%')
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .onClick(() => {})
  }

  @Builder
  TextForm() {
    Column({ space: 10 }) {
      Text('输入一句话，例如：中午和客户吃饭 238，微信支付')
        .fontSize(12).fontColor(MUTED)
      TextArea({ placeholder: '中午和客户吃饭 238，微信支付', text: this.textInput })
        .height(90).fontSize(14).backgroundColor('#F4F8FF').borderRadius(12)
        .onChange((value: string) => { this.textInput = value; })
      Button('解析草稿').height(38).fontSize(12).backgroundColor(ACCENT_SOFT)
        .fontColor(ACCENT_DARK).borderRadius(19)
        .onClick(() => {
          this.parsed = this.parser.parse(this.textInput);
          this.applyDraft(this.parsed);
        })
      if (this.parsed.input.amountCents > 0) {
        Column() {
          Text(`识别金额：${formatMoney(this.parsed.input.amountCents)}`).fontSize(13).fontColor(TEXT)
          Text(`分类：${this.categoryName(this.parsed.input.categoryId)} · 账户：${this.accountName(this.parsed.input.accountId)}`)
            .fontSize(12).fontColor(MUTED).margin({ top: 4 })
          Text(this.parsed.explanation).fontSize(11).fontColor(MUTED).margin({ top: 4 })
        }.width('100%').padding(12).borderRadius(12).backgroundColor(ACCENT_SOFT)
        Button('填入表单并确认').width('100%').height(44).fontSize(13)
          .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
          .onClick(() => { this.sheet = 'manual'; })
      }
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  OcrForm() {
    Column({ space: 10 }) {
      Text('从相册选择小票，端侧 OCR 识别文字后仍需你逐项确认。')
        .fontSize(12).fontColor(MUTED)
      Button('选择图片并识别').width('100%').height(44).fontSize(13)
        .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
        .onClick(async () => {
          const outcome = await this.ocrService.recognizeFromGallery();
          this.ocrText = outcome.text;
          if (outcome.text.length > 0) {
            this.parsed = this.parser.parseReceiptText(outcome.text);
            this.applyDraft(this.parsed);
            this.toast(outcome.message);
          } else {
            this.toast(outcome.message);
          }
        })
      if (this.ocrText.length > 0) {
        Text(`识别文字（${this.ocrText.length} 字）`)
          .fontSize(12).fontColor(ACCENT_DARK)
        Scroll() {
          Text(this.ocrText).fontSize(12).fontColor(TEXT)
        }.height(160).width('100%').padding(10).backgroundColor('#F4F8FF').borderRadius(12)
        Button('填入表单并确认').width('100%').height(44).fontSize(13)
          .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
          .onClick(() => { this.sheet = 'manual'; })
      }
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  DetailContent() {
    Column({ space: 10 }) {
      ForEach(this.txns.filter((t: Txn) => t.id === this.selectedTxnId), (t: Txn) => {
        Column({ space: 8 }) {
          Text(this.txnAmountText(t)).fontSize(26).fontWeight(FontWeight.Bold)
            .fontColor(this.txnAmountColor(t))
          Text(`${this.categoryName(t.categoryId)} · ${this.accountName(t.accountId)}`)
            .fontSize(13).fontColor(MUTED)
          Text(`商户：${t.merchant.length > 0 ? t.merchant : '未填写'}`).fontSize(12).fontColor(TEXT)
          Text(`备注：${t.note.length > 0 ? t.note : '无'}`).fontSize(12).fontColor(TEXT)
          Text(`时间：${formatDate(t.occurredAt)} · 来源：${this.sourceName(t.source)}`)
            .fontSize(11).fontColor(MUTED)
          if (t.refundOf.length > 0) {
            Text('该笔为退款，已关联原账单').fontSize(11).fontColor(ACCENT_DARK)
          }
          Row({ space: 8 }) {
            Button(t.deleted ? '恢复' : '删除').height(36).fontSize(12)
              .backgroundColor(t.deleted ? ACCENT : EXPENSE).fontColor('#FFFFFF').borderRadius(18)
              .onClick(async () => {
                await this.repo.setDeleted(t.id, !t.deleted);
                await this.reload();
                this.sheet = '';
                this.toast(t.deleted ? '已恢复' : '已移入回收站');
              })
            if (!t.deleted) {
              Button('设为周期').height(36).fontSize(12).backgroundColor(ACCENT_SOFT)
                .fontColor(ACCENT_DARK).borderRadius(18)
                .onClick(async () => {
                  await this.repo.addRecurring(t, new Date(t.occurredAt).getDate());
                  this.sheet = '';
                  this.toast('已添加每月重复规则');
                })
            }
          }
        }.width('100%')
      }, (t: Txn) => t.id)
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  EvidenceContent() {
    Column({ space: 10 }) {
      ForEach(this.insights.filter((i: Insight) => i.id === this.activeInsightId), (insight: Insight) => {
        Column({ space: 8 }) {
          Text(insight.title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Text(insight.detail).fontSize(12).fontColor(MUTED)
          if (insight.evidences.length === 0) {
            Text('本条结论来自汇总统计，没有逐笔账单证据。').fontSize(11).fontColor(MUTED)
          }
          ForEach(insight.evidences, (e: InsightEvidence) => {
            Row() {
              Column() {
                Text(e.title).fontSize(12).fontColor(TEXT)
                Text(e.meta).fontSize(10).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text(formatMoney(e.amountCents)).fontSize(12).fontColor(EXPENSE)
            }.width('100%').padding({ top: 8, bottom: 8 })
            .onClick(() => { this.selectedTxnId = e.txnId; this.sheet = 'detail'; })
          }, (e: InsightEvidence) => e.txnId)
        }.width('100%')
      }, (i: Insight) => i.id)
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  PrivacyContent() {
    Column({ space: 10 }) {
      Text('开启增强 AI 后，每次请求只会发送以下内容。API Key 只保存在本机加密数据库，不上传凭证图片。')
        .fontSize(12).fontColor(MUTED)
      Scroll() {
        Text(this.privacyPreview).fontSize(11).fontColor(TEXT).copyOption(CopyOptions.LocalDevice)
      }.height(220).width('100%').padding(12).backgroundColor('#F4F8FF').borderRadius(12)
      Row({ space: 8 }) {
        Button('取消').height(38).fontSize(12).backgroundColor(ACCENT_SOFT)
          .fontColor(ACCENT_DARK).borderRadius(19)
          .onClick(() => { this.sheet = ''; })
        Button('仅本地统计').height(38).fontSize(12).backgroundColor(ACCENT_SOFT)
          .fontColor(ACCENT_DARK).borderRadius(19)
          .onClick(() => {
            this.settings.cloudAiEnabled = false;
            this.repo.saveSettings(this.settings);
            this.sheet = '';
            this.toast('保持本地统计');
          })
        Button('同意并开启').height(38).fontSize(12).backgroundColor(ACCENT)
          .fontColor('#FFFFFF').borderRadius(19)
          .onClick(() => {
            this.settings.cloudAiEnabled = true;
            this.repo.saveSettings(this.settings);
            this.sheet = '';
            this.toast('增强 AI 已开启');
          })
      }.width('100%')
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  BudgetForm() {
    Column({ space: 10 }) {
      Text('选择支出分类并设置每月上限。金额单位：元。')
        .fontSize(12).fontColor(MUTED)
      Select(this.rootCategoryOptions())
        .selected(this.budgetCategoryIndex)
        .onSelect((index: number) => { this.budgetCategoryIndex = index; })
        .width('100%').height(44)
      TextInput({ placeholder: '例如 800', text: this.budgetLimitText })
        .height(44).fontSize(16).type(InputType.Number)
        .backgroundColor('#F4F8FF').borderRadius(12)
        .onChange((value: string) => { this.budgetLimitText = value; })
      Button('保存预算').width('100%').height(44).fontSize(13)
        .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
        .onClick(async () => {
          const value: number = Number.parseFloat(this.budgetLimitText);
          if (Number.isNaN(value) || value <= 0) {
            this.toast('请输入有效预算');
            return;
          }
          const roots: Category[] = this.categories.filter((c: Category) => c.parentId.length === 0 && c.type === TxType.EXPENSE);
          if (roots.length === 0) {
            this.toast('没有可设置的分类');
            return;
          }
          const index: number = Math.min(this.budgetCategoryIndex, roots.length - 1);
          await this.repo.setBudget(this.currentMonth, roots[index].id, Math.round(value * 100));
          await this.reload();
          this.sheet = '';
          this.toast('预算已保存');
        })
    }
    .width('100%')
    .onClick(() => {})
  }

  @Builder
  LockView() {
    Column({ space: 12 }) {
      Image($r('app.media.app_icon')).width(64).height(64).borderRadius(18)
      Text('有余记账').fontSize(24).fontWeight(FontWeight.Bold).fontColor(TEXT)
      Text('本地账本已锁定').fontSize(14).fontColor(MUTED)
      TextInput({ placeholder: '输入 PIN', text: this.pinInput })
        .height(46).fontSize(18).type(InputType.Password)
        .backgroundColor('#FFFFFF').borderRadius(12).width('80%')
        .onChange((value: string) => { this.pinInput = value; })
      Button('解锁').width('80%').height(44).fontSize(14)
        .backgroundColor(ACCENT).fontColor('#FFFFFF').borderRadius(14)
        .onClick(() => {
          if (this.pinInput === this.settings.lockPin) {
            this.locked = false;
            this.pinInput = '';
          } else {
            this.toast('PIN 不正确');
          }
        })
    }
    .width('100%').height('100%').justifyContent(FlexAlign.Center)
    .backgroundColor(PAGE_BG).zIndex(300)
  }

  private async reload(): Promise<void> {
    await this.repo.reload();
    this.txns = this.repo.txns.slice();
    this.accounts = this.repo.accounts.slice();
    this.categories = this.repo.categories.slice();
    this.budgets = this.repo.budgets.slice();
    this.rules = this.repo.rules.slice();
    this.settings = this.repo.settings;
    this.aiEndpointInput = this.settings.aiEndpoint;
    this.aiApiKeyInput = this.settings.aiApiKey;
    this.aiModelInput = this.settings.aiModel;
    this.summary = this.repo.summary(this.currentMonth);
    this.insights = this.insightService.localInsights(this.repo, this.currentMonth);
  }

  private async saveFromForm(): Promise<void> {
    const value: number = Number.parseFloat(this.amountText);
    if (Number.isNaN(value) || value <= 0) {
      this.toast('请输入有效金额');
      return;
    }
    const type: TxType = this.typeAt(this.typeIndex);
    const categories: Category[] = this.availableCategories(type);
    const categoryId: string = categories.length === 0
      ? 'c_9_0'
      : categories[Math.min(this.categoryIndex, categories.length - 1)].id;
    const account: Account | undefined = this.accounts[Math.min(this.accountIndex, this.accounts.length - 1)];
    const toAccount: Account | undefined = this.accounts[Math.min(this.toAccountIndex, this.accounts.length - 1)];
    if (account === undefined) {
      this.toast('没有可用账户');
      return;
    }
    const input: NewTxnInput = {
      type: type,
      amountCents: Math.round(value * 100),
      categoryId: categoryId,
      accountId: account.id,
      toAccountId: type === TxType.TRANSFER && toAccount !== undefined ? toAccount.id : '',
      note: this.noteText,
      merchant: this.merchantText,
      occurredAt: this.occurredAt,
      source: this.activeSource,
      receiptPath: '',
      refundOf: type === TxType.REFUND ? this.resolveRefundOf() : ''
    };
    try {
      await this.repo.createTxn(input);
      await this.reload();
      this.sheet = '';
      this.amountText = '';
      this.noteText = '';
      this.merchantText = '';
      this.activeSource = SourceType.MANUAL;
      this.toast('已保存到本地账本');
    } catch (error) {
      this.toast('保存失败，请检查输入');
    }
  }

  private applyDraft(draft: ParsedDraft): void {
    this.amountText = (draft.input.amountCents / 100).toFixed(2);
    this.noteText = draft.input.note;
    this.merchantText = draft.input.merchant;
    this.occurredAt = draft.input.occurredAt;
    this.typeIndex = this.indexOfType(draft.input.type);
    this.accountIndex = Math.max(0, this.accounts.findIndex((a: Account) => a.id === draft.input.accountId));
    const available: Category[] = this.availableCategories(draft.input.type);
    this.categoryIndex = Math.max(0, available.findIndex((c: Category) => c.id === draft.input.categoryId));
    this.refundSourceIndex = 0;
    this.activeSource = draft.input.source;
  }

  private async enhanceInsight(insight: Insight): Promise<void> {
    if (this.settings.aiEndpoint.trim().length === 0) {
      this.toast('请先在“我的”里配置 AI 接口地址');
      return;
    }
    try {
      const payload = this.aiGateway.buildPayload(this.repo, this.currentMonth);
      const text: string = await this.aiGateway.enhance(
        payload, insight.detail, this.settings.aiEndpoint, this.settings.aiApiKey, this.settings.aiModel
      );
      const clone: Insight[] = this.insights.slice();
      for (let i: number = 0; i < clone.length; i++) {
        if (clone[i].id === insight.id) {
          clone[i] = {
            id: clone[i].id,
            title: clone[i].title,
            detail: text,
            evidences: clone[i].evidences
          };
        }
      }
      this.insights = clone;
      this.toast('云端润色完成，统计数字未改动');
    } catch (error) {
      const e: Error = error as Error;
      this.toast(e.message.length > 0 ? `云端分析失败：${e.message}` : '云端分析失败，本地结论仍可使用');
    }
  }

  private openManual(source: SourceType): void {
    this.activeSource = source;
    this.amountText = '';
    this.noteText = '';
    this.merchantText = '';
    this.typeIndex = 0;
    this.categoryIndex = 0;
    this.refundSourceIndex = 0;
    this.sheet = 'manual';
  }

  private shiftMonth(delta: number): void {
    const parts: string[] = this.currentMonth.split('-');
    const date: Date = new Date(Number.parseInt(parts[0], 10), Number.parseInt(parts[1], 10) - 1 + delta, 1);
    this.currentMonth = monthKey(date.getTime());
    this.summary = this.repo.summary(this.currentMonth);
    this.insights = this.insightService.localInsights(this.repo, this.currentMonth);
  }

  private recentTxns(): Txn[] {
    return this.txns.filter((t: Txn) => !t.deleted).slice(0, 5);
  }

  private filteredTxns(): Txn[] {
    let list: Txn[] = this.txns.filter((t: Txn) => this.billFilter === 4 ? t.deleted : !t.deleted);
    if (this.billFilter === 1) {
      list = list.filter((t: Txn) => t.type === TxType.EXPENSE || t.type === TxType.REFUND);
    } else if (this.billFilter === 2) {
      list = list.filter((t: Txn) => t.type === TxType.INCOME);
    } else if (this.billFilter === 3) {
      list = list.filter((t: Txn) => t.type === TxType.TRANSFER);
    }
    if (this.searchText.trim().length > 0) {
      const keyword: string = this.searchText.trim().toLowerCase();
      list = list.filter((t: Txn) =>
        t.note.toLowerCase().includes(keyword) ||
        t.merchant.toLowerCase().includes(keyword) ||
        this.categoryName(t.categoryId).toLowerCase().includes(keyword)
      );
    }
    return list;
  }

  private categoryOptions(): LedgerOption[] {
    const result: LedgerOption[] = [];
    for (const c of this.availableCategories(this.typeAt(this.typeIndex))) {
      result.push({ value: c.name });
    }
    if (result.length === 0) {
      result.push({ value: '未分类' });
    }
    return result;
  }

  private rootCategoryOptions(): LedgerOption[] {
    const result: LedgerOption[] = [];
    for (const c of this.categories) {
      if (c.parentId.length === 0 && c.type === TxType.EXPENSE) {
        result.push({ value: c.name });
      }
    }
    return result;
  }

  private accountOptions(): LedgerOption[] {
    const result: LedgerOption[] = [];
    for (const a of this.accounts) {
      result.push({ value: a.name });
    }
    return result;
  }

  private toAccountOptions(): LedgerOption[] {
    return this.accountOptions();
  }

  private refundCandidates(): Txn[] {
    return this.txns.filter((t: Txn) => !t.deleted && t.type === TxType.EXPENSE).slice(0, 20);
  }

  private refundOptions(): LedgerOption[] {
    const result: LedgerOption[] = [{ value: '不关联原账单' }];
    for (const t of this.refundCandidates()) {
      const name: string = t.merchant.length > 0 ? t.merchant : (t.note.length > 0 ? t.note : this.categoryName(t.categoryId));
      result.push({ value: `${name} · ${formatMoney(t.amountCents)} · ${formatDate(t.occurredAt)}` });
    }
    return result;
  }

  private linkRefundCategory(index: number): void {
    if (index <= 0) {
      return;
    }
    const candidates: Txn[] = this.refundCandidates();
    if (index > candidates.length) {
      return;
    }
    const source: Txn = candidates[index - 1];
    const rootId: string = this.repo.rootCategoryPublic(source.categoryId);
    const cats: Category[] = this.availableCategories(TxType.REFUND);
    const found: number = cats.findIndex((c: Category) => c.id === rootId);
    if (found >= 0) {
      this.categoryIndex = found;
    }
  }

  private resolveRefundOf(): string {
    if (this.refundSourceIndex <= 0) {
      return '';
    }
    const candidates: Txn[] = this.refundCandidates();
    const index: number = this.refundSourceIndex - 1;
    return index >= 0 && index < candidates.length ? candidates[index].id : '';
  }

  private availableCategories(type: TxType): Category[] {
    const categoryType: TxType = type === TxType.REFUND ? TxType.EXPENSE : type;
    return this.categories.filter((c: Category) =>
      c.type === categoryType && (c.parentId.length === 0 || categoryType !== TxType.EXPENSE)
    );
  }

  private typeAt(index: number): TxType {
    if (index === 1) {
      return TxType.INCOME;
    }
    if (index === 2) {
      return TxType.TRANSFER;
    }
    if (index === 3) {
      return TxType.REFUND;
    }
    return TxType.EXPENSE;
  }

  private indexOfType(type: TxType): number {
    if (type === TxType.INCOME) {
      return 1;
    }
    if (type === TxType.TRANSFER) {
      return 2;
    }
    if (type === TxType.REFUND) {
      return 3;
    }
    return 0;
  }

  private categoryName(id: string): string {
    const c: Category | undefined = this.categories.find((item: Category) => item.id === id);
    return c === undefined ? '未分类' : c.name;
  }

  private accountName(id: string): string {
    const a: Account | undefined = this.accounts.find((item: Account) => item.id === id);
    return a === undefined ? '未知账户' : a.name;
  }

  private categoryIcon(t: Txn): string {
    const c: Category | undefined = this.categories.find((item: Category) => item.id === t.categoryId);
    return c === undefined ? '他' : c.icon;
  }

  private templateName(id: string): string {
    const t: Txn | undefined = this.txns.find((item: Txn) => item.id === id);
    return t === undefined ? '已删除的模板' : (t.note.length > 0 ? t.note : this.categoryName(t.categoryId));
  }

  private txnAmountText(t: Txn): string {
    if (t.type === TxType.TRANSFER) {
      return `¥${(t.amountCents / 100).toFixed(2)}`;
    }
    if (t.type === TxType.EXPENSE) {
      return `-${formatMoney(t.amountCents)}`;
    }
    return `+${formatMoney(t.amountCents)}`;
  }

  private txnAmountColor(t: Txn): string {
    if (t.type === TxType.EXPENSE) {
      return EXPENSE;
    }
    if (t.type === TxType.TRANSFER) {
      return MUTED;
    }
    return INCOME;
  }

  private sourceName(source: SourceType): string {
    if (source === SourceType.TEXT) {
      return '一句话记账';
    }
    if (source === SourceType.OCR) {
      return '拍照识别';
    }
    if (source === SourceType.RECURRING) {
      return '周期账单';
    }
    if (source === SourceType.IMPORT) {
      return '账单导入';
    }
    return '手动';
  }

  private sheetTitle(): string {
    if (this.sheet === 'manual') {
      return '记一笔';
    }
    if (this.sheet === 'text') {
      return '一句话记账';
    }
    if (this.sheet === 'ocr') {
      return '小票识别';
    }
    if (this.sheet === 'detail') {
      return '账单详情';
    }
    if (this.sheet === 'evidence') {
      return '结论依据';
    }
    if (this.sheet === 'privacy') {
      return '云端 AI 数据预览';
    }
    if (this.sheet === 'budget') {
      return '设置预算';
    }
    return '';
  }

  private emptyDraft(): ParsedDraft {
    return {
      input: {
        type: TxType.EXPENSE,
        amountCents: 0,
        categoryId: '',
        accountId: 'acc_wechat',
        toAccountId: '',
        note: '',
        merchant: '',
        occurredAt: Date.now(),
        source: SourceType.TEXT,
        receiptPath: '',
        refundOf: ''
      },
      confidence: 0,
      explanation: ''
    };
  }

  private toast(message: string): void {
    this.toastText = message;
    setTimeout(() => {
      this.toastText = '';
    }, 2200);
  }
}
