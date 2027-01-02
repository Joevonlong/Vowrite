<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/reverse.svg">
    <img src="docs/brand/wordmark.svg" alt="Vowrite" width="260">
  </picture>
</h1>

[English](README.md) · [中文](README_CN.md) · [Deutsch](README_DE.md)

Vowrite 是一款 Mac 菜单栏应用，适合习惯用说话代替打字的人。你可以口述回复、起草邮件或翻译一句话，结果会插入光标所在的位置。Vowrite 免费开源，Mac 版可直接下载，iPhone 应用和键盘目前需要自己编译。

[![Vowrite menu bar demo](docs/media/H-01/H-01.readme.webp)](https://vowrite.com)

## 安装到 macOS 14 或更高版本

两个下载版都只支持搭载 Apple Silicon 芯片的 Mac。

从 [Releases](https://github.com/Joevonlong/Vowrite/releases) 下载稳定版 **v0.2.3.0** 的 DMG，打开后把 Vowrite 拖入“应用程序”。想试用 **v0.3.0.0-beta.3**，请选择标有 **Pre-release** 的版本。

Vowrite 使用自签名证书签名，未经 Apple 公证。在 macOS 14 上，首次打开时请右键点击应用并选择 **打开**。在 macOS 15 及更高版本上，右键 → 打开 已无法绕过 Gatekeeper：请先打开一次应用，然后进入 **系统设置 → 隐私与安全性**，点击 **仍要打开**。之后即可正常启动。

**升级提示：** Beta 使用了新的代码签名身份和新的 Sparkle 更新密钥。Vowrite 0.2.3.0 及更早版本无法自动更新到它，请从 Releases 页面手动下载一次。安装后 macOS 会再次请求麦克风和辅助功能权限。之后的更新会自动安装。

## 第一次听写

在设置中选择语音识别服务，按需填写密钥。整理和翻译还要选用文本模型。允许麦克风和辅助功能访问，点击输入框，按听写键说话，再按一次听写键。

| Mac | 听写 | 翻译 |
|---|---|---|
| v0.2.3.0 | `⌥Space` | `⌥⇧Space` |
| v0.3.0.0-beta.3 | `⌃⇧Space` | `⌃⌥⇧Space` |

两个下载版在切换模式下都用**听写键**结束听写或翻译。可在 **Settings → General → Keyboard Shortcuts** 改键。测试版保留自定义快捷键，并增加了 Voice Bar 录音效果。

## 可以做什么

- 直接听写，或按聊天、邮件、笔记等场景整理口述内容。也可以把口述翻译成指定语言。
- 把专名加入词典，用替换规则纠正常见错误，在历史记录中找回以前的听写。
- 分别选择语音和文本服务。云端服务会收到相应的音频或文字，可能收费。详见[隐私与安全](SECURITY.md)。

语音识别可选 OpenAI、Groq、Deepgram 等，文字整理可选 OpenAI、DeepSeek、Claude、Gemini 等。详见[服务接入指南](docs/PROVIDER_GUIDE.md)。

## 下一版 · 目前仅限 Mac 源码

每个写作场景可选**原样、轻清理、通顺、改写**四档。未选档前，已有场景保留原提示词。首页显示每日活动、累计统计、常用词和最近听写。词典统一管理词汇和替换规则。

再按翻译键就能结束翻译。开启“按住说话，松开结束”后，两组快捷键都可以松开结束。改键入口移到 **设置 → 录音 → 快捷键**。处理时可按 Esc 取消。翻译失败后可选“重试”或“输入原文”。

## iPhone · 需要自行编译

应用和键盘尚未上架 App Store，需[用 Xcode 编译两个目标](DEV_GUIDE.md)。轻点话筒说话，点“完成”结束。翻译时按住话筒说话，上滑松手提交，原地松手取消。点铅笔可按当前场景录音，点场景名可切换。排查问题时可在 **设置 → 录音诊断** 查看录音诊断日志。

[官网](https://vowrite.com) · [Mac 更新](CHANGELOG.md) · [iPhone 更新](CHANGELOG-IOS.md) · [参与贡献](CONTRIBUTING.md) · [许可证](LICENSE)
