import SwiftUI
import PhotoStudioCore

struct GeneralSettingsView: View {
    @Bindable private var library = LibraryStore.shared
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
                Button { openWindow(id: "shortcuts") } label: {
                    Label("查看与编辑快捷键…", systemImage: "keyboard")
                }.accessibilityIdentifier("showShortcuts")
                Picker("预览背景", selection: $background) {
                    ForEach(CanvasBackground.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("缩略图大小") { ThumbnailSizeSlider() }
                Toggle("显示底部缩略图栏", isOn: $showFilmstrip)
                Toggle("显示相机与拍摄参数", isOn: $showCameraMetadata)
            }
            Section("选片") {
                Toggle("自动切到下一张", isOn: $library.autoAdvance)
                if library.autoAdvance {
                    Picker("跳转时机", selection: $library.advanceTiming) {
                        Text("评星和标记都完成后").tag(ReviewAdvanceTiming.both)
                        Text("评星或标记任一完成后").tag(ReviewAdvanceTiming.either)
                        Text("评分完成后").tag(ReviewAdvanceTiming.rating)
                        Text("标记完成后").tag(ReviewAdvanceTiming.flag)
                    }
                    Text("保留和淘汰都算标记。自动跳转会跳过本次同步的配套文件，手动翻页仍可逐张查看。")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("包含 RAW 时合并同名照片", isOn: $library.groupRaw)
                Text("点缩略图右下角展开或收起同组文件。按格式筛选时会分别显示。合并不影响原片。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("选片 · 同步星级和标记") {
                Toggle("普通照片 → RAW", isOn: $library.syncReviewsToRaw)
                    .accessibilityIdentifier("syncReviewsToRaw")
                Toggle("RAW → 普通照片", isOn: $library.syncReviewsFromRaw)
                    .accessibilityIdentifier("syncReviewsFromRaw")
                Text("按所选方向同步星级、保留和淘汰标记，包括清除操作。RAW 与同目录下同名的 JPG、HEIC 等照片配对，隐藏或筛选时也会同步。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("对比 · 同步缩放与平移") {
                Toggle("双图对比", isOn: $library.syncPairView)
                    .accessibilityIdentifier("syncPairView")
                Toggle("四图对比", isOn: $library.syncQuadView)
                    .accessibilityIdentifier("syncQuadView")
                Text("关闭后可分别放大、拖动画面和检查对焦。重新开启时，其他画面会跟随蓝框内的照片。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
