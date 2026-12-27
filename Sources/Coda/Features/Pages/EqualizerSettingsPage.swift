import SwiftUI

/// 音效与专业调节: preset cards by category + 10-band EQ (vertical
/// sliders) + preamp, applied live (UserEqualizerProcessor).
struct EqualizerSettingsPage: View {
    @AppStorage("eq.enabled") private var enabled = false
    @AppStorage("eq.preamp") private var preamp = 0.0
    @AppStorage("eq.presetName") private var presetName = ""
    @State private var gains: [Double] = UserEqualizerProcessor.gains.map(Double.init)
    @State private var category = "苹果精调"
    @State private var selectedName = UserDefaults.standard.string(forKey: "eq.presetName") ?? ""
    @State private var customPresets: [String: [Double]] =
        (UserDefaults.standard.dictionary(forKey: "eq.customPresets") as? [String: [Double]]) ?? [:]
    @State private var savingName = ""
    @State private var showsSave = false

    private static let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private struct Preset: Identifiable {
        let name: String; let detail: String; let gains: [Double]; let preamp: Double
        var reverb: String = "off"; var wet: Double = 0; var width: Double = 1
        var bass: Double = 0; var exciter: Double = 0; var tube: Double = 0; var depth: Double = 0
        var spatial: String = "off"; var transient: Double = 0; var dynamics: String = "off"
        var id: String { name }
    }
    private static let catalog: [(String, [Preset])] = [
        ("苹果精调", [
            .init(name: "苹果母带 Hi-Fi", detail: "母带瞬态解析 + 胆机微谐波 + M/S 空气声场，全频段通透越级", gains: [1.8, 2.0, 0.8, -0.8, 0.0, 0.8, 1.8, 2.5, 3.0, 3.2], preamp: -1.6, reverb: "off", wet: 0.0, width: 1.18, bass: 0.22, exciter: 0.24, tube: 0.22, depth: 0.3, spatial: "wideStage", transient: 0.42, dynamics: "balanced"),
            .init(name: "哈曼 2019 旗舰参考", detail: "基于 AutoEq 哈曼目标声学曲线，三频均衡耐听、结像精准", gains: [2.6, 2.2, 0.4, -1.5, -0.4, 0.6, 1.8, 2.6, 3.0, 2.4], preamp: -1.8, reverb: "off", wet: 0.0, width: 1.12, bass: 0.22, exciter: 0.26, tube: 0.12, depth: 0.22, spatial: "wideStage", transient: 0.35, dynamics: "off"),
            .init(name: "iPhone 外放越级增强", detail: "心理声学虚拟低潜 + 抑刺耳中高频，让手机小扬声器听出饱满厚度", gains: [-1.5, 2.6, 4.0, 1.5, -0.5, 0.8, 1.8, -1.0, 2.2, 2.8], preamp: -2.0, reverb: "off", wet: 0.0, width: 1.24, bass: 0.58, exciter: 0.22, tube: 0.26, depth: 0.32, spatial: "wideStage", transient: 0.4, dynamics: "punch"),
            .init(name: "MacBook 澎湃桌面声场", detail: "释放 Mac 立体声扬声器超宽横向声场与弹性低频，桌面听歌临场感拉满", gains: [2.5, 3.5, 1.8, -0.8, -0.4, 0.5, 1.6, 2.4, 3.0, 3.2], preamp: -2.0, reverb: "studio", wet: 8.0, width: 1.44, bass: 0.36, exciter: 0.28, tube: 0.18, depth: 0.48, spatial: "wideStage", transient: 0.36, dynamics: "balanced"),
            .init(name: "AirPods 空间母带", detail: "脱头环绕定位 + 哈曼耳道补偿 + 细腻空气感，耳机党质感飙升", gains: [2.4, 2.2, 0.6, -1.4, 0.0, 1.0, 2.2, 3.0, 3.4, 3.0], preamp: -2.0, reverb: "studio", wet: 10.0, width: 1.32, bass: 0.24, exciter: 0.3, tube: 0.2, depth: 0.52, spatial: "surround3D", transient: 0.44, dynamics: "balanced"),
            .init(name: "纯正黑胶胆机母带", detail: "偶次电子管模拟饱和 + 温润中低频密度，丝滑久听不累", gains: [2.4, 3.2, 2.4, 1.5, 0.8, 0.6, 0.2, -0.8, -1.2, -1.6], preamp: -1.8, reverb: "studio", wet: 10.0, width: 1.1, bass: 0.32, exciter: 0.08, tube: 0.68, depth: 0.18, spatial: "wideStage", transient: 0.18, dynamics: "balanced"),
            .init(name: "AirPods Pro 母带", detail: "针对入耳动圈优化 45Hz 下潜与清晰临场，自然交叉馈送", gains: [2.4, 1.4, -0.4, -0.8, 0.2, 0.8, 1.8, 2.2, 1.4, 1.8], preamp: -2.4, reverb: "off", wet: 0.0, width: 1.08, bass: 0.18, exciter: 0.2, tube: 0, depth: 0.22, spatial: "wideStage", transient: 0, dynamics: "off"),
        ]),
        ("音质增强", [
            .init(name: "原声直通", detail: "关闭音效处理，零额外开销直通输出", gains: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], preamp: 0.0, reverb: "off", wet: 0.0, width: 1.0, bass: 0.0, exciter: 0.0, tube: 0.0, depth: 0.0, spatial: "off", transient: 0.0, dynamics: "off"),
            .init(name: "清澈人声", detail: "突出 1K–4K 人声核心频段，削减浑浊低中频", gains: [-1.5, -1.0, -1.0, -1.5, 0.5, 2.5, 4.0, 3.8, 2.0, 1.0], preamp: -1.5, reverb: "off", wet: 0.0, width: 0.96, bass: 0.0, exciter: 0.25, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "balanced"),
            .init(name: "澎湃重低音", detail: "深潜超低频 + 谐波低音激励，防爆音不糊人声", gains: [6.5, 5.8, 3.8, 1.2, -0.5, -0.5, 0.5, 1.2, 1.8, 1.5], preamp: -3.0, reverb: "off", wet: 0.0, width: 1.08, bass: 0.55, exciter: 0.12, tube: 0, depth: 0.2, spatial: "wideStage", transient: 0, dynamics: "punch"),
            .init(name: "晶莹高音", detail: "增强高频空气感与器乐泛音，通透不刺耳", gains: [0.0, 0.0, -0.5, -0.5, 0.0, 0.8, 2.0, 3.8, 5.2, 5.8], preamp: -2.0, reverb: "off", wet: 0.0, width: 1.12, bass: 0.0, exciter: 0.45, tube: 0, depth: 0.25, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "Hi-Fi 细节解析", detail: "高解析微调曲线，还原器乐分离度与瞬态细节", gains: [1.5, 1.8, 0.8, -0.8, 0.2, 0.8, 1.8, 2.6, 3.2, 3.5], preamp: -1.5, reverb: "off", wet: 0.0, width: 1.15, bass: 0.15, exciter: 0.35, tube: 0, depth: 0.28, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "温暖胆机", detail: "醇厚中低频与柔顺高频，模拟黑胶/电子管听感", gains: [2.0, 3.0, 2.5, 1.8, 1.0, 0.5, -0.5, -1.2, -1.8, -2.2], preamp: -1.5, reverb: "studio", wet: 8.0, width: 1.04, bass: 0.28, exciter: 0.0, tube: 0.48, depth: 0.0, spatial: "off", transient: 0.12, dynamics: "balanced"),
            .init(name: "深夜等响度细节增强", detail: "Fletcher-Munson 等响度补偿，15% 小音量下也能听清饱满低频与人声细节", gains: [3.6, 3.0, 1.4, 0.0, -0.4, 0.6, 1.5, 2.0, 2.6, 2.2], preamp: -1.8, reverb: "off", wet: 0.0, width: 1.08, bass: 0.26, exciter: 0.18, tube: 0.26, depth: 0.16, spatial: "wideStage", transient: 0.3, dynamics: "night"),
            .init(name: "胆机真空管暖声", detail: "模拟电子管偶次谐波润泽，人声醇厚顺滑极耐听", gains: [1.8, 2.2, 1.5, 0.6, 0.2, 0.4, -0.4, -0.8, 0.6, -0.6], preamp: -2.0, reverb: "off", wet: 0.0, width: 1.04, bass: 0.14, exciter: 0.08, tube: 0.42, depth: 0.0, spatial: "off", transient: 0.05, dynamics: "balanced"),
            .init(name: "深夜轻眠柔音", detail: "柔和动态平衡与齿音柔化，夜间低音量听歌清晰不刺耳", gains: [1.6, 1.4, 0.6, 0.2, 0.0, -0.6, -1.6, -2.6, -2.2, -1.8], preamp: -1.5, reverb: "off", wet: 0.0, width: 0.96, bass: 0.1, exciter: 0.0, tube: 0.18, depth: 0.0, spatial: "off", transient: 0.0, dynamics: "night"),
        ]),
        ("空间环绕", [
            .init(name: "宽广声场", detail: "M/S 立体声场扩展，器乐横向定位更开阔", gains: [1.0, 1.2, 0.5, -0.5, 0.0, 0.5, 1.5, 2.0, 2.5, 2.2], preamp: -1.5, reverb: "studio", wet: 10.0, width: 1.48, bass: 0.12, exciter: 0.2, tube: 0, depth: 0.55, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "3D 空间环绕", detail: "双耳时差微延迟 + 立体声环绕包覆感", gains: [2.2, 2.5, 1.2, -0.8, 0.0, 0.8, 2.0, 2.5, 3.0, 2.6], preamp: -2.0, reverb: "concertHall", wet: 18.0, width: 1.42, bass: 0.2, exciter: 0.22, tube: 0, depth: 0.65, spatial: "surround3D", transient: 0, dynamics: "balanced"),
            .init(name: "8D 环绕漫游", detail: "声像围绕头部平滑旋转，配合耳机体验最佳", gains: [2.0, 2.2, 1.0, -0.5, 0.0, 0.6, 1.8, 2.2, 2.8, 2.4], preamp: -2.0, reverb: "concertHall", wet: 22.0, width: 1.35, bass: 0.18, exciter: 0.2, tube: 0, depth: 0.85, spatial: "orbital8D", transient: 0, dynamics: "off"),
            .init(name: "影院全景声", detail: "宽银幕环绕纵深与强劲低频下潜，适合 OST 与大片原声", gains: [4.5, 4.0, 2.0, -0.5, 0.2, 1.5, 2.2, 2.0, 2.5, 2.0], preamp: -2.5, reverb: "cinema", wet: 24.0, width: 1.55, bass: 0.35, exciter: 0.18, tube: 0, depth: 0.72, spatial: "cinemaWide", transient: 0, dynamics: "punch"),
        ]),
        ("声学环境", [
            .init(name: "维也纳音乐厅", detail: "自然优雅的大厅堂残响，适合交响与抒情现场", gains: [1.5, 1.2, 0.5, 0.0, 0.2, 0.8, 1.5, 2.2, 2.8, 2.2], preamp: -1.5, reverb: "concertHall", wet: 30.0, width: 1.28, bass: 0.1, exciter: 0.15, tube: 0, depth: 0.4, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "专业录音棚", detail: "紧致干爽的近场监听反射，突出人声与乐器质感", gains: [0.5, 0.8, 0.2, -0.5, 0.5, 1.2, 1.8, 1.5, 1.2, 1.0], preamp: -1.0, reverb: "studio", wet: 14.0, width: 1.05, bass: 0.08, exciter: 0.18, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "balanced"),
            .init(name: "Live 演唱会", detail: "宏大体育馆空间临场感，鼓点与人声充满张力", gains: [3.2, 3.0, 1.5, -0.8, 0.5, 1.8, 2.8, 3.2, 2.8, 2.0], preamp: -2.2, reverb: "liveArena", wet: 34.0, width: 1.38, bass: 0.28, exciter: 0.25, tube: 0, depth: 0.5, spatial: "surround3D", transient: 0, dynamics: "punch"),
            .init(name: "爵士小酒馆", detail: "木质亲密小空间混响，低音贝斯温暖、铜管顺滑", gains: [1.8, 2.4, 1.5, 0.8, -0.5, 0.6, 1.4, 1.8, 1.2, 0.5], preamp: -1.2, reverb: "jazzClub", wet: 22.0, width: 1.14, bass: 0.15, exciter: 0.1, tube: 0, depth: 0.25, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "空灵大教堂", detail: "绵长圣洁的厅堂长混响，适合合唱与纯音乐", gains: [0.5, 0.5, 0.0, -0.5, 0.2, 1.0, 1.8, 2.5, 3.0, 2.5], preamp: -1.8, reverb: "cathedral", wet: 42.0, width: 1.35, bass: 0.0, exciter: 0.2, tube: 0, depth: 0.5, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "LiveHouse 零距离现场", detail: "近场鼓点瞬态冲击 + 温暖舞台模拟染色，仿佛站在第一排听乐队演现场", gains: [3.2, 3.0, 1.6, -0.8, 0.2, 1.4, 2.4, 2.8, 2.4, 1.8], preamp: -2.2, reverb: "jazzClub", wet: 20.0, width: 1.3, bass: 0.38, exciter: 0.22, tube: 0.3, depth: 0.42, spatial: "surround3D", transient: 0.52, dynamics: "punch"),
            .init(name: "Livehouse 现场冲击", detail: "紧凑弹性鼓点冲击配合小舞台空间声场，现场张力十足", gains: [3.2, 2.4, 0.6, -0.8, 0.2, 1.2, 1.8, 1.4, 2.0, 1.6], preamp: -3.2, reverb: "jazzClub", wet: 12.0, width: 1.18, bass: 0.36, exciter: 0.24, tube: 0, depth: 0.34, spatial: "wideStage", transient: 0.28, dynamics: "punch"),
        ]),
        ("曲风专属", [
            .init(name: "流行 Pop", detail: "微微笑曲线，节奏明快、人声贴耳耐听", gains: [1.5, 2.5, 1.8, 0.0, -0.8, 0.5, 2.0, 2.8, 2.2, 1.5], preamp: -1.5, reverb: "off", wet: 0.0, width: 1.08, bass: 0.18, exciter: 0.18, tube: 0, depth: 0.15, spatial: "wideStage", transient: 0, dynamics: "balanced"),
            .init(name: "摇滚 Rock", detail: "强化电吉他中高频冲劲与底鼓弹性", gains: [4.0, 3.2, 1.5, -1.0, -1.5, 0.8, 2.8, 4.0, 3.5, 2.5], preamp: -2.2, reverb: "studio", wet: 10.0, width: 1.18, bass: 0.26, exciter: 0.28, tube: 0, depth: 0.22, spatial: "wideStage", transient: 0, dynamics: "punch"),
            .init(name: "电子 EDM", detail: "强力 Sub-Bass 下潜 + 合成器高频亮度与超宽声场", gains: [5.5, 5.0, 2.5, -1.2, -1.0, 0.5, 2.0, 3.5, 4.5, 4.0], preamp: -2.8, reverb: "off", wet: 0.0, width: 1.32, bass: 0.45, exciter: 0.32, tube: 0, depth: 0.45, spatial: "wideStage", transient: 0, dynamics: "punch"),
            .init(name: "民谣 Acoustic", detail: "突出木吉他拨弦质感与自然人声呼吸感", gains: [-0.5, 0.8, 1.5, 0.5, 0.8, 1.8, 2.5, 3.0, 2.5, 1.8], preamp: -1.2, reverb: "studio", wet: 12.0, width: 1.06, bass: 0.0, exciter: 0.22, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "off"),
            .init(name: "古典 Classical", detail: "保留完整自然动态，弦乐丝滑、声场层次分明", gains: [1.5, 1.2, 0.5, 0.2, 0.0, 0.2, 1.0, 2.0, 2.8, 3.0], preamp: -1.2, reverb: "concertHall", wet: 18.0, width: 1.22, bass: 0.0, exciter: 0.15, tube: 0, depth: 0.3, spatial: "wideStage", transient: 0, dynamics: "off"),
            .init(name: "说唱 Hip-Hop", detail: "808 鼓点扎实有力，同时保持人声咬字清晰", gains: [5.0, 4.8, 2.8, 0.5, -1.0, 1.0, 2.4, 2.2, 1.8, 2.0], preamp: -2.5, reverb: "off", wet: 0.0, width: 1.06, bass: 0.42, exciter: 0.18, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "punch"),
            .init(name: "ACG / 日系女声", detail: "清亮甜美女声与清脆高频乐器，不闷不刺", gains: [1.0, 1.5, 0.5, -1.0, 0.5, 1.8, 3.2, 3.5, 3.8, 3.2], preamp: -1.8, reverb: "studio", wet: 8.0, width: 1.12, bass: 0.1, exciter: 0.3, tube: 0, depth: 0.2, spatial: "wideStage", transient: 0, dynamics: "balanced"),
            .init(name: "轻音乐 / 夜间助眠", detail: "柔化尖锐高频并压缩突发动态，轻柔舒缓", gains: [0.5, 1.0, 1.0, 0.8, 0.5, 0.0, -1.2, -2.5, -3.5, -4.0], preamp: -1.0, reverb: "studio", wet: 12.0, width: 0.94, bass: 0.0, exciter: 0.0, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "night"),
            .init(name: "近场人声", detail: "削减低中频遮蔽，突出咬字，保留原始空间", gains: [-2.2, -1.1, -0.8, -1.7, -0.8, 0.6, 1.7, 1.0, -0.3, 0.5], preamp: -2.1, reverb: "off", wet: 0.0, width: 0.96, bass: 0.0, exciter: 0.07, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "off"),
            .init(name: "夜航座舱", detail: "收紧轰鸣低频，保持中频稳定，适合低音量车载播放", gains: [-2.8, -1.2, -0.8, -0.6, 0.0, 1.0, 1.6, 0.3, -0.8, -1.1], preamp: -4.2, reverb: "off", wet: 0.0, width: 1.0, bass: 0.05, exciter: 0.0, tube: 0, depth: 0.0, spatial: "off", transient: 0, dynamics: "balanced"),
            .init(name: "木质小厅", detail: "为原声乐器增添轻微早反射与通透感", gains: [-1.5, -0.5, 0.7, 0.3, -0.9, 0.1, 0.9, 0.4, 1.2, 1.0], preamp: -2.5, reverb: "jazzClub", wet: 6.0, width: 1.08, bass: 0.0, exciter: 0.08, tube: 0, depth: 0.14, spatial: "wideStage", transient: 0, dynamics: "off"),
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
                            Button { withAnimation(.snappy) { category = entry.0 } } label: {
                                Text(entry.0)
                                    .font(.appText(.subheadline, weight: .semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .foregroundStyle(category == entry.0 ? .white : .primary)
                                    .background(category == entry.0 ? Color.red : Color.secondary.opacity(0.15),
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(presets) { preset in
                        // onTapGesture, not Button: inside the Form the first
                        // Button tap only focused the row, needing two taps.
                        Group {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    Text(preset.name).font(.appText(.subheadline, weight: .semibold))
                                        .foregroundStyle(selectedName == preset.name ? .red : .primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    if selectedName == preset.name {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.red)
                                    }
                                }
                                Text(preset.detail).font(.appText(.caption))
                                    .foregroundStyle(.secondary).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                            .padding(10)
                            .background(selectedName == preset.name
                                            ? Color.red.opacity(0.10)
                                            : Color.secondary.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(selectedName == preset.name
                                                    ? Color.red.opacity(0.55) : .clear,
                                                  lineWidth: 1.2)
                            )
                            .animation(.snappy, value: selectedName)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { apply(preset) }
                    }
                }
                if !customPresets.isEmpty {
                    ForEach(customPresets.keys.sorted(), id: \.self) { name in
                        Button {
                            gains = customPresets[name] ?? gains
                            presetName = name; selectedName = name; enabled = true; save()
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
                    presetName = ""; selectedName = ""; enabled = false; save()
                }
            } header: {
                Text("音效预设")
            }
            Section {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(gains.indices, id: \.self) { index in
                        VStack(spacing: 4) {
                            Text(String(format: "%+.0f", gains[index]))
                                .font(.appText(.caption2, weight: .semibold))
                                .foregroundStyle(gains[index] == 0 ? Color.secondary : Color.red)
                            Slider(value: $gains[index], in: -12...12, step: 0.5)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 130, height: 28)
                                .onChange(of: gains[index]) { _ in presetName = ""; selectedName = ""; save() }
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
        let defaults = UserDefaults.standard
        defaults.set(preset.reverb, forKey: "eq.reverbKind")
        defaults.set(preset.wet, forKey: "eq.reverbWet")
        defaults.set(preset.width, forKey: "eq.stereoWidth")
        defaults.set(preset.bass, forKey: "eq.bassPunch")
        defaults.set(preset.exciter, forKey: "eq.exciter")
        defaults.set(preset.tube, forKey: "eq.tubeWarmth")
        defaults.set(preset.depth, forKey: "eq.spatialDepth")
        defaults.set(preset.spatial, forKey: "eq.spatialMode")
        defaults.set(preset.transient, forKey: "eq.transientClarity")
        defaults.set(preset.dynamics, forKey: "eq.dynamicsMode")
        presetName = preset.name; selectedName = preset.name; enabled = true; save()
    }

    private func save() {
        UserDefaults.standard.set(gains, forKey: "eq.gains")
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: UserEqualizerProcessor.changedNotification, object: nil)
    }
}
