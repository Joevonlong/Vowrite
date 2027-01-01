<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/reverse.svg">
    <img src="docs/brand/wordmark.svg" alt="Vowrite" width="260">
  </picture>
</h1>

<p align="center">
  <strong>macOS & iOS AI 语音键盘</strong><br>
  自然说话，润色后的文字直接出现在光标位置。
</p>

<p align="center">
  <a href="https://github.com/Joevonlong/Vowrite/releases"><img src="https://img.shields.io/badge/release-v0.2.3.0-blue?style=flat-square" alt="Release"></a>
  <a href="https://github.com/Joevonlong/Vowrite/releases"><img src="https://img.shields.io/github/downloads/Joevonlong/Vowrite/total?style=flat-square" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Joevonlong/Vowrite?style=flat-square" alt="License"></a>
  <a href="https://github.com/Joevonlong/Vowrite/stargazers"><img src="https://img.shields.io/github/stars/Joevonlong/Vowrite?style=flat-square" alt="Stars"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20iOS%2017%2B-blue?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/swift-5.10%2B-orange?style=flat-square&logo=swift&logoColor=white" alt="Swift">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README_CN.md">中文</a> · <a href="README_DE.md">Deutsch</a>
</p>

---

<p align="center">
  <code>🎤 录音</code> → <code>📝 转录</code> → <code>✨ 润色</code> → <code>📋 插入</code>
</p>

Vowrite 是一款轻量级 macOS 菜单栏应用（+ iOS 键盘），将你的语音转化为整洁、润色过的文字，直接插入到光标所在位置。支持 20+ AI 服务商进行语音识别和文本润色。

不用打字，开口就行。

## ✨ 功能特性

