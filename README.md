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
- **同步：iCloud 首选，WebDAV 兜底（WebDAV 2027-01-02 真机验证）**：
  - 优先尝试 CloudKit 私有库（当前 Apple 账户的 iCloud）；iCloud 未授权、未登录或失败时才使用 WebDAV
  - 在 iPhone 和 Apple Watch 的腕录中各自填写同一份 WebDAV 文件夹和账号
  - Watch 录完音或打开 App 后自动上传；iPhone 打开 App 后自动拉取、导入并删除服务器上的文件
  - 不需要手动点按钮，也不需要关闭 iPhone 蓝牙
  - 另加 watchOS 后台刷新调度：暂未传完时由系统在后台再试；watchOS 不允许第三方 App 永久常驻，不能保证实时
  - 可接坚果云、Nextcloud、群晖等支持 WebDAV 的服务；原始音频会上传到用户自己的 WebDAV 服务器
- **CloudKit 私有库同步**：代码已接入第一优先级，但当前 Xcode 只有 Personal Development Team，Apple 不允许 iCloud capability；需要切换 Apple Developer Program 付费团队并添加 iCloud capability 后才能真机验证
- **旧版同 Wi‑Fi 直传**：入口已移除（watchOS 会优先经 iPhone 代理，蓝牙开着时无法连本地 HTTP）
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
- 隐私边界：原始音频默认只在本机；开启 WebDAV 同步后会上传到用户自己填写的 WebDAV 服务器。摘要只会把转写文字发送到用户配置的 DeepSeek API。DeepSeek API Key 和 WebDAV 密码保存在本机钥匙串；不登录、不主动提醒、不接入第三方分析 SDK。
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

## 同步优先级：iCloud 首选，WebDAV 兜底

Watch 上传和 iPhone 拉取都会先检查 `RecordingCloudAvailability.hasCloudKitEntitlement`：

- 有 iCloud capability 的签名构建：先尝试 CloudKit 私有库；失败或账号不可用时才回退 WebDAV。
- 当前 Personal Team 签名构建：`embedded.mobileprovision` 中没有 `iCloud.com.burness.wristnote`，自动跳过 CloudKit，直接走 WebDAV，不会因未授权调用 `CKContainer` 崩溃。
- App Store 构建会去掉 `embedded.mobileprovision`；运行时代码将视为已授权，由签名阶段校验 entitlement，账号不可用时回退 WebDAV。

启用 iCloud：在付费团队下，为 WristNote / WristNoteWatch 两个 target 添加 iCloud → CloudKit，container 用 `iCloud.com.burness.wristnote`，并把 `CODE_SIGN_ENTITLEMENTS` 指到 `Entitlements/WristNote.entitlements` / `Entitlements/WristNoteWatch.entitlements`。同一次提交会优先走 iCloud，不需要再改同步代码。**iCloud 路径尚未真机验证，因为当前团队无法签 iCloud capability。**

## 自动同步 · WebDAV（备用）

1. 在 iPhone 的腕录里打开 **设置 → 备用同步 · WebDAV**，填写 HTTPS 文件夹地址、用户名、应用密码并保存。
2. 在 Apple Watch 的腕录里点 **WebDAV 同步设置**，填写同一份地址和账号。
3. 以后 Watch 录完音或打开 App 会自动上传；iPhone 打开 App 会自动拉取、导入，导入成功后从 WebDAV 删除该录音的两个文件。

音频和元数据分别保存为 `<UUID>.m4a` 与 `<UUID>.json`。服务器目录需要事先存在，并支持 PROPFIND、PUT、GET、DELETE 和 Basic Auth。地址可用 HTTPS，或局域网内的 HTTP（私有 IPv4 / `.local`）；公网 HTTP 会被拒绝。

### 当前 NAS 调试默认值

- QNAP QTS 的 WebDAV 在 **`http://192.168.31.48:5007/Public/`**（共享文件夹是 `/Public`，大小写敏感；`/public` 返回 404）。`http://192.168.31.48/` 根路径只是 Apache，PROPFIND 返回 405，不是 WebDAV；`5008` 是同一功能的 QNAP 自签名 HTTPS 端口。
- iPhone 和 Watch 的 WebDAV 地址输入框都已预填该 URL；`NSAllowsLocalNetworking` 已加入两个 Info.plist。
- 用户名和密码已通过调试启动参数写入 iPhone / Watch 的本地钥匙串（不会进源码或仓库）。重新安装 App 后需要重新填写或传入测试参数。

watchOS 的 URLSession 会优先经配对的 iPhone 代理网络请求。iPhone 作为 HTTP 服务器、地址是 iPhone 本机或 loopback 时，这一路径在蓝牙开启下不可用；但局域网内另一台设备（如此 NAS）的 HTTP WebDAV 可经代理成功访问，已真机验证。旧的 `_wristnote._tcp` 直传代码保留用于调试，但已从两个 App 的界面移除。

### 2027-01-02 真机验证记录

- 2027-01-01 真机测试时，Watch 在蓝牙开启时通过 iPhone companion proxy 的 HTTPS 请求全部报 TLS 错误（同一地址对 `https://www.apple.com/` 也失败；iPhone 对同一地址正常）。
- 重启两台设备后恢复：Watch 自动对 WebDAV 执行 PUT（音频 + 元数据，音频 SHA-256 一致）；iPhone 打开 App 自动 PROPFIND、GET、导入本地、再 DELETE 云端副本。全程蓝牙开启，没有手动点按钮。
- 已补 `WKApplicationRefreshBackgroundTask` 后台续传：Watch 录完音会立即触发上传；若当前未传完，由系统后台刷新再试。watchOS 不允许第三方 App 永久常驻，因此后台刷新时机由系统决定，不能保证实时。
- 2027-01-02 用真实 QNAP `http://192.168.31.48:5007/Public/` 验证：Watch 自动把 87,577 字节待传录音 PUT 到 NAS；iPhone 自动拉取并导入，本地转写为“12345671234567。”，因未配 DeepSeek API Key 摘要状态失败。音频文件删除成功；元数据 DELETE 一次未完成，已清理并加入 DELETE 重试、孤儿元数据自动回收。真实 WebDAV 账号密码只保存在两端钥匙串。
- 真机验证使用临时本地 WebDAV 服务 + HTTPS 隧道和合成 1 秒音频；验证完成后测试录音已从云端删除。真实第三方 WebDAV（坚果云 / Nextcloud / 群晖）和较长录音仍需实际账号验收。

> 当前机器的 iOS 模拟器没有中文 SpeechAnalyzer 语音资产，因此
> `TranscriptionServiceTests` 会在找不到 `zh-CN` 资产时跳过；同一套
> SpeechAnalyzer 代码已在 macOS 上用合成中文会议音频冒烟通过。
> 真机验证仍需在 `M0` 完成。
