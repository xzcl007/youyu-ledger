# 有余记账（youyu）· HarmonyOS 原生 App

隐私优先的鸿蒙 AI 记账应用。账本保存在本机，统计规则负责算准，AI 负责解释和建议。

## 一、版本基线

- 开发工具：DevEco Studio 26（建议 26.0.0 Release 或更高）
- SDK：HarmonyOS API 26.0.0，Stage 模型，ArkTS + ArkUI
- 目标设备：华为 Mate 80 / HarmonyOS 7；最低兼容 HarmonyOS 6（API 26）
- 包名：`com.youyu.ledger`
- 数据库：ArkData RDB，S4 安全等级，`encrypt: true`（库文件 `youyu_ledger.db`）
- OCR：Core Vision Kit `textRecognition`（端侧，需真机）
- 工程根目录：`E:\harmony-ai-ledger\app`

> 本轮已在本机用 DevEco Studio 26 自带 hvigor 6.26.22 编译通过（`assembleHap` → **BUILD SUCCESSFUL**，15s），但未配置签名证书，产出为 unsigned HAP；装机前需在 DevEco Studio 中配置自动签名。模拟器安装受宿主机虚拟化/镜像环境限制，建议直接用 Mate 80 真机调试。
> 
> 命令行复现：`DEVECO_SDK_HOME="D:/Huawei/DevEco Studio/sdk" "/d/Huawei/DevEco Studio/tools/hvigor/bin/hvigorw" --mode module -p module=entry@default -p product=default assembleHap --no-daemon`

## 一·五、品牌与视觉

- 名称：**有余记账**（youyu）——取自「年年有余」，logo 是一枚会游的铜钱（圆钱方孔 + 圆润鲸尾 + 琥珀鱼眼）。
- 品牌资产：`brand/logo.svg`、`brand/logo-1024.png`、`brand/logo-512.png`，由 `brand/make_logo.py` 生成；App 图标为 `app_icon.png`。
- Logo 风格（v4 浅底平面化）：浅蓝 `#E8F2FF` 圆角底 + 蓝青 `#2E7CF6` 鱼身 + 平涂琥珀橙 `#FF9F2E` 鱼眼，无渐变、无投影、无高光；历史渐变版存放在 `brand/alternates/`。
- 主色：蓝青 `#2E7CF6`（深 `#1B5FD0` / 浅 `#E8F2FF`）；页面底色 `#F5F9FF`；点缀琥珀橙 `#FFAD4D`。
- 语义色：支出珊瑚红 `#EF5F4C`、收入翡翠绿 `#12B886`、正文 `#16233A`、次要文字 `#607089`、分隔线 `#D6E4F7`。

## 二、运行方式

1. 用 DevEco Studio 26 打开 `app/` 目录。
2. 等待工程同步完成；如提示 hvigor / modelVersion 不一致，按 IDE 推荐版本更新。
3. 连接 Mate 80，开启开发者模式与 USB 调试。
4. 选择 `entry` 模块，点击 Run 安装。
5. 首次进入会初始化默认分类、账户与设置；应用锁默认关闭。

## 三、已实现范围

### M1 可靠账本

- 支出、收入、转账、退款四类记录；转账不计收支，退款关联原账单。
- 现金、银行卡、微信、支付宝账户余额管理。
- 10 个默认支出分类及二级分类，收入分类；分类与账户随账本本地持久化。
- 月度分类预算、预算进度与超支提醒。
- 周期账单规则，可检查并执行到期账单，按规则+月份去重。
- 账单搜索、类型/回收站筛选、删除与恢复（软删除进回收站）；账单编辑入口列为后续项。
- 本地 JSON 备份、恢复与 CSV 导出，文件位于应用沙箱 `filesDir`。
- 应用锁 PIN，设置保存在加密数据库。
- 首页、账单、洞察、我的四页面；日报/周报/月报以本地洞察卡片呈现。

### M2 智能录入

- 一句话记账：解析金额、分类、账户、时间；必须人工确认后保存。
- 拍照记账：从相册选图，Core Vision Kit 端侧 OCR，结果可编辑确认。
- 疑似重复账单检测：金额相同、时间接近、商户或备注相同。
- 自动分类规则：常用关键词映射到默认分类，可纠正。

### M3 AI 洞察

- 本地统计生成消费解读，金额、占比、环比均由本地程序计算。
- 每条重要结论可打开“依据”，查看对应账单并跳转详情。
- 自然语言查账：预算超支、固定支出、重复账单、储蓄测算等确定性回答。
- 增强 AI 默认关闭；开启前展示逐项发送数据预览。
- 云端 AI 两种模式：在“我的 → 隐私与 AI”填 **AI 接口地址 + API Key + 模型名** 直连 OpenAI 兼容接口（如 `https://api.deepseek.com/chat/completions`，默认模型 `deepseek-chat`，请求头 `Authorization: Bearer <key>`）；API Key 留空则按网关协议调自建服务（`{instruction, localText, payload}` → `{text}`）；失败时回退本地结论并提示原因。
- AI Key 只保存在本机 S4 加密数据库的 `settings` 中，不写入备份 JSON、不上传。

