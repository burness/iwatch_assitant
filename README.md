# 腕录 · WristNote

> Apple Watch 负责录，iPhone 负责懂。  
> **抬腕就录，会后只看重点。**

一个面向 Apple Watch 的个人 AI 录音助理：在手腕上一键开始录音，在 iPhone 伴侣 App 上查看带时间戳的转写、摘要、决定和下一步。

## 产品文档

- [产品设计文档 v0.1](./apple-watch-ai-product-design-v0.1.md) — 定义、范围、体验、技术方案、指标与风险
- [方向思考与自填问卷](./apple-watch-ai-directions-and-survey.md) — 最初的方向选择、问卷与平台约束
- [交互问卷](./apple-watch-ai-survey.html) — 可在浏览器中打开的本地问卷页面

问卷原始回答不提交到这个公开仓库；产品设计文档中只保留结论与依据摘要。

## 当前界面

| 引导 | 记录列表 |
|---|---|
| ![腕录引导页](docs/screenshots/ios-onboarding.png) | ![腕录 iPhone 记录列表](docs/screenshots/ios-library.png) |

| 整理结果 | 设置 |
|---|---|
| ![腕录 iPhone 整理结果](docs/screenshots/ios-summary.png) | ![腕录设置页](docs/screenshots/ios-settings.png) |

截图由模拟器 + `-demo` 调试样本数据生成，用于检查界面与信息层级，不代表真机上的真实 AI 输出。

## 当前状态

- **工程脚手架**：已完成
  - 可构建的 iOS App、watchOS App、`WristNoteCore` Swift Package
  - 模型、摘要 JSON 解析、格式化与提示词的单元测试
- **P0 主链路（代码与模拟器 UI 已完成；真机验收中）**：
  - Watch 录音 → 本地待同步 → WatchConnectivity → iPhone 收件箱
  - iPhone 本地转写（SpeechAnalyzer）→ DeepSeek API 摘要（需在设置中配置 API Key）
  - 列表 / 详情 / 原文时间戳 / 重试 / 待办勾选 / 重命名 / 删除
  - 首次引导与录音同意提示、设置页、清空全部
  - 原始音频默认 30 天自动删除（可改 7 / 30 / 90 天或永不），转写与摘要保留到手动删除
  - Watch 表盘 complication / Smart Stack：点按直接开始录音
- **备用 Wi‑Fi 直传（已在真机验证）**：
  - 不依赖 WatchConnectivity 的局域网直传，用于系统通道异常时把待传录音送到 iPhone
  - iPhone：设置 → 备用：同一 Wi‑Fi 直传 → 开始等待手表直传
  - Apple Watch：腕录 → Wi‑Fi 直传（双方需连接同一个 Wi‑Fi）
  - 需先在 iPhone 设置里暂时关闭蓝牙，让 Watch 使用 Wi‑Fi；传输完成后再打开蓝牙
- **M0 / 技术验证**：代码通过，待真机验收
  - [ ] 验证 Apple Watch 录音与后台音频
  - [ ] 验证 WatchConnectivity 传到 iPhone
  - [x] 中文转写（macOS SpeechAnalyzer 冒烟通过；iPhone 集成测试因模拟器缺语言资产而 skip）
  - [ ] 配置 DeepSeek API Key 后，验证短/长转写的结构化摘要与重试
- **M1 / 最小闭环**：代码完成（见上）
- **M2 / TestFlight**：未开始
- **M3 / App Store**：未开始

## 仓库结构

```text
.
├── App/                                  # iPhone 伴侣 App
├── WatchApp/                             # Apple Watch 录音 App
├── WatchWidget/                          # 表盘 complication / Smart Stack
├── Packages/WristNoteCore/               # 模型、解析、提示词、分块与测试
├── Tests/WristNoteTests/                 # iPhone 集成 / 存储测试
├── apple-watch-ai-product-design-v0.1.md
├── apple-watch-ai-directions-and-survey.md
├── apple-watch-ai-survey.html
├── project.yml                           # XcodeGen 工程源
├── Makefile
└── README.md
```

## 开发约定

- 目标平台：iOS 27 / watchOS 27（iPhone 伴侣 App + Apple Watch App）。
- 每次改动都提交并推送到 `git@github.com:burness/iwatch_assitant.git`。
- 提交前至少保证：Swift 源码语法正确、项目能构建、相关测试通过。
- 隐私边界：原始音频不离开 Apple Watch 与 iPhone；摘要会把转写文字发送到用户配置的 DeepSeek API。API Key 保存在本机钥匙串；不登录、不主动提醒、不接入第三方分析 SDK。
- 先做技术验证（真实会议录音、后台续航、转写质量），再做界面。

## 开发环境

- macOS + Xcode 27
- Swift / SwiftUI
- XcodeGen（`brew install xcodegen`）
- 目标设备：**iPhone 18 Pro（iOS 27.3，已开启 Apple 智能）**、**Apple Watch Series 12（watchOS 27.3.1）**
- 两侧的 WristNote 都已安装到真机；当前只需解锁 Mac 与手表，启动手表 App
  完成首次授权，详见 [真机验证记录](docs/device-validation.md)

## 开发命令

```bash
make project      # 从 project.yml 生成 WristNote.xcodeproj
make test         # 运行 WristNoteCore 单元测试
make test-ios     # 运行 iPhone 集成测试
make build-ios    # 构建 iPhone 模拟器版本
make build-watch  # 构建 watchOS 通用设备版本
make archive      # 生成未签名的 Release archive（App Store 打包验证）
make check        # test + test-ios + build-ios + build-watch
```

`project.yml` 是工程配置的源文件；修改后重新运行 `make project`，并提交生成后的 Xcode 工程。

当前 Release archive（未签名）已通过，watch App 与 Widget 都以 `PlugIns/` 形式嵌入。

## 备用 Wi‑Fi 直传

当 WatchConnectivity 的安装状态或传输队列异常时：

1. 在 iPhone 的腕录里打开 **设置 → 备用：同一 Wi‑Fi 直传 → 开始等待手表直传**，并保持该页面打开。
2. 在 iPhone **设置 → 蓝牙** 里暂时关闭蓝牙（要从设置里关闭；控制中心里断开不算），让 Watch 使用 Wi‑Fi。传输完成后再打开蓝牙。
3. 在 Apple Watch 的腕录里点 **Wi‑Fi 直传**。
4. 首次使用时允许腕录访问本地网络。两侧必须连接同一个 Wi‑Fi（不需要外网）。

手机通过 `_wristnote._tcp` Bonjour 服务公布 IP 和端口；Watch 用 **URLSession 通过 HTTP** 上传，iPhone 导入成功后才回 200 并删除手表的待传文件。Watch 端不能用 `NWConnection`：watchOS 会阻止普通 App 的低层网络访问，连接只会停在 `.waiting` 并返回 `ENETDOWN`（见 Apple TN3135）。只使用本地网络，不经过服务器。

> 当前机器的 iOS 模拟器没有中文 SpeechAnalyzer 语音资产，因此
> `TranscriptionServiceTests` 会在找不到 `zh-CN` 资产时跳过；同一套
> SpeechAnalyzer 代码已在 macOS 上用合成中文会议音频冒烟通过。
> 真机验证仍需在 `M0` 完成。
