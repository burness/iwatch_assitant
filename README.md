# 腕录 · WristNote

> Apple Watch 负责录，iPhone 负责懂。  
> **抬腕就录，会后只看重点。**

一个面向 Apple Watch 的个人 AI 录音助理：在手腕上一键开始录音，在 iPhone 伴侣 App 上查看带时间戳的转写、摘要、决定和下一步。

## 产品文档

- [产品设计文档 v0.1](./apple-watch-ai-product-design-v0.1.md) — 定义、范围、体验、技术方案、指标与风险
- [方向思考与自填问卷](./apple-watch-ai-directions-and-survey.md) — 最初的方向选择、问卷与平台约束
- [交互问卷](./apple-watch-ai-survey.html) — 可在浏览器中打开的本地问卷页面

问卷原始回答不提交到这个公开仓库；产品设计文档中只保留结论与依据摘要。

## 当前状态

- **M0 / 技术验证**：进行中
  - [ ] 验证 Apple Watch 录音与后台音频
  - [ ] 验证 WatchConnectivity 传到 iPhone
  - [ ] 验证中文转写与结构化摘要
- **M1 / 最小闭环**：未开始
- **M2 / TestFlight**：未开始
- **M3 / App Store**：未开始

## 仓库结构

```text
.
├── apple-watch-ai-product-design-v0.1.md
├── apple-watch-ai-directions-and-survey.md
├── apple-watch-ai-survey.html
└── README.md
```

## 开发约定

- 目标平台：iOS 27 / watchOS 27（iPhone 伴侣 App + Apple Watch App）。
- 每次改动都提交并推送到 `git@github.com:burness/iwatch_assitant.git`。
- 提交前至少保证：Swift 源码语法正确、项目能构建、相关测试通过。
- 默认隐私边界：原始音频不离开 Apple Watch 与 iPhone；不登录、不主动提醒、不接入第三方分析 SDK。
- 先做技术验证（真实会议录音、后台续航、转写质量），再做界面。

## 开发环境

- macOS + Xcode 27
- Swift / SwiftUI
- 目标设备信息待确认；先以 watchOS 27 / iOS 27 模拟器与可用的真机进行验证

构建和运行方式会在 Xcode 工程加入后补充。
