# Vowrite 安全说明

## 数据流与隐私

- 麦克风录音交给所选语音服务。远程识别会发送音频，服务还可能收到语言、词汇提示和请求标识。连接测试也可能发出真实请求并消耗额度，例如[豆包语音](docs/DOUBAO_SPEECH_GUIDE.md)。
- 启用整理或翻译时，文本服务会收到相应的文字与提示词。普通写作模板可引用 `{selected}` 和 `{clipboard}`，使用前确认选区和剪贴板不含敏感资料。翻译使用专用模板，跳过这两项上下文展开。
- 检查服务地址、地域和数据保留政策。自定义地址和本地服务的传输保护取决于配置。远程服务应使用 HTTPS 或安全 WebSocket。登录、模型查询和 Sparkle 更新也可能联网。
- 历史记录在本机保存转录、处理结果和时间。临时上传文件与用于重试的录音分开管理。识别失败后，当前会话可能保留录音以便重试。核查 `DictationEngine.discardAudio()` 以及各适配器成功、取消、异常路径的清理。
- 日志不得包含密钥、令牌、音频、原文或处理结果。SwiftLint 的 `transcript_log_guard` 只能覆盖部分模式。分享诊断前手动遮盖个人信息，见[安全检查表](ops/CHECKLIST_SECURITY.md)。

## 凭据

`KeyVault` 通过 `KeychainHelper` 保存服务密钥。认证偏好存于 UserDefaults。OAuth 令牌另由认证模块管理。ChatGPT 刷新凭据写入失败时，应用可能暂存在内存中并提示重试。退出登录和删除服务密钥是不同操作，分别验证清理结果。

iPhone 应用和键盘用 App Group 共享数据，用 Keychain Access Group 共享相应凭据。两者需要分别配置，见[自行编译](DEV_GUIDE.md)。勿把凭据放入源码、偏好设置、日志或公开报告。

## macOS 权限与发布包

从 v0.3.0.0-beta.4 起，Mac 发布包使用 Developer ID 签名并通过 Apple 公证。请从[官方发布页](https://github.com/Joevonlong/Vowrite/releases)下载，打开 DMG，将 Vowrite 拖入“应用程序”，再从那里打开。Sparkle 的更新签名与 Apple 公证是两项独立检查。

v0.2.3.0、v0.3.0.0-beta.3 等旧版使用自签名证书，未经公证。建议优先下载已公证的版本。确需使用旧版时，先按上面的步骤尝试打开。若 macOS 仅提示无法验证开发者或无法检查恶意软件，请先确认来源可信且文件未经篡改，再打开“系统设置”→“隐私与安全性”，向下滚动，点按 Vowrite 旁的“仍要打开”，再次确认“打开”。若系统提示文件已损坏或会损害电脑，请停止安装。详见 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

`VowriteMac/Resources/Vowrite.entitlements` 关闭了 App Sandbox。应用可在系统和用户授权范围内访问文件。只运行可信构建。麦克风用于录音，辅助功能用于向目标应用模拟 Cmd+V。直接通过辅助功能写入文本的兼容性因应用而异。

`MacTextInjector` 暂时把结果写入系统剪贴板，剪贴板管理器可能保留副本。若剪贴板未被再次修改，应用会尝试恢复旧内容。受保护的输入框可能拒绝粘贴。审核构建依赖、签名和更新来源，并保留提交前的密钥扫描。

## iPhone 键盘

启用 **Allow Full Access** 前先确认信任此键盘。键盘通过 `textDocumentProxy` 插入结果。网络相关流程检查 `hasFullAccess`，失去授权时应中断。完全访问不能替代麦克风许可。画中画待机由主应用保持会话，待机本身不持续采集语音。用非敏感样本分别检查授权前、授权后和撤销时的行为。

## 漏洞披露流程

**安全问题请通过以下方式私下报告，不要公开 Issue：**

- GitHub 私密漏洞报告：<https://github.com/Joevonlong/Vowrite/security/advisories/new>
- 标题格式：`[SECURITY] 简短描述`

**处理流程：**

1. 收到报告后 48 小时内确认
2. 评估影响范围和严重级别（P0-P3）
3. P0/P1 问题：7 天内发布 hotfix 或临时缓解措施，同步告知报告者
4. 修复发布后，与报告者协商公开时间（通常 30 天）
5. 在 CHANGELOG.md 中记录安全修复（不包含利用细节）

**目前无 Bug Bounty 计划。** 我们对负责任的披露表示诚挚感谢。

---

## 风险处理

敏感细节保留在私密报告中。 所有 P0/P1 风险在进入下一个 stable release 前必须修复或有明确缓解措施。P2/P3 脱敏后记录在 tracking/BUGS.md 并排期处理。