| | 功能 | 说明 |
|---|------|------|
| 🎤 | **语音转文字** | 按下快捷键，说话，文字自动出现 |
| ✨ | **AI 润色** | 自动去除口头禅、修正语法、添加标点 |
| 🌍 | **多语言支持** | 中文、英文、中英混合，Deepgram 支持 36+ 语言 |
| 📋 | **智能输入** | 文字直接出现在光标位置 |
| 🎯 | **全场景适配** | 原生应用、浏览器、Discord、VS Code 等 |
| ⚡ | **预测式 LLM** | 录音时预热连接——每次听写省 ~200–500ms |
| 🔌 | **20+ 服务商** | OpenAI、Groq、DeepSeek、Deepgram、Gemini、Claude、讯飞、MLX Server 等 |
| 🔑 | **密钥库** | API Key 按服务商存入 macOS 钥匙串，填一次全局复用 |
| 📝 | **文本替换** | 自动纠正词汇，弹性模式匹配（STT 后 + LLM 后双位置替换） |
| 🧠 | **自动学词** | 从你的修改中学习——自动将纠正的词汇加入词库 |
| 🎨 | **录音指示器** | 5 种内置预设：Classic Bar、Orb Pulse、Ripple Ring、Spectrum Arc、Minimal Dot；macOS 另有 80 种 Voice Bar 效果 *(Beta)* |
| 🔊 | **声音反馈** | 开始、成功、错误的音效提示 |
| ⌨️ | **自定义快捷键** | macOS 听写与翻译快捷键因版本而异，见[快速开始](#设置)。 |
| 📊 | **历史与统计** | 浏览历史记录，追踪节省时间和每分钟字数 |
| 📱 | **iOS 键盘** | 作为系统级键盘扩展的语音输入 |

## 🎨 自定义

Vowrite 设计上支持自定义：

- **[应用图标](docs/APP_ICON_GUIDE.md)** — 品牌图标源文件与导出说明
- **[录音指示器](docs/THEME_GUIDE.md)** — 5 个内置预设，更多陆续推出
- **[AI 服务商](docs/PROVIDER_GUIDE.md)** — 通过 `providers.json` 添加自己的服务商

完整说明见 [自定义指南](docs/CUSTOMIZATION.md)。

## 🚀 快速开始

### 下载

从 [**Releases**](https://github.com/Joevonlong/Vowrite/releases) 下载最新 `.dmg`。当前稳定版为 **v0.2.3.0**。

Vowrite 使用自签名证书签名，未经 Apple 公证。在 macOS 14 上，首次打开时请右键点击应用并选择 **打开**。在 macOS 15 及更高版本上，右键 → 打开 已无法绕过 Gatekeeper：请先打开一次应用，然后进入 **系统设置 → 隐私与安全性**，点击 **仍要打开**。之后即可正常启动。

#### Beta 版（v0.3.0.0-beta.3）

Beta 发布在同一个 [Releases](https://github.com/Joevonlong/Vowrite/releases) 页面，标记为 **Pre-release**，不是默认下载，想尝鲜时再到该页面选择。Beta 的新内容：

macOS 上，v0.3.0.0-beta.3 默认用 `⌃⇧Space` 听写、`⌃⌥⇧Space` 翻译。在 v0.2.3.0 上安装 beta.3 会保留已保存的自定义快捷键；只有对应键位没有保存自定义值时才使用 Beta 默认值。

- 录音指示器新增 80 种内置 Voice Bar 效果，与原有的五种样式并存
- 全新的自适应单色菜单栏图标，录音条更紧凑
- 修复：缺少 macOS 辅助功能权限时，粘贴失败会明确提示（文字保留在历史记录中），不再被误报为成功

**升级提示：** Beta 使用了新的代码签名身份和新的 Sparkle 更新密钥。Vowrite 0.2.3.0 及更早版本无法自动更新到它，请从 Releases 页面手动下载一次。安装后 macOS 会再次请求麦克风和辅助功能权限。之后的更新会自动安装。

### 从源码构建

```bash
git clone https://github.com/Joevonlong/Vowrite.git
cd Vowrite/VowriteMac
swift build        # 仅编译
./build.sh         # 编译、签名并启动
```

#### iOS

在 Xcode 中打开 `VowriteIOS/VowriteIOS.xcodeproj`。工程不再预设开发团队：请在 **Signing & Capabilities** 中，为 `VowriteIOS` 和 `VowriteKeyboard` 两个 target 都选择你自己的 Team。如果 Xcode 提示 Bundle ID 不可用，请把 `com.vowrite.ios` 和 `com.vowrite.ios.keyboard` 改成你自己拥有的标识符——键盘的 ID 必须仍是 App ID 的子级（例如 `com.example.vowrite` 和 `com.example.vowrite.keyboard`）。如果更改了 Bundle ID，还必须把 App Group `group.com.vowrite.shared`（它注册在原开发团队名下）换成你自己拥有的组（例如 `group.com.example.vowrite`），共需修改三处：`VowriteIOS/Entitlements/VowriteIOS.entitlements`、`VowriteKeyboard/Entitlements/VowriteKeyboard.entitlements`，以及 `VowriteKit/Sources/VowriteKit/Config/VowriteStorage.swift` 中的 `appGroupID`。

### 设置

1. 启动 Vowrite — 菜单栏出现 🎤 图标
2. 打开 **设置** → 选择预设或输入 API Key（⭐ 推荐：[Groq](https://console.groq.com/keys) 转录 + [DeepSeek](https://platform.deepseek.com/api_keys) 润色）
3. 授权 **麦克风** 和 **辅助功能** 权限
4. 稳定版 v0.2.3.0：按 `⌥ 空格` 开始听写，按 `⌥⇧Space` 开始翻译。Beta v0.3.0.0-beta.3：按 `⌃⇧Space` 开始听写，按 `⌃⌥⇧Space` 开始翻译。两种录音都按听写快捷键停止；可在“Settings → General → Keyboard Shortcuts”自定义两键。
5. 文字自动插入到光标位置 ✨

## 🔌 支持的服务商

### STT（语音转文字）

| 服务商 | 模型 | 协议 | 备注 |
|--------|------|------|------|
| **⭐ Groq** | whisper-large-v3-turbo | OpenAI 兼容 | 快速，有免费额度 |
| **OpenAI** | whisper-1, gpt-4o-transcribe | OpenAI | 官方 |
| **Deepgram** | Nova-3, Nova-2 | 原生（Token 认证 + 二进制上传） | 36+ 语言 |
| **火山引擎** | — | OpenAI 兼容 | 字节跳动 |
| **通义千问** | — | OpenAI 兼容 | 阿里云 |
| **硅基流动** | SenseVoice | OpenAI 兼容 | 中文优化 |
| **讯飞** | — | WebSocket (HMAC-SHA256) | 支持 23 种中文方言 |
| **Sherpa** | — | 离线 (sherpa-onnx) | 完全本地运行（脚手架） |
| **自定义** | 可配置 | OpenAI 兼容 | 任何端点 |

### Polish（文本润色）

| 服务商 | 默认模型 | 备注 |
|--------|---------|------|
| **⭐ DeepSeek** | deepseek-chat | 性价比高 |
| **OpenAI** | gpt-4o-mini | 全家桶 |
| **Gemini** | gemini-2.0-flash | Google |
| **Claude** | claude-sonnet | Anthropic 原生 API |
| **智谱 GLM** | glm-4-flash | OpenAI 兼容 |
| **Groq** | llama-3.1-8b | 快速推理 |
| **Kimi** | kimi-k2.5 | 月之暗面 |
| **MiniMax** | MiniMax-Text-02 | — |
| **火山引擎** | — | 字节跳动 |
| **通义千问** | — | 阿里云 |
| **硅基流动** | Qwen/DeepSeek/GLM | 多模型 |
| **Ollama** | 本地模型 | 100% 离线 |
| **MLX Server** | 本地模型 | Apple Silicon 原生，无需 API Key |
| **OpenRouter** | gpt-4o-mini | 多模型网关 |
| **Together AI** | Llama-3.1-8B | 开源模型 |
| **自定义** | 可配置 | 任何 OpenAI 兼容端点 |

## 🔧 工作原理

```
语音 → STT 服务商 → AI 润色 → 光标注入
```

**预测式管线：** 录音时预热连接，STT 请求预构建——润色文字比串行处理快 ~200–500ms。

**文字注入** 使用剪贴板 + CGEvent 模拟 Cmd+V，在所有应用中稳定工作，包括 Electron 应用（Discord、VS Code、Slack）。

## 📁 项目结构

```
Vowrite/
├── VowriteKit/                 # 共享核心库 (macOS + iOS)
│   └── Sources/VowriteKit/
│       ├── Audio/              # 麦克风录音 (AVAudioEngine)
│       ├── Services/           # STT 适配器、AI 润色、连接测试
│       ├── Config/             # providers.json 注册表、API 配置、预设、密钥库
│       ├── Engine/             # DictationEngine——跨平台编排器
│       ├── Models/             # SwiftData 模型 (DictationRecord, Mode, Replacement 等)
│       ├── Protocols/          # 平台抽象 (TextOutput, Permissions 等)
│       └── Replacement/        # ReplacementManager, 弹性匹配, 自动学习
├── VowriteMac/                 # macOS 应用 (菜单栏 + 设置窗口)
│   └── Sources/
│       ├── App/                # 应用生命周期、状态、窗口管理
│       ├── Platform/           # macOS 专有：快捷键、文字注入、浮窗、Sparkle
│       └── Views/              # SwiftUI 视图 (设置、历史、引导等)
├── VowriteIOS/                 # iOS 应用 (Tab 式 UI)
│   └── Sources/
│       ├── App/                # 应用生命周期、状态
│       ├── Platform/           # iOS 专有：剪贴板输出、触觉反馈、权限
│       └── Views/              # SwiftUI 视图 (主页、录音、设置等)
├── VowriteKeyboard/            # iOS 键盘扩展
└── docs/                       # 网站 (GitHub Pages → vowrite.com)
```

## 📋 系统要求

### macOS
- macOS 14.0 (Sonoma) 或更高版本
- 支持的服务商 API Key
- 麦克风权限
- 辅助功能权限 *（推荐，用于光标注入）*

### iOS
- iOS 17.0 或更高版本
- 支持的服务商 API Key
- 麦克风权限

## 🤖 AI Agent 指南

本节面向在此代码库工作的 AI/LLM agent。

### 快速开始

```bash
git clone https://github.com/Joevonlong/Vowrite.git
cd Vowrite/VowriteMac
swift build
```

### 优先阅读

- **`CONTRIBUTING.md`** — 贡献流程、提交格式与分支模型
- **`DEV_GUIDE.md`** — 编译、部署与服务商实现细节
- **`docs/PROVIDER_GUIDE.md`** — 服务商注册表契约
- **`CHANGELOG.md`** — 发布历史

### 运行测试

```bash
ops/scripts/test.sh
```

`ops/scripts/test.sh` 会运行 VowriteKit 单元测试，以及编译、质量、安全、Bundle 与 parity 检查。

### 模块指南

| 模块 | 作用 |
|------|------|
| `VowriteKit/Audio/` | 通过 AVAudioEngine 录音 → 临时 .m4a |
| `VowriteKit/Services/` | STT 适配器（OpenAI、Deepgram、讯飞等）+ AIPolishService（流式 GPT） |
| `VowriteKit/Config/` | `providers.json` 注册表、`APIProvider`、`ProviderRegistry`、预设、密钥库 |
| `VowriteKit/Engine/` | `DictationEngine`——跨平台编排器（录音 → 转录 → 润色 → 输出） |
| `VowriteKit/Models/` | SwiftData 与领域模型：`DictationRecord`、`Mode`、`OutputStyle` 等 |
| `VowriteKit/Config/ReplacementManager.swift` | 文本替换规则、弹性匹配、自动学习 |
| `VowriteMac/Platform/` | macOS 专有：`HotkeyManager`（Carbon）、`TextInjector`（CGEvent）、`MacOverlayController`、Sparkle |
| `VowriteIOS/` | iOS 容器应用 |
| `VowriteKeyboard/` | iOS 键盘扩展 |

### 添加新服务商

1. 添加 `providers.json` 条目，并在 `APIProvider` 中加入 case 与 `providerID` 映射
2. OpenAI-compatible STT 必须先确认服务商支持 Vowrite 使用的 multipart `/audio/transcriptions` 契约
3. 非标准协议需在 `VowriteKit/Sources/VowriteKit/Services/Adapters/` 新增 `STTAdapter`，并在 `WhisperService` 注册 ID

**完整参考见 [`docs/PROVIDER_GUIDE.md`](docs/PROVIDER_GUIDE.md)** — 字段规范、认证方式、完整示例和适配器参考实现。

### 添加新 STT 适配器

1. 在 `VowriteKit/Sources/VowriteKit/Services/Adapters/` 中创建新文件（如 `MySTTAdapter.swift`）
2. 遵循当前 `STTAdapter` 协议，包括 model、language、prompt、key、base URL 与 provider 输入
3. 在 STT 路由器（`WhisperService`）中注册适配器

### 发布流程

```bash
ops/scripts/release.sh v0.2.3.0 "简短描述"
scripts/publish-release.sh --tag v0.2.3.0
```

发布脚本只做本地准备：macOS changelog 汇总 → 版本号更新（`Info.plist` + `Version.swift`）→ release 编译 → DMG 打包/签名 → appcast → git commit/tag → 固定的发布意图。获得明确授权后，`publish-release.sh` 会原子地推送固定的 `main` 与 tag，并创建或续建对应的 GitHub Release。该流程不会生成 iOS 版本。

### 规范

- **提交格式：** `<type>: <description>` — 类型：feat, fix, docs, refactor, chore, security, style, test
- **分支：** `main` 用于发布；`feature/F-{ID}-{slug}` 用于功能开发
- **版本号：** 4 段式 `MAJOR.MINOR.PATCH.BUILD`
- **依赖：** `VowriteKit` 无外部依赖；macOS 应用使用 Sparkle 实现自动更新

## 🗺️ 路线图

详见[完整路线图](ops/ROADMAP.md)。

## 📝 更新日志

详见 [CHANGELOG.md](CHANGELOG.md) 或 [GitHub Releases](https://github.com/Joevonlong/Vowrite/releases)。

## 🤝 参与贡献

欢迎贡献！请先[创建 Issue](https://github.com/Joevonlong/Vowrite/issues) 讨论你想做的改动。

## 📄 许可证

[MIT](LICENSE)

---

<p align="center">
  Made with 🎤 by <a href="https://github.com/Joevonlong">Joe Long</a>
</p>
