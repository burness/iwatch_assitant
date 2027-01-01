# 真机验证记录

## 目标设备（用户确认）

| 设备 | 系统 | 备注 |
|---|---|---|
| iPhone 18 Pro | iOS 27.3 | 已开启 Apple 智能；Xcode 已识别，开发者模式已开启 |
| Apple Watch Series 12 | watchOS 27.3.1 | 已与 Device Hub 配对，已安装腕录 Watch App |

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

### Apple Watch 已完成配对与安装

- 通过 Device Hub → **Pair Nearby Device…**，从手表主动发起与
  `babelucas的Mac Mini` 的点按配对；配对成功。
- watchOS 版本：**27.3.1**；watchOS 27 的流程需要在手表的
  **设置 → 隐私与安全性 → 开发者模式 → Pair with …** 中点 Mac 名称。
- Xcode 已识别手表，并把 Scheme 切到 `WristNoteWatch`、Destination
  选到 Apple Watch Series 12。
- 已完成 OS library symbols 的复制与提取，Xcode 安装成功。
  `xcrun devicectl device info apps` 对 Apple Watch 返回：

```text
com.burness.wristnote.watchkitapp   0.1.0   1
```

  手表上也能看到 `WristNoteWatchWidget.appex` 运行中的进程。

### 现在的阻塞：桌面和手表都锁定了

- 安装后期 macOS 锁屏，Cua 返回 `SESSION_LOCKED`，按规则停止桌面操作。
- 用 `xcrun devicectl device process launch` 启动手表 App 被拒绝：

```text
The request was denied ... Unable to launch ... because the device was not,
or could not be, unlocked
```

需要用户解锁 Mac，并在手腕上解锁 Apple Watch（并保持亮屏）。

### 配对前遇到的旧问题（已过去）

- `xcrun xctrace list devices` 和 `xcodebuild -showdestinations -scheme WristNoteWatch`
  都只看到 iPhone，没有 Apple Watch。
- Xcode 控制台输出：`WCSession counterpart app not installed`，表示手表端 App
  还没有安装。

另外：

- `xcrun devicectl device capture screenshot` 目前得到黑屏图，像是 iPhone
  处于锁屏/息屏状态；做 iPhone 界面真机检查时需要解锁并保持亮屏。
- `xcodebuild` CLI 仍报 `No Accounts`，但 Xcode GUI 已成功签名并安装
  iPhone App。当前用 Xcode GUI 运行即可；CLI 签名环境问题后续排查。

## M0 真机验收清单

- [x] iPhone 18 Pro：Xcode 成功签名并安装 WristNote
- [ ] 在 iPhone 上授权本机 AI 摘要，确认 Foundation Models 可用
- [x] Apple Watch 出现在 Xcode，并安装 WristNote Watch App
- [ ] 解锁 Mac 与 Apple Watch，启动 Watch App 并完成首次麦克风授权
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

## 2027-01-01：同步与 Apple 智能可用性结论

- WatchConnectivity 在重新配对、两端重装后仍出现 iPhone 端
  `isWatchAppInstalled=false`：
  `WCSession counterpart app not installed`。不能把这个标志当成唯一的
  安装事实，也不能只依赖 `transferFile` 的排队成功。
- Watch 端尝试 `NWConnection` 时一直 `.waiting`，错误 50 `Network is down`。
  原因是 Apple TN3135 明确禁止普通 watchOS App 使用
  `NWConnection`/Stream 等低层网络；改用 **URLSession HTTP** 后才成功。
- 成功例：09:58 的 89,547 字节 m4a 从 Watch 上传到 iPhone
  （`3B3946F4-09AC-4C0A-9E92-434BF4BAAD3B`），
  iPhone 的 `Recordings/.../audio.m4a` 已生成，Watch pending 清零。
- 该 HTTP 恢复路径要求 iPhone 暂时关闭蓝牙让 Watch 走 Wi‑Fi；
  蓝牙开着时同一 URLSession 请求超时。界面已写清此前提。
- 系统「Apple 智能与 Siri」页面显示 Apple 智能已开启，并有「千问」扩展；
  但 `SystemLanguageModel.default.availability` 仍为
  `.unavailable(.deviceNotEligible)`。这不等价于“硬件不支持 Apple 智能”：
  Apple 文档说明地区、语言、存储空间也会影响 availability。
- 之后重新开发的设计见 [architecture-v2.md](architecture-v2.md)。
