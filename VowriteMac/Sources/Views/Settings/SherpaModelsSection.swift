import SwiftUI
import VowriteKit

struct SherpaLocalModelsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(interfaceText("暂不支持离线语音识别", "Offline speech recognition is not available yet"), systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(VW.Colors.Status.warning)
            Text(interfaceText("这个版本未包含 Sherpa，无法下载本地模型。请选择其他语音识别服务商。",
                               "The Sherpa recognition engine is not bundled in this build, so local model downloads are unavailable. "
                                   + "Choose a supported speech-to-text provider instead."))
                .font(.caption)
                .foregroundColor(VW.Colors.Text.secondary)
        }
    }
}
