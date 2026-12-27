import SwiftUI

/// 音效与专业调节: preset cards by category + 10-band EQ (vertical
/// sliders) + preamp, applied live (UserEqualizerProcessor).
struct EqualizerSettingsPage: View {
    @AppStorage("eq.enabled") private var enabled = false
    @AppStorage("eq.preamp") private var preamp = 0.0
    @AppStorage("eq.presetName") private var presetName = ""
    @State private var gains: [Double] = UserEqualizerProcessor.gains.map(Double.init)
    @State private var category = "苹果精调"
    @State private var customPresets: [String: [Double]] =
        (UserDefaults.standard.dictionary(forKey: "eq.customPresets") as? [String: [Double]]) ?? [:]
    @State private var savingName = ""
    @State private var showsSave = false

    private static let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private struct Preset: Identifiable {
        let name: String; let detail: String; let gains: [Double]; let preamp: Double
        var id: String { name }
    }
    private static let catalog: [(String, [Preset])] = [
        ("苹果精调", [
            .init(name: "苹果母带 Hi-Fi", detail: "瞬态解析 + 空气声场，全频均衡", gains: [2, 2, 1, 0, 0, 1, 2, 3, 3, 2], preamp: -2),
            .init(name: "哈曼 2019 旗舰参考", detail: "哈曼目标曲线，三频均衡耐听", gains: [4, 3, 2, 0, -1, 0, 1, 2, 1, 0], preamp: -3),
            .init(name: "iPhone 外放越级增强", detail: "虚拟低潜 + 抑制耳中高频", gains: [5, 4, 2, 0, -2, -3, -2, 0, 2, 3], preamp: -3),
            .init(name: "MacBook 澎湃桌面", detail: "超宽横向声场与弹性低频", gains: [3, 3, 1, 0, -1, 0, 1, 2, 3, 2], preamp: -2),
            .init(name: "AirPods 空间母带", detail: "环绕定位 + 耳道补偿 + 空气感", gains: [3, 2, 1, 0, 0, 1, 2, 3, 4, 3], preamp: -3),
            .init(name: "纯正黑胶胆机母带", detail: "温润中低频密度，丝滑久听不累", gains: [3, 3, 2, 1, 0, -1, -1, 0, 1, 0], preamp: -2),
            .init(name: "AirPods Pro 母带", detail: "入耳动圈低潜与清晰临场", gains: [4, 3, 2, 1, 0, 1, 2, 2, 3, 2], preamp: -3),
        ]),
        ("音质增强", [
            .init(name: "流行", detail: "人声靠前，低频有弹性", gains: [-1, 2, 4, 3, 1, -1, -2, -1, 2, 3], preamp: -2),
            .init(name: "摇滚", detail: "鼓点与电吉他冲击力", gains: [4, 3, 1, -1, -2, -1, 1, 3, 4, 5], preamp: -3),
            .init(name: "爵士", detail: "铜管与低音提琴质感", gains: [3, 2, 1, 2, -1, -1, 0, 1, 3, 4], preamp: -2),
            .init(name: "古典", detail: "弦乐空气感与厅堂感", gains: [4, 3, 2, 1, -1, -1, 0, 2, 3, 4], preamp: -2),
            .init(name: "人声", detail: "突出中频人声细节", gains: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1], preamp: -2),
            .init(name: "低音增强", detail: "下潜与量感拉满", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0], preamp: -4),
            .init(name: "高音增强", detail: "明亮通透，细节突出", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6], preamp: -3),
        ]),
        ("空间环绕", [
            .init(name: "空间环绕", detail: "声场拉宽，包围感增强", gains: [2, 1, 0, -1, -2, -1, 1, 3, 4, 3], preamp: -2),
            .init(name: "演唱会现场", detail: "现场混响感与人群氛围", gains: [3, 2, 1, 0, -1, 0, 1, 2, 2, 1], preamp: -2),
            .init(name: "影院模式", detail: "低频震撼，对白清晰", gains: [5, 4, 2, 1, 2, 3, 2, 1, 2, 2], preamp: -3),
        ]),
        ("声学", [
            .init(name: "平坦参考", detail: "原声直通，不做修饰", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], preamp: 0),
            .init(name: "哈曼目标", detail: "AutoEq 哈曼曲线近似", gains: [4, 3, 2, 0, -1, 0, 1, 2, 1, 0], preamp: -3),
            .init(name: "暖声", detail: "中低频饱满，高频柔和", gains: [3, 3, 2, 1, 0, 0, -1, -2, -2, -3], preamp: -2),
        ]),
    ]

    var body: some View {
        SettingsPageForm {
            Section {
                Toggle(isOn: $enabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("专业音效引擎")
                        Text(enabled ? "已开启 · 实时处理" : "当前直通原声播放 · 零额外 CPU / 耗电")
                            .font(.appText(.footnote)).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: enabled) { _ in notify() }
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.catalog, id: \.0) { entry in
                            Button(entry.0) { category = entry.0 }
                                .buttonStyle(.borderedProminent)
                                .tint(category == entry.0 ? .red : .gray.opacity(0.35))
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(presets) { preset in
                        Button { apply(preset) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.name).font(.appText(.subheadline, weight: .semibold))
                                    .foregroundStyle(presetName == preset.name ? .red : .primary)
                                Text(preset.detail).font(.appText(.caption))
                                    .foregroundStyle(.secondary).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !customPresets.isEmpty {
                    ForEach(customPresets.keys.sorted(), id: \.self) { name in
                        Button {
                            gains = customPresets[name] ?? gains
                            presetName = name; enabled = true; save()
                        } label: { Label(name, systemImage: "person.crop.circle") }
                    }
                    .onDelete { offsets in
                        for name in offsets.map({ customPresets.keys.sorted()[$0] }) {
                            customPresets.removeValue(forKey: name)
                        }
                        UserDefaults.standard.set(customPresets, forKey: "eq.customPresets")
                    }
                }
                Button("恢复原声", role: .destructive) {
                    gains = Array(repeating: 0, count: 10); preamp = 0
                    presetName = ""; enabled = false; save()
                }
            } header: {
                Text("音效预设")
            }
            Section {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(gains.indices, id: \.self) { index in
                        VStack(spacing: 4) {
                            Text(String(format: "%+.0f", gains[index]))
                                .font(.appText(.caption2)).foregroundStyle(.secondary)
                            Slider(value: $gains[index], in: -12...12, step: 0.5)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 130, height: 28)
                                .onChange(of: gains[index]) { _ in presetName = ""; save() }
                            Text(Self.labels[index])
                                .font(.appText(.caption2)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 190)
                HStack {
                    Text("前级增益").font(.appText(.footnote))
                    Slider(value: $preamp, in: -12...12, step: 0.5)
                        .onChange(of: preamp) { _ in notify() }
                    Text(String(format: "%+.1f dB", preamp))
                        .font(.appText(.footnote)).foregroundStyle(.secondary)
                }
                Button("保存为预设") { showsSave = true }
            } header: {
                Text("10 段专业均衡器 (EQ)")
            } footer: {
                Text("调节立即作用于正在播放的歌曲，±12 dB。增益过高可能破音，可降低前级增益补偿。")
            }
        }
        .settingsPageTitle("音效与专业调节")
        .alert("保存为预设", isPresented: $showsSave) {
            TextField("预设名称", text: $savingName)
            Button("取消", role: .cancel) { savingName = "" }
            Button("保存") {
                let name = savingName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    customPresets[name] = gains; presetName = name
                    UserDefaults.standard.set(customPresets, forKey: "eq.customPresets")
                }
                savingName = ""
            }
        }
    }

    private var presets: [Preset] {
        Self.catalog.first { $0.0 == category }?.1 ?? []
    }

    private func apply(_ preset: Preset) {
        gains = preset.gains; preamp = preset.preamp
        presetName = preset.name; enabled = true; save()
    }

    private func save() {
        UserDefaults.standard.set(gains, forKey: "eq.gains")
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: UserEqualizerProcessor.changedNotification, object: nil)
    }
}
