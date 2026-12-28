import AppKit
import Combine
import PhotoStudioCore
import Sparkle
import SwiftUI

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()
    private let controller: SPUStandardUpdaterController
    @Published private var ready = false
    @Published private(set) var checking = false
    var canCheck: Bool { ready && !checking }
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$ready)
    }

    func check() {
        guard canCheck else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let release = try await fetchRelease()
                switch try release.action(installed: version) {
                case .checkFeed:
                    controller.checkForUpdates(nil)
                case .current:
                    message("已是最新版本", "当前安装的 PhotoStudio \(version)（构建 \(build)）没有可用更新。")
                case .missingFeed:
                    message("新版暂时无法安装", "最新发布缺少签名更新清单，请稍后重试。", warning: true)
                }
            } catch {
                message("检查更新失败", error.localizedDescription, warning: true)
            }
        }
    }

    private func fetchRelease() async throws -> UpdateRelease {
        guard let endpoint = Bundle.main.object(forInfoDictionaryKey: "PSReleaseAPIURL") as? String,
              let url = URL(string: endpoint) else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("PhotoStudio/\(version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200: return try JSONDecoder().decode(UpdateRelease.self, from: data)
        case 403, 429: throw UpdateError("GitHub 暂时限制了更新请求，请稍后重试。")
        default: throw UpdateError("无法读取发布信息（HTTP \(http.statusCode)），请稍后重试。")
        }
    }

    private func message(_ title: String, _ details: String, warning: Bool = false) {
        let alert = NSAlert()
        alert.alertStyle = warning ? .warning : .informational
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private struct UpdateError: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}

struct CheckForUpdatesButton: View {
    @ObservedObject private var updater = AppUpdater.shared
    var body: some View {
        Button(updater.checking ? "正在检查更新…" : "检查更新…", action: updater.check)
            .disabled(!updater.canCheck)
            .accessibilityIdentifier("checkForUpdates")
    }
}
