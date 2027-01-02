<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/hero-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/hero-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/hero-dark.webp">
  <img src="docs/media/github/hero-light.webp" alt="Vowrite 把口述改成七点半的约定，填入消息。" width="1400">
</picture>

<p align="center"><a href="https://github.com/Joevonlong/Vowrite/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/download-dark.webp"><img src="docs/media/github/download-light.webp" width="160" alt="下载 Mac 版"></picture></a> <a href="https://vowrite.com/zh-index"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/site-dark.webp"><img src="docs/media/github/site-light.webp" width="88" alt="官网"></picture></a></p>

<p align="center"><strong>在 Mac 和 iPhone 上，开口就能打字、翻译。免费开源。</strong></p>

<p align="center"><a href="README.md">English</a> · <a href="README_CN.md">中文</a> · <a href="README_DE.md">Deutsch</a></p>

### 从口述到成稿

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/features-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/features-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/features-dark.webp">
  <img src="docs/media/github/features-light.webp" alt="自动整理改口、写邮件、翻译、切换场景、自选模型、添加专名。" width="1400">
</picture>

“七点……不，七点半。”整理改口，写邮件或翻译。按场景选写法，自选模型，把专名加入词典。

### 说中文，回英文

<picture>
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-mobile-dark.webp">
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-mobile-light.webp">
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/translate-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/translate-mobile-light.webp">
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-dark.webp">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/translate-dark.webp">
  <img src="docs/media/github/translate-light.webp" alt="按住话筒说中文，上滑到翻译区，松手插入英文。" width="1400">
</picture>

在 iPhone 上按住话筒，说“明天六点以后我在家”，上滑松手，核对译文后发送。

### 自选模型

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/numbers-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/numbers-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/numbers-dark.webp">
  <img src="docs/media/github/numbers-light.webp" alt="两端合计的目标语言、云服务商和模型预设。" width="1400">
</picture>

两端共 18 种翻译目标语言、19 家云服务商、45 个模型预设。

<details>
<summary><strong>Mac 安装与升级 · 重填密钥</strong></summary>

Apple 芯片，macOS 14+。在 [Releases](https://github.com/Joevonlong/Vowrite/releases) 选择标有 **Pre-release** 的测试版 v0.3.0.0-beta.4，别选 **Latest**。打开 DMG，将 Vowrite 拖入“应用程序”。Vowrite 已用 Developer ID 签名并通过 Apple 公证。从“应用程序”打开即可。

从**所有旧版**（含 v0.3.0.0-beta.3）升级时，因签名更换，须重填 API 密钥或重新登录，按提示再授权麦克风和辅助功能。仅 v0.2.3.0 及更早版本因 Sparkle 换钥须手动下载一次。

从 beta.3 首次更新时若提示“更新错误”，再点一次“检查更新”，或从 Releases 下载。若程序坞仍显示旧图标，退出 Vowrite，从程序坞移除图标，再从“应用程序”重新打开。

</details>

<details>
<summary><strong>Mac 快捷键与整理</strong></summary>

允许麦克风和辅助功能，点进输入框。听写按 `⌃ ⇧ 空格`，翻译在“语言 → 翻译”选目标后按 `⌃ ⌥ ⇧ 空格`。再按原键结束，按住说话则松手结束。Esc 取消。

[改键、场景、历史与重试](docs/voice-guide.md#zh)

</details>

<details>
<summary><strong>iPhone · 源码构建与完全访问</strong></summary>

iOS 17+。[用 Xcode 构建 App 和键盘](DEV_GUIDE.md#build-the-iphone-app-and-keyboard)，允许麦克风。在“设置 → 通用 → 键盘 → 键盘”添加 Vowrite，须开启[允许完全访问](SECURITY.md#iphone-键盘)才能录音。

点话筒听写，点“完成”结束。翻译时点“译成英语”选语言。按住话筒说话，上滑后松手插入译文，原地松手取消。

</details>

<details>
<summary><strong>服务、隐私和费用</strong></summary>

语音识别（8 家、14 个预设）决定输入语言，文字模型（16 家、31 个预设）整理或翻译。部分服务商兼做两步。

云服务收到录音或文字，可能收费。[模型](https://vowrite.com/zh-index#models) · [数据去向](SECURITY.md)

</details>

[构建](DEV_GUIDE.md) · [参与贡献](CONTRIBUTING.md) · [Mac 更新](CHANGELOG.md) · [iPhone 更新](CHANGELOG-IOS.md) · [MIT](LICENSE)
