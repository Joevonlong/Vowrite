# Vowrite 测试体系

## ① 当前测试矩阵

在 macOS 上从仓库根目录分别执行。每条命令独立运行。

```bash
(cd VowriteKit && swift test)
(cd VowriteMac && swift test)
(cd VowriteIOS && swift test)
(cd VowriteKit && swift test --filter DoubaoSTTAdapterTests)
```

共享库测试、Mac 测试及内置录音效果测试、iOS 录音交付逻辑分别由三个 Package.swift 定义。第三项在 Mac 上运行，不能代替键盘或真机验证。另见 [CI](.github/workflows/ci.yml) 的构建、检查和扫描任务。验证结果以本机检查为准。总脚本只调用共享库单测。

## ② 如何添加单元测试

### VowriteKit（SPM testTarget）

VowriteKit 已有测试目标，直接在 `VowriteKit/Tests/VowriteKitTests/` 下添加测试文件：

新增测试类：

```swift
// VowriteKit/Tests/VowriteKitTests/MyServiceTests.swift
import XCTest
@testable import VowriteKit

final class MyServiceTests: XCTestCase {
    func testExample() async throws {
        // ...
    }
}
```

### 平台测试

Mac 测试放在 `VowriteMac/Tests/` 或 `VowriteMac/BuiltinVoiceEffects/Tests/`。隔离 CGEvent 和 Carbon 调用。iOS 交付测试放在 `VowriteIOS/Tests/RecordingDeliveryTests/`。键盘流程另见 [模拟器脚本](VowriteIOS/Tests/KeyboardFlow/run.sh)，先检查脚本的设备前提。网络与钥匙串用替身隔离。

## ③ 手工冒烟清单（发版前必跑）

每次 stable 版本发布前，必须通过以下 10 个场景的手工验证：

### macOS

| # | 场景 | 验证点 | 期望结果 |
|---|------|--------|----------|
| 1 | **录音→转写→润色→粘贴** | 按听写键，说话，再按一次。另测按住说话后松开 | 润色后文本出现在当前焦点应用中 |
| 2 | **热键全局响应** | 在 Safari/VS Code/Terminal 中分别触发 | 每个应用均能正确注入文本 |
| 3 | **模式切换** | 在菜单栏切换不同模式，各录制一段 | 每种模式的提示词效果不同 |
| 4 | **翻译模式** | 目标设为英语，使用翻译模式录制中文 | 输出为英文 |
| 5 | **Provider 切换** | 在设置中切换 STT 提供商（如 Groq→OpenAI），录制验证 | 两个提供商均能转写 |
| 6 | **历史记录** | 完成 3 次录制，打开历史记录面板 | 3 条记录显示，内容和时间戳正确 |
| 7 | **剪贴板恢复** | 在录制前复制一段文字，录制后 | 原剪贴板内容已恢复，不被覆盖 |
| 8 | **错误提示** | 在网络断开情况下录制 | 显示错误提示，不崩溃 |

### iOS / Keyboard

| # | 场景 | 验证点 | 期望结果 |
|---|------|--------|----------|
| 9 | **键盘扩展录音** | 在普通输入框切换到键盘，点话筒，说话后点 Finish | 录音完成后文字插入文本框 |
| 10 | **键盘翻译** | 按住话筒说话，上滑松手。另测原地松手 | 前者提交翻译，后者取消 |

### 冒烟清单执行方式

```bash
# 跑自动化部分（构建 + 单测 + 安全扫描）
bash ops/scripts/test.sh

# 手工部分见上表，逐项在实机验证
```

---

## ④ 性能与覆盖率

以下是性能目标，并非实测结果。

- Wi-Fi 环境下，从停止录音到首字出现的延迟 < 2.5 秒。
- 键盘扩展的内存峰值 < 60 MB。

用 Instruments 记录停止录音到首字出现的时间，用 Xcode Memory Gauge 记录键盘内存峰值。记录设备、服务、网络和版本。用 `(cd VowriteMac && swift build -c release 2>&1 | grep -c warning:)` 统计警告，另核构建退出状态。按实测结果报告覆盖率。

```bash
# SwiftPM 覆盖率（VowriteKit）
cd VowriteKit && swift test --enable-code-coverage
swift test --show-codecov-path
# 以下示例适用于生成 VowriteKitTests.xctest 的工具链
xcrun llvm-cov report \
    .build/debug/VowriteKitTests.xctest/Contents/MacOS/VowriteKitTests \
    --instr-profile .build/debug/codecov/default.profdata \
    --ignore-filename-regex '\.build'
```

优先覆盖 DictationEngine、AIPolishService 和 ModeManager。
