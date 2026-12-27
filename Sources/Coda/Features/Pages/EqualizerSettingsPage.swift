import SwiftUI

/// 专业音效: 10-band parametric EQ with presets and preamp, applied live
/// to playback (UserEqualizerProcessor).
struct EqualizerSettingsPage: View {
    @AppStorage("eq.enabled") private var enabled = false
    @AppStorage("eq.preamp") private var preamp = 0.0
    @State private var gains: [Double] = UserEqualizerProcessor.gains.map(Double.init)

    private static let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private static let presets: [(String, [Double])] = [
        ("平坦", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("流行", [-1, 2, 4, 3, 1, -1, -2, -1, 2, 3]),
        ("摇滚", [4, 3, 1, -1, -2, -1, 1, 3, 4, 5]),
        ("爵士", [3, 2, 1, 2, -1, -1, 0, 1, 3, 4]),
        ("古典", [4, 3, 2, 1, -1, -1, 0, 2, 3, 4]),
        ("人声", [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        ("低音增强", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("高音增强", [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
    ]

    var body: some View {
        SettingsPageForm {
            Section {
                Toggle(isOn: $enabled) {
                    Label("专业音效（10 段均衡器）", systemImage: "slider.horizontal.3")
                }
                .onChange(of: enabled) { _ in notify() }
            } footer: {
                Text("调节立即作用于正在播放的歌曲，±12 dB。")
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.0) { preset in
                            Button(preset.0) {
                                gains = preset.1
                                enabled = true
                                save()
                            }
                            .buttonStyle(.bordered)
                            .tint(gains == preset.1 ? .red : nil)
                        }
                    }
                }
            } header: {
                Text("预设")
            }
            Section {
                ForEach(gains.indices, id: \.self) { index in
                    HStack {
                        Text(Self.labels[index] + "Hz")
                            .frame(width: 52, alignment: .leading)
                            .font(.appText(.footnote))
                        Slider(value: $gains[index], in: -12...12, step: 0.5)
                            .onChange(of: gains[index]) { _ in save() }
                        Text(String(format: "%+.1f", gains[index]))
                            .frame(width: 44, alignment: .trailing)
                            .font(.appText(.footnote))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Text("前级增益")
                        .frame(width: 52, alignment: .leading)
                        .font(.appText(.footnote))
                    Slider(value: $preamp, in: -12...12, step: 0.5)
                        .onChange(of: preamp) { _ in notify() }
                    Text(String(format: "%+.1f", preamp))
                        .frame(width: 44, alignment: .trailing)
                        .font(.appText(.footnote))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("频段增益 (dB)")
            } footer: {
                Text("增益过高可能破音，可降低前级增益补偿。")
            }
        }
        .settingsPageTitle("音效")
    }

    private func save() {
        UserDefaults.standard.set(gains, forKey: "eq.gains")
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: UserEqualizerProcessor.changedNotification, object: nil)
    }
}