### M4 鸿蒙体验

- 清新亮丽配色：蓝青主色 `#2E7CF6` + 浅蓝白底 `#F5F9FF` + 琥珀橙 `#FFAD4D` 点缀；支出珊瑚红 `#EF5F4C`、收入翡翠绿 `#12B886`。
- 品牌：有余记账（youyu），logo 为「鱼币徽章」，见 `brand/` 与 `app_icon.png`。
- 应用锁与账本加密；适配手机/平板布局。
- 服务卡片、小艺入口、深色模式与字体大小回归留待真机阶段继续完善。

## 四、关键业务规则

| 规则                            | 实现位置                                            |
| ----------------------------- | ----------------------------------------------- |
| 金额以“分”存储，避免浮点误差               | `LedgerRepository.createTxn` / `DatabaseHelper` |
| 转账不计收入/支出，只调整两个账户余额           | `LedgerRepository.applyBalance` / `summary`     |
| 退款作为独立记录，按分类冲减支出，可关联原账单自动带出分类 | `LedgerRepository.summary` / `categoryStats`    |
| 删除不物理删除，恢复时反向调整余额             | `LedgerRepository.setDeleted`                   |
| 周期账单按“规则ID + 月份”去重            | `LedgerRepository.runDueRules`                  |
| AI 不直接计算财务总数、不写账单             | `AiGateway` / `InsightService`                  |
| 云端请求默认关闭，发送前可预览               | `Index.ets` 隐私面板 / `AiGateway.buildPayload`     |
| 备份不导出应用锁 PIN 与 AI API Key     | `LedgerRepository.backupJson`                   |

## 五、目录结构

```text
app/
├── AppScope/                       应用全局配置与图标
├── entry/
│   ├── src/main/ets/
│   │   ├── entryability/           EntryAbility.ets
│   │   ├── model/                  LedgerModels.ets（实体、分类、金额格式）
│   │   ├── data/                   DatabaseHelper.ets / LedgerRepository.ets
│   │   ├── service/                SmartInput / OCR / Insight / AI / Backup
│   │   └── pages/                  Index.ets（四页面与交互面板）
│   └── src/main/resources/        页面路由、字符串、颜色、图标
├── build-profile.json5             工程级构建配置（API 26）
├── hvigorfile.ts / hvigor/         构建脚本与配置
└── oh-package.json5                依赖声明
```

## 六、真机验证清单

- [x] DevEco Studio 26 / hvigor 6.26.22 执行 `assembleHap`：**BUILD SUCCESSFUL**（仅剩 WARN：PhotoViewPicker 弃用、未配置签名故产出 unsigned HAP）。
- [ ] 配置签名后在 Mate 80 真机运行通过。
- [ ] 冷启动后默认分类与账户生成，退出重进数据不丢失。
- [ ] 记一笔支出，账户余额与本月支出同步变化。
- [ ] 转账后总收入/支出不变，两个账户余额一减一增。
- [ ] 退款后分类净支出下降，退款账单可关联原账单。
- [ ] 删除账单进入回收站，恢复后余额与统计回到原值。
- [ ] 预算设置后首页进度正确，超过 80% 出现提醒。
- [ ] 周期账单同一月份只生成一笔。
- [ ] 一句话记账能解析“午餐 35 元，微信支付”，且保存前可修改。
- [ ] 相册选小票后 OCR 输出文字，结果可编辑、经人工确认后入账（不展示置信度）。
- [ ] 洞察结论可打开依据并跳转账单详情。
- [ ] 关闭增强 AI 时无任何网络请求；开启前能看到发送内容预览。
- [ ] 本地备份后清空数据，再从备份恢复，账单与余额一致。
- [ ] CSV 导出内容可被 Excel 打开且金额正确。
- [ ] 设置 PIN 后冷启动需要解锁。
- [ ] Mate 80 深色模式、大字体、后台恢复后页面不异常。

## 七、明确未做

- 不读取支付短信或其他 App 通知。
- 不做登录、家庭共享、多设备云同步、专业复式记账。
- 不内置任何大模型密钥：Key 由用户在“我的 → 隐私与 AI”自行填入，或走自建网关；云端分析只做可选润色。
- 账单文件导入（微信/支付宝/银行卡导出文件）留到 M5。
- 服务卡片、小艺入口、完整深色模式回归留到 M4 真机阶段。
