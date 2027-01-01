# 腕录 v2：录音、同步与整理的边界重构

> 这份文档不是继续给当前状态机打补丁，而是按已经验证的事实重新划分职责。
> 目标：一条录音从录下到能听、能看、能重试，每一步都有独立状态和失败原因。
>
> 2027-01-01 补充：摘要提供方已按用户要求改为 **DeepSeek API**。
> Apple Foundation Models 的可用性结论保留为背景；第 6 节下方的 DeepSeek
> 约束是当前实现边界。

## 0. 已经验证的事实

| 事实 | 证据 | 设计含义 |
|---|---|---|
| WCSession 的安装登记可能和系统安装状态不一致 | Watch App 已安装，iPhone Watch App 列表也显示已安装，但 `isWatchAppInstalled=false`，`transferFile` 报“尚未安装配对设备版 App”；重新配对没有解决 | 不能用 `isWatchAppInstalled` 作为能不能收文件的唯一判断；以“文件+导入确认”为准 |
| watchOS 阻止普通 App 的低层网络 | `NWConnection` 一直 `.waiting`、`ENETDOWN`；Apple TN3135 明说普通 App 的 NWConnection 会被阻止 | Watch 端不再使用 `NWConnection`、原生 TCP 或 Stream |
| Watch 用 URLSession 上传 HTTP 成功 | 89,547 字节录音从 Watch 上传到 iPhone，导入后 pending 清零；iPhone 列表出现录音 | Watch 的数据通道用 URLSession；iPhone 端可继续使用 NWListener 做 HTTP 服务 |
| iPhone 蓝牙开着时，Watch 的 URLSession 会超时；蓝牙关闭后成功 | 同一个 IP:端口、同一个版本，仅蓝牙状态不同 | “Wi‑Fi 直传”必须是用户主动进入的恢复流程，并明确说明需要暂时关闭 iPhone 蓝牙 |
| 系统 Apple 智能已开启不等于 FoundationModels 可用 | iPhone「Apple 智能与 Siri」页有「关闭 Apple 智能」和「千问」扩展，但 `SystemLanguageModel.default.availability == .unavailable(.deviceNotEligible)` | 不能把 `deviceNotEligible` 文案写成“这台 iPhone 不支持 Apple 智能” |
| 当前录音详情没有播放器 | `RecordingDetailView` 只展示文本 | 播放是独立的基础能力，不应依赖摘要是否成功 |

参考：

