import SwiftUI
import PhotoStudioCore

struct HistogramView: View {
    let photo: DecodedPhoto
    let imageID: String
    let close: () -> Void
    @AppStorage("showLuma") private var luma = false
    @State private var histogram: PhotoHistogram?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("直方图").font(.headline)
                Spacer()
                Picker("通道", selection: $luma) {
                    Text("RGB").tag(false)
                    Text("亮度").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 106)
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help("关闭直方图").accessibilityLabel("关闭直方图")
            }
            if let histogram {
                chart(histogram)
                HStack {
                    let clipped = histogram.clipped
                    Circle().fill(.red).frame(width: 7, height: 7)
                    Text("高光")
                    Text(Double(clipped) / Double(max(1, histogram.samples)), format: .percent.precision(.fractionLength(2)))
                        .monospacedDigit()
                    Spacer()
                    Circle().fill(.blue).frame(width: 7, height: 7)
                    Text("阴影")
                    Text(Double(histogram.shadows) / Double(max(1, histogram.samples)), format: .percent.precision(.fractionLength(2)))
                        .monospacedDigit()
                }
                .font(.caption).help("预览抽样估计。任一通道达到 255 为高光，所有通道不超过 5 为深阴影。")
            } else {
                ProgressView().controlSize(.small).frame(height: 116)
            }
        }
        .padding(14).frame(width: 280)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .task(id: imageID) {
            histogram = nil
            let job = Task.detached(priority: .utility) { PhotoHistogram.measure(photo.image) }
            let value = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            if !Task.isCancelled { histogram = value }
        }
    }

    private func chart(_ data: PhotoHistogram) -> some View {
        let series: [([Int], Color)] = luma ? [(data.luma, .white)] :
            [(data.red, .red), (data.green, .green), (data.blue, .blue)]
        let peak = Double(max(1, series.compactMap { $0.0.max() }.max() ?? 0))
        return Canvas { context, size in
            let step = size.width / 256
            for i in 1...3 {
                let x = size.width * CGFloat(i) / 4
                context.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)), with: .color(.white.opacity(0.2)))
            }
            context.blendMode = .screen
            for (bins, color) in series {
                var path = Path()
                for (index, value) in bins.enumerated() where value > 0 {
                    let height = size.height * sqrt(Double(value) / peak)
                    path.addRect(CGRect(x: CGFloat(index) * step, y: size.height - height, width: step, height: height))
                }
                context.fill(path, with: .color(color.opacity(0.87)))
            }
        }
        .frame(height: 94).background(Color(white: 0.09), in: .rect(cornerRadius: 6))
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityLabel(luma ? "亮度分布" : "红绿蓝通道分布")
    }
}
