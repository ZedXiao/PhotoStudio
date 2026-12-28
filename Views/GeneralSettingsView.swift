import SwiftUI
import PhotoStudioCore

struct GeneralSettingsView: View {
    @AppStorage("showFilmstrip") private var showFilmstrip = true
    @AppStorage("showCameraMetadata") private var showCameraMetadata = true
    @AppStorage("canvasBackground") private var background = CanvasBackground.system
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Form {
            Section("软件更新") {
                LabeledContent("PhotoStudio \(AppUpdater.shared.version)（构建 \(AppUpdater.shared.build)）") {
                    CheckForUpdatesButton()
                }
                Text("检查 GitHub 正式版，确认后下载、安装并重新启动。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("浏览") {
                Picker("预览背景", selection: $background) {
                    ForEach(CanvasBackground.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("缩略图大小") { ThumbnailSizeSlider() }
                Toggle("显示底部缩略图栏", isOn: $showFilmstrip)
                Toggle("显示相机与拍摄参数", isOn: $showCameraMetadata)
            }
            Section("RAW 预览") {
                LabeledContent("主预览", value: "先显示临时预览，再完整解码")
                LabeledContent("解码器", value: "Apple RAW + LibRaw \(StandardPhotoDecoder.libRawVersion)")
                Text("每个文件夹分别记住 RAW 显示状态。").font(.caption).foregroundStyle(.secondary)
                Button("查看相机兼容情况…") { openWindow(id: "compatibility") }
            }
            Section("文件管理") {
                Text("删除前会确认，记住上次确认的配套 RAW 选项。⌘Z 可撤销本窗口最近一次删除。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("照片按原位置读取；JPEG 与 RAW 仅按同目录、同主文件名配对。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped).padding().frame(width: 510, height: 600)
    }
}