- [TN3135: Low-level networking on watchOS](https://developer.apple.com/documentation/technotes/tn3135-low-level-networking-on-watchos)
- [Detecting available Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)
- [Apple 官方：如何在中国获取 Apple 智能](https://support.apple.com/zh-cn/127035)

## 1. 设计原则

1. **文件先落地，再讨论同步和整理。** 录音写入后不能因为传输状态、模型状态而丢失。
2. **只有导入成功才确认。** Watch 只有在收到“iPhone 已原子写入”的确认后才移除待传文件；超时、断线、HTTP 非 200 都保留文件。
3. **幂等。** `recordingID` 是唯一幂等键。重复上传已有 ID 返回成功，不产生第二条记录。
4. **每个阶段独立成功/失败。** 音频、转写、摘要分开表示；摘要失败不应让“已经可以听、可以看原文”的录音显示成全部失败。
5. **不猜测能力。** 能力状态以系统 API 的实际返回为准；UI 文案要区分“未开启”“准备中”“接口未开放资格”，不能把技术枚举直接翻译成硬件结论。
6. **传输可替换。** 录音存储和 UI 不得知道文件是通过 WCSession 还是 URLSession 来的。
7. **本地优先，明确披露。** 原始音频不离开两台设备；用户配置 DeepSeek API Key 后，摘要会把**转写文字**（不是音频）通过 HTTPS 发给 DeepSeek。API Key 存本机钥匙串，不写进日志或仓库。

## 2. 数据模型

当前 `RecordingState` 把转写中、摘要中、失败混成一个枚举。v2 改为分开的状态：

```swift
struct Recording {
    var id: UUID
    var createdAt: Date
    var duration: TimeInterval
    var audio: AudioAsset?                 // 文件存在与否、字节数、是否可播放
    var transcript: TranscriptState        // none / processing / ready([TranscriptSegment]) / failed(ProcessingFailure)
    var summary: SummaryState              // none / processing / ready(RecordingSummary) / unavailable(ProcessingFailure)
}
```

`ProcessingFailure` 至少区分：

- `transcriptionFailed`
- `summaryModelUnavailable(reason)`（`notEnabled` / `modelNotReady` / `notEligible`）
- `summaryUnsupportedLanguage`
- `summaryFailed`

规则：

- 转写完成就把转写落盘并展示，不等待摘要；
- 摘要是独立阶段，失败只把 `summary` 置为失败/不可用；
- 摘要失败时音频和转写仍然可用，仍能播放、复制；
- 重试只重试失败的阶段，不重复转写已经成功的文本；
- 旧数据迁移时把旧的 `failed` 文案保存为 `summary` 的失败原因；ID、创建时间、音频文件都不变。

## 3. 录音进入 iPhone：唯一入口

```swift
struct IncomingRecording {
    let recordingID: UUID
    let startedAt: Date
    let duration: TimeInterval
    let temporaryAudioURL: URL
}
```

`RecordingImporter.import(_:)` 必须是同步、原子、幂等：

1. 如果 `recordingID` 已存在，校验后返回 `.alreadyImported`；
2. 否则把临时文件复制到 `Recordings/<uuid>/audio.m4a`，再写 `metadata.json`；
3. 写完后才返回成功；
4. 只有成功结果可以让 Watch 删除待传文件。

WCSession 和 HTTP 两条路都调用同一个 importer；不各写一套导入逻辑。

## 4. Watch 同步：传输层与状态

### 4.1 分层

```text
WatchRecordingController
        │  只负责 UI + 录音
        ▼
RecordingSyncCoordinator
  ├── WatchConnectivityTransport   （首选，尽力而为）
  └── WatchHTTPTransport            （用户主动的恢复路径）
        │
        ▼
PendingRecordingStore             （唯一待传真相）
```

`PendingRecordingStore` 保存：ID、开始时间、duration、音频路径、传输状态、最近一次失败原因。App 重启后恢复，不依赖内存。

单条记录的状态：

```text
pending
  → attempting(transport)
    → awaitingAck
      → delivered（iPhone 确认）
    → failed(retriable)        // 超时、连接断开
    → blocked(manualAction)    // 需要用户：同一 Wi‑Fi + 关闭蓝牙 + 打开 iPhone 接收
```

传输层接口建议：

```swift
protocol RecordingTransport {
    var kind: TransportKind { get }
    func send(_ file: PendingFile) async -> TransportResult
}
```

`TransportResult` 只有 `delivered`, `retryLater(reason)`, `blocked(reason)`。不要让 UI 解析系统错误字符串。

### 4.2 WCSession（首选）

- 继续尝试 `transferFile`，但一定给每条记录一个**超时**；超时进入 `failed(retriable)`，不能无限“正在传”。
- 不把 `isWatchAppInstalled` 当成阻断条件。iPhone 端 `false`、Watch 端 `true` 时，仍然尝试文件传输，并从实际结果更新状态。
- iPhone 收到文件并成功导入后才通过明确确认回传；Watch 收到确认才删 `PendingRecordings`。
- 文件与确认都以 `recordingID` 对齐；保留幂等。

### 4.3 HTTP 恢复路径（Wi‑Fi 直传）

确认适用条件后，给用户一个明确的“Wi‑Fi 直传”按钮：

1. iPhone 打开设置里的「开始等待手表直传」，保持页面在前台；
2. iPhone 暂时关闭 **设置 → 蓝牙**（不是控制中心的断开），让 Watch 走 Wi‑Fi；
3. Watch 点「Wi‑Fi 直传」。

实现约束：

- **Watch 端只使用 URLSession HTTP**。禁止 `NWConnection`/裸 TCP。
- iPhone 端用 `NWListener` 接收 HTTP；收到请求写临时文件，调用同一个 `RecordingImporter`，导入成功后返回 `200`。
- iPhone 用随机端口并通过 Bonjour 服务名公布 `IPv4-port`；Watch 用 `URLSession` 上传。
- 上传路径：`POST /recording/<uuid>?startedAt=<unix>&duration=<sec>`，`Content-Length` 必须校验，最大 200 MB。
- 需要在 Watch 的 Info.plist 配置 `NSAllowsLocalNetworking`。
- 发现服务当前用 NWBrowser；这部分封装在独立 `ServiceDiscovery` 里。TN3135 也把 NWBrowser 列为低层网络，因此后续必须持续验证升级后的行为；如果不可用，退路是让用户输入 iPhone 显示的 IP:端口。
- HTTP 失败、超时、非 200 全部保留待传文件；不得误删。

**它不是透明 fallback，也不该伪装成透明 fallback。** 需要关闭蓝牙是 watchOS 现实约束；UI 必须说人话：为什么关闭蓝牙、什么时候可以打开。

### 4.4 后续可选的可靠回退

如果“必须关蓝牙”对日常使用不可接受，v2 还应评估一个不依赖同网段的通道，例如 iCloud/CloudKit 私有数据库或端到端加密的 CloudKit 文件。该选项改变“原始音频不离开设备”的承诺，必须先单独做决定；不要偷偷上线。

## 5. iPhone 播放

- 用 `AVAudioPlayer` 封装 `RecordingAudioPlayer`；它只依赖音频文件 URL。
- 详情页显示：播放/暂停按钮、当前时间、进度条、总时长。
- 只在音频文件存在时显示；没有音频时显示清晰原因（已按保留策略删除/尚未收到）。
- 暂停保留进度；(n+1) 次播放可以从 0 开始；离开详情页停止并释放。
- 播放失败显示具体原因；不因摘要失败而隐藏播放器。
- 后续可加 0.5×/1×/1.5×、拖动进度、后台继续播放；先不做复杂功能。

## 6. AI 能力与整理流程

### 6.1 能力应该被描述，而不是被断言

`AIStatus` 建议包含：

```swift
struct AIStatus {
    var availability: Availability   // available / notEnabled / modelNotReady / notEligible
    var currentLocale: Locale
    var supportedLanguages: Set<Locale.Language>
    var lastCheckedAt: Date
}
```

原文案“**这台 iPhone 不支持本机 Apple 智能模型**”是错误的。`deviceNotEligible` 的官方说明同时提到语言、地区、存储等资格会影响 availability。实际设备上：

- 系统「Apple 智能与 Siri」页显示 Apple 智能已开启（有「关闭 Apple 智能」和「千问」扩展）；
- FoundationModels 仍返回 `.unavailable(.deviceNotEligible)`。

因此 v2 的文案和排查路径应该是：

- “苹果系统未向此 App 开放本机 Foundation Models 接口。可能受地区、系统语言或存储空间限制。请先在设置检查 Apple 智能；如果已开启，浏览转写仍可使用。”
- 不写“这台 iPhone 不支持 Apple 智能”，也不写“硬件不支持”。
- 设置里显示诊断：availability 枚举、当前语言/地区、可用存储空间、策略说明，以及“重新检查”。

### 6.2 转写/摘要状态独立

- 转写成功 → 立即展示原文；摘要失败只影响摘要区域。
- 摘要不可用时默认给出确定性摘要（例如首句/关键句抽取）要小心不要伪装成 AI 摘要；可作为后续功能，并明确标记“非 AI”。
- 摘要当前使用 DeepSeek API；不要在用户不知情时把转写发给其他第三方服务。

### 6.4 DeepSeek 摘要

- 配置：`设置 → AI 整理 · DeepSeek` 中填 API Key；模型可选 `deepseek-flash`（默认）或 `deepseek-v4-pro`。
- 请求：`POST https://api.deepseek.com/chat/completions`，Bearer API Key；`response_format` 为
  `json_object`，关闭 thinking 模式。
- 只发送带时间戳的转写文字与时长；原始音频不上传。
- Key 只存本机钥匙串（`com.burness.wristnote.deepseek`），不写 UserDefaults、不进 Git。
- 转写超过约 12,000 字时按时间顺序分块摘要，再调用一次合并摘要。
- 错误区分：未设置 Key、401 Key 无效、402 余额不足、429 限流、网络/超时、响应截断、JSON 解析失败。
- 旧 FoundationModels 代码只保留作诊断/未来本地回退，默认摘要提供方是 DeepSeek。

### 6.3 推荐的整理流程

```text
audio imported
   → transcription (SpeechAnalyzer)
       success → transcript saved
       failure → transcript failed; keep audio for retry
   → summary (DeepSeek, with configured API key)
       missing key / HTTP error → summary.failed(reason)
       success → summary.ready
```

重试按钮只对可重试的状态出现；`deviceNotEligible` 不应让用户无限点重试，应给出“查看可用性原因 / 仍然查看转写 / 重新检查”。

## 7. 可观测性与诊断

- 每次同步状态变化一行结构化日志：`recordingID, transport, state, elapsed, error`。
- 设置页增加“诊断”入口：
  - WCSession activation/paired/reachable/watchAppInstalled（仅诊断，不做唯一门槛）；
  - 待传数量、正在尝试的 transport、最后确认时间；
  - AI availability + Locale + 容量；
  - 最近 20 条错误。
- 界面永远不留“正在传…”但没有超时和下一步的灰状态。

## 8. 目录建议

```text
Packages/WristNoteCore   纯模型、协议、状态机、无 FoundationModels/Network
App/
  Storage/               RecordingStore, RecordingImporter
  Processing/            TranscriptionPipeline, SummaryPipeline, AIStatus
  Sync/                  HTTP receiver, sync coordinator 的 iPhone 侧
  Playback/              RecordingAudioPlayer
WatchApp/
  Capture/               录音、权限
  Pending/               PendingRecordingStore
  Sync/                  Coordinator、WCSessionTransport、HTTPTransport、Discovery
```

`AppModel` 只负责装配；禁止把网络、持久化、AI、视图状态都继续塞进一个类。

## 9. 迁移顺序（重新开发的切片）

1. 先落产品可感知的修复：详情页播放器；修正 AI 不可用文案。
2. 把 `RecordingState` 拆成 transcript / summary 两个子状态，迁移旧 JSON。
3. 抽 `RecordingImporter` 与 `RecordingStore`；WCSession 与 HTTP 共用。
4. 抽 Watch `RecordingSyncCoordinator` + `PendingRecordingStore`；给每次尝试加超时、显式状态。
5. 把 HTTP 接收器从 `PhoneLocalSyncServer` 的体验整理成向导式「Wi‑Fi 直传」，并且只依赖 URLSession 上传。
6. 重新跑真机验收：WCSession 正常路径、Wi‑Fi+蓝牙关的恢复路径、失败重试、重启恢复、播放、无 AI 权限时的原文可读。

## 10. 验收标准（v2）

- [ ] Watch 录音后 3 分钟内，如果 WCSession 正常，iPhone 可收到；
- [ ] WCSession 失败不丢文件；UI 明确显示失败原因；
- [ ] Wi‑Fi 直传：关闭 iPhone 蓝牙并同 Wi‑Fi 后，上传 1 条 90 秒录音成功；
- [ ] 重复导入不会产生第二条记录；
- [ ] 上传失败/超时后 Watch 仍有待传文件，可重试；
- [ ] iPhone 列表上可以播放、暂停、看到进度和时长；
- [ ] 摘要不可用时转写可读、音频可播，文案不错误断言“iPhone 不支持 Apple 智能”；
- [ ] FoundationModels availability 诊断可显示枚举与 locale；
- [ ] 删除记录会停止播放并清理音频、转写、摘要。
