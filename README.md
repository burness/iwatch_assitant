# 腕录 · WristNote

> Apple Watch 负责录，iPhone 负责懂。
> **抬腕就录，会后只看重点。**

一个面向 Apple Watch 的个人 AI 录音助理：在手腕上一键开始录音，在 iPhone 伴侣 App 上查看带时间戳的转写、摘要、决定和下一步。

## 产品文档

- [产品设计文档 v0.1](./apple-watch-ai-product-design-v0.1.md)
- [方向思考与自填问卷](./apple-watch-ai-directions-and-survey.md)
- [交互问卷](./apple-watch-ai-survey.html)

> 这些是早期产品设计记录；其中 WatchConnectivity / 本地直传的同步方案后来已由 WebDAV 方案取代。

## 当前状态

- iPhone App、watchOS App、`WristNoteCore` Swift Package 均可构建
- Watch 录音 → 本地待上传队列 → WebDAV → iPhone 自动拉取、转写、DeepSeek 摘要
- iPhone 列表 / 详情 / 原文时间戳 / 重试 / 待办 / 重命名 / 删除、首次引导、设置页
- 原始音频默认 30 天自动删除（可调 7 / 30 / 90 天或永不）；转写与摘要保留到手动删除
- Watch 表盘 complication / Smart Stack：点按直接开始录音
- 录音播放、watchOS 后台 WebDAV 刷新续传
- DeepSeek 摘要会把原文明示的日程整理为 `calendarProposals`；用户确认后才写入 iPhone 默认日历
- Watch 录音与 iPhone 的同步当前只走 **WebDAV**。旧的 WatchConnectivity、同 Wi‑Fi 直传、CloudKit 路径已删除。

## 同步：WebDAV

1. iPhone：**设置 → 自动同步 · WebDAV**，填写地址、用户名、密码并保存。
2. Apple Watch：**WebDAV 同步设置**，填同一份地址和账号。
3. Watch 录完音或打开 App 会自动上传；iPhone 打开 App 会自动拉取、导入，成功后从 WebDAV 删除音频与元数据。

音频和元数据分别保存为 `<UUID>.m4a` 与 `<UUID>.json`。目录需要预先存在，并支持 PROPFIND、PUT、GET、DELETE 和 Basic Auth。地址可以用 HTTPS，或局域网私有 IPv4 / `.local` 的 HTTP；公网 HTTP 会被拒绝。服务器凭据保存在本机钥匙串，不写进源码。

watchOS 的 URLSession 会经配对的 iPhone 代理网络请求。NAS 等局域网内另一台设备的 HTTP WebDAV 已验证可用；iPhone 作为 HTTP 服务器、地址为 loopback 时在蓝牙开启下不可用（该直传路径已删除）。

### 当前 NAS 调试默认值

- URL：`http://192.168.31.48:5007/Public/`（QNAP QTS，共享文件夹 `/Public` 大小写敏感）
- iPhone 与 Watch 的输入框已预填该地址；账号密码已保存到两端钥匙串
- `NSAllowsLocalNetworking` 已加入两个 Info.plist；`NSLocalNetworkUsageDescription` 保留用于访问局域网 NAS
- 可用 `-webdavURL` / `-webdavUsername` / `-webdavPassword` 调试启动参数设置，`-clearWebDAVConfig` 清除

### 2027-01-02 真机验证

- Watch 在蓝牙开启时自动把待传录音 PUT 到 NAS；iPhone 打开 App 后自动 PROPFIND、GET、导入、DELETE
- 实测录音 87,577 字节；iPhone 本地转写为“12345671234567。”，因未配置 DeepSeek API Key 而摘要失败
- 已加入上传后的 DELETE 重试与孤立元数据自动回收（部分删除失败时下次拉取清理）
- Watch 录完音会立即尝试上传；若未完成，用 `WKApplicationRefreshBackgroundTask` 后台重试。watchOS 不允许第三方 App 永久常驻，刷新时机由系统决定

## 日历候选

- DeepSeek prompt 带有录音开始时间、星期与时区，用来换算“明天下午三点”“下周三”等相对日期。
- 只有原文明确出现会议、约会、预约、活动等且能确定日期/开始时间时才生成 `calendarProposals`；含糊的“改天聊”、普通待办和过去已发生的事件不生成候选；开始时间无法确定则不生成。
- 摘要页显示候选的标题、时间、地点、原文位置和“原文”秒数。点「添加到日历…」会先弹出确认，点「确认添加」之后才请求日历权限并写入 iPhone 的默认日历；取消不会创建。
- 创建事件只使用原文明确信息（`end` 缺失时默认 1 小时），备注带来源录音和原文时间。成功后将候选项标为“已添加”，不会重复创建。

## 仓库结构

```text
.
├── App/                       # iPhone App
├── WatchApp/                  # Apple Watch App
├── WatchWidget/               # 表盘 complication / Smart Stack
├── Packages/WristNoteCore/    # 模型、WebDAV 同步、摘要解析、提示词与测试
├── Tests/WristNoteTests/      # iPhone 集成 / 存储 / DeepSeek 测试
├── project.yml                # XcodeGen 工程源
├── Makefile
└── README.md
```

## 开发约定

- 目标平台：iOS 27 / watchOS 27
- 每次改动都提交并推送到 `git@github.com:babeplus/iwatch_assitant.git`
- 提交前保证 Swift 源码可构建、相关测试通过
- 隐私：原始音频会经用户配置的 WebDAV 服务器；DeepSeek 只接收转写文字。DeepSeek API Key 与 WebDAV 密码存本机钥匙串；无第三方分析 SDK

## 开发环境

- macOS + Xcode 27
- Swift / SwiftUI
- XcodeGen（`brew install xcodegen`）
- 真机：iPhone 18 Pro（iOS 27.3）、Apple Watch Series 12（watchOS 27.3.1）

## 开发命令

```bash
make project      # 从 project.yml 生成 WristNote.xcodeproj
make test         # 运行 WristNoteCore 单元测试
make test-ios     # 运行 iPhone 集成测试
make build-ios    # 构建 iPhone 模拟器版本
make build-watch  # 构建 watchOS 通用设备版本
make archive      # 生成未签名的 Release archive
make check        # test + test-ios + build-ios + build-watch
```

`project.yml` 是工程配置的源文件；修改后重新运行 `make project`，并提交生成后的 Xcode 工程。

> 当前机器的 iOS 模拟器没有中文 SpeechAnalyzer 语音资产，因此
> `TranscriptionServiceTests` 会在找不到 `zh-CN` 资产时跳过；同一套
> SpeechAnalyzer 代码已在 macOS 上用合成中文会议音频冒烟通过。
