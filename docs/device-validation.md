# 真机验证记录

## 目标设备（用户确认）

| 设备 | 系统 | 备注 |
|---|---|---|
| iPhone 18 Pro | iOS 27.3 | 已开启 Apple 智能；Xcode 已识别，开发者模式已开启 |
| Apple Watch Series 12 | 待确认 | 用户确认型号；watchOS 版本待确认 |

已验证的 iPhone 连接信息（`xcrun devicectl device info details`）：

- 型号：iPhone 19,2（iPhone 18 Pro）
- OS 版本：27.3（Build 24C5058a）
- Developer Mode：Enabled
- 连接：localNetwork，已配对

## 当前进度（2026-12-31）

用户登录 Xcode 后，Xcode 已自动创建以下 provisioning profile：

- `com.burness.wristnote`
- `com.burness.wristnote.watchkitapp`
- `com.burness.wristnote.watchkitapp.wristnotewidget`

Team 为 `Q5R9NVUS69`。Xcode 窗口显示 WristNote 正在 iPhone 上运行；
`xcrun devicectl device info apps` 也确认：

```text
com.burness.wristnote   0.1.0   1
```

`devicectl` 也列出了正在运行的 `WristNote` 进程。**iPhone 侧首次真机安装已成功。**

### 现在的阻塞：Apple Watch 还没有出现在 Xcode 中

- `xcrun xctrace list devices` 和 `xcodebuild -showdestinations -scheme WristNoteWatch`
  都只看到 iPhone，没有 Apple Watch。
- Xcode 控制台输出：`WCSession counterpart app not installed`，表示手表端 App
  还没有安装。
- 需要用户：在 Apple Watch 上打开 **设置 → 隐私与安全性 → 开发者模式**，
  开启并重启；确保手表在充电、靠近 iPhone、已解锁。然后确认 watchOS 版本。
- 还要确认 iPhone 的 Watch App 中「腕录」已打开「在 Apple Watch 上显示 App」。

另外：

- `xcrun devicectl device capture screenshot` 目前得到黑屏图，像是 iPhone
  处于锁屏/息屏状态；做 iPhone 界面真机检查时需要解锁并保持亮屏。
- `xcodebuild` CLI 仍报 `No Accounts`，但 Xcode GUI 已成功签名并安装
  iPhone App。当前用 Xcode GUI 运行即可；CLI 签名环境问题后续排查。

## M0 真机验收清单

- [x] iPhone 18 Pro：Xcode 成功签名并安装 WristNote
- [ ] 在 iPhone 上授权本机 AI 摘要，确认 Foundation Models 可用
- [ ] Apple Watch 出现在 Xcode，并安装 WristNote Watch App
- [ ] 在 Apple Watch 上首次授权麦克风
- [ ] 从表盘 complication 点按，直接进入录音状态
- [ ] 真实会议录音 30–45 分钟
- [ ] 放下手腕、屏幕熄灭后继续录音
- [ ] 记录电量消耗与是否出现中断
- [ ] iPhone 不在身边时可录音，回到范围后自动传输
- [ ] 在 iPhone 上看完整转写、要点、决定、下一步
- [ ] 点击要点的时间戳，能回到对应原文
- [ ] 删除记录后，手表与 iPhone 上的待同步文件都被清理

## 模拟器 / 构建验证（已通过）

- `swift test`：14 个 `WristNoteCore` 测试通过
- iOS 单元测试：4 个存储测试通过，1 个语音集成测试因模拟器无中文
  SpeechAnalyzer 资产而 skip
- iOS Simulator build：通过
- watchOS 通用设备 build：通过
- 未签名 Release archive：通过
- macOS SpeechAnalyzer：合成中文会议音频转写成功
- watch App 与 Widget 嵌入 iPhone App 的 `PlugIns/` 已检查
