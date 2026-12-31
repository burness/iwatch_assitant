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

## 当前阻塞

2026-12-31 尝试真机签名构建时，Xcode 报：

```text
No Accounts: Add a new account in Accounts settings.
No profiles for 'com.burness.wristnote' were found
No profiles for 'com.burness.wristnote.watchkitapp' were found
No profiles for 'com.burness.wristnote.watchkitapp.wristnotewidget' were found
```

`security find-identity -v -p codesigning` 也没有可用身份。  
因此现在可以完成模拟器与未签名 archive 验证，但**还不能安装到真机**。

### 需要用户完成

1. 打开 Xcode → Settings → Accounts，登录 Apple ID。
2. 确认团队 `Q5R9NVUS69` 可用（该 Team ID 来自本机已有的
   `com.babelucas.healthbriefing` provisioning profile）。
3. 如团队不同，告诉我正确的 Team ID；我会替换 `project.yml` 中的
   `DEVELOPMENT_TEAM`。

登录后我可以执行：

```bash
xcodebuild -project WristNote.xcodeproj -scheme WristNote \
  -destination 'platform=iOS,id=<iPhone 的 devicectl 标识>' \
  -allowProvisioningUpdates build
```

## M0 真机验收清单

- [ ] 在 iPhone 上授权本机 AI 摘要，确认 Foundation Models 可用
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
