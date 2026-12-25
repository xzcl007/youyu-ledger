# 有余记账（youyu）· 鸿蒙 AI 记账 App

<p align="center">
  <img src="brand/logo-512.png" width="132" alt="有余记账 logo" />
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2E7CF6" alt="MIT License" /></a>
</p>

面向华为 Mate 80 的 HarmonyOS 原生记账应用：本地优先、手动 / 一句话 / 小票 OCR 录入、转账退款、周期账单、预算、统计洞察，可选云端 AI 润色（用户自填 Key，发送前预览）。

- 品牌：**有余记账**，取「年年有余」；logo 为「鱼币徽章 · 浅底蓝鱼」
- 技术栈：ArkTS + ArkUI（Stage 模型）、ArkData `relationalStore`（S4 加密 RDB）、Core Vision Kit OCR、`@kit.NetworkKit` HTTP
- 构建基线：DevEco Studio 26 / API 26.0.0 / hvigor 6.26.22
- 包名：`com.youyu.ledger`

## 目录结构

| 路径 | 说明 |
|---|---|
| `app/` | HarmonyOS 工程（核心源码在 `app/entry/src/main/ets/`） |
| `app/README.md` | 工程说明：功能、架构、边界、编译方式 |
| `brand/` | 品牌资产：`logo.svg`、`logo-*.png`、`make_logo.py`、商店图标 `store/icon-1024.png`、历史版本 `alternates/` |
| `m0/` | M0 可点击原型：`index.html` + `prototype.md`（需求与决策记录） |

## 快速开始

1. 用 DevEco Studio 26 打开 `app/` 目录，等待同步完成。
2. 模拟器可直接安装未签名 HAP；真机需在 `File > Project Structure > Project > Signing Configs` 勾选自动签名（需登录华为开发者账号并保持手机连接）。
3. 命令行编译：

```bash
# 把尖括号部分换成本机 DevEco Studio 安装目录
cd app
export DEVECO_SDK_HOME="<DevEco Studio 安装目录>/sdk"
"<DevEco Studio 安装目录>/tools/hvigor/bin/hvigorw" --mode module \
  -p module=entry@default -p product=default assembleHap --no-daemon
```

## 数据与隐私

- 账本只存在设备本机：S4 加密 RDB `youyu_ledger.db`，开发者无服务器、不收集数据。
- 云端 AI 默认关闭，Key 仅存本机加密数据库且不进入备份；未配置时全部功能走本地。
- 本仓库不包含任何签名材料（`.sign/`、证书、`.p12` 等均已忽略）。

## 文档

- 工程说明：`app/README.md`
- 原型与决策：`m0/prototype.md`

> 上架清单等本地运营文档不入库（见 `.gitignore`）。

## 许可证

本项目基于 [MIT License](LICENSE) 开源，Copyright © 2026 xzcl007。
