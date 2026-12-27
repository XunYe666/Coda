import PhotosUI
import SwiftUI

/// A second-level settings page. Pushed as `Destination.settings(_:)` on every
/// platform: the main column's stack on Mac and iPad, the sheet's own on iPhone.
enum SettingsPage: Hashable {
    /// Theme and device behavior on iOS; theme and desktop lyrics on Mac.
    case general
    #if os(macOS)
    case shortcuts
    #endif
    #if os(iOS)
    /// Player presentation style (original / NetEase vinyl), iPhone only.
    case playerInterface
    #endif
    /// Liquid Glass concentration slider.
    case glassOpacity
    /// Imported custom font selection.
    case font
    /// 「我的」 header background photo.
    case mineBackground
    case autoMix
    /// 音源优选: source mode, quality preference, current song's sources.
    case playbackSource
    case equalizer
    case homePlatform
    case customSources
    case plugins
    case storage
    case sync
    case runLog
    case about
    case licenses
}

/// The settings root: account management in place, everything else one level down.
struct SettingsView: View {
    @StateObject private var accountsPresentation = MusicAccountsPresentation()
    #if os(iOS)
    /// Edit mode for the Form, read by the account cards.
    @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        // The login sheet hangs off this plain container, not the Form: a sheet on
        // the Form is rebuilt when iOS snapshots the app on the way to the
        // background, which reset a QR login the user was scanning elsewhere.
        VStack(spacing: 0) {
            settingsForm
                .accessibilityIdentifier("settingsForm")
        }
        .modifier(MusicAccountsPresenter(presentation: accountsPresentation))
    }

    private var settingsForm: some View {
        SettingsPageForm {
            MusicAccountsSection(presentation: accountsPresentation)

            Section {
                #if os(macOS)
                SettingsPageLink(page: .general, title: "外观", systemImage: "paintbrush")
                SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
                #else
                SettingsPageLink(page: .general, title: "通用", systemImage: "gearshape")
                PlayerInterfaceSettingsLink()
                #endif
                GlassOpacitySettingsLink()
                FontSettingsLink()
                MineBackgroundSettingsLink()
                AutoMixSettingsLink()
            }

            Section {
                SettingsPageLink(page: .playbackSource, title: "音源优选", systemImage: "waveform")
                SettingsPageLink(page: .equalizer, title: "音效", systemImage: "slider.horizontal.3")
                SettingsPageLink(page: .homePlatform, title: "首页平台", systemImage: "house")
                SettingsPageLink(page: .customSources, title: "自定义源管理", systemImage: "waveform.badge.plus")
                PluginsSettingsLink()
            }

            Section {
                SettingsPageLink(page: .storage, title: "存储空间", systemImage: "internaldrive")
                SyncSettingsLink()
            }

            Section {
                SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle")
                SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
            }
        }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        // Leaving settings ends any reordering.
        .onDisappear { SettingsReordering.shared.target = nil }
    }
}

/// The page behind `Destination.settings(_:)`.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .general: GeneralSettingsPage()
        #if os(macOS)
        case .shortcuts: ShortcutSettingsView()
        #endif
        #if os(iOS)
        case .playerInterface: PlayerInterfaceSettingsPage()
        #endif
        case .glassOpacity: GlassOpacitySettingsPage()
        case .font: FontSettingsPage()
        case .mineBackground: MineBackgroundSettingsPage()
        case .autoMix: AutoMixSettingsPage()
        case .playbackSource: PlaybackSourceSettingsPage()
        case .equalizer: EqualizerSettingsPage()
        case .homePlatform: HomePlatformSettingsPage()
        case .customSources: CustomSourcesSettingsPage()
        case .plugins: PluginsView()
        case .storage: StorageSettingsPage()
        case .sync: SyncSettingsPage()
        case .runLog: RunLogView()
        case .about: AboutSettingsPage()
        case .licenses: OpenSourceLicensesView()
        }
    }
}

// MARK: - Root rows

/// A root row that opens a settings page, with an optional state on the trailing side.
struct SettingsPageLink<Status: View>: View {
    let page: SettingsPage
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder var status: Status

    var body: some View {
        NavigationLink(value: Destination.settings(page)) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                status.foregroundStyle(.secondary)
            }
        }
        .pageFormNavigationRow()
    }
}

extension SettingsPageLink where Status == EmptyView {
    init(page: SettingsPage, title: LocalizedStringKey, systemImage: String) {
        self.init(page: page, title: title, systemImage: systemImage) { EmptyView() }
    }
}


/// 音源优选 in Settings: the source mode and quality preference, plus the
/// full per-song source comparison for whatever is playing. The player's
/// quality badge opens 音质切换 instead.
private struct PlaybackSourceSettingsPage: View {
    @ObservedObject private var player = PlayerService.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var customSources = CustomSourceStore.shared

    var body: some View {
        SettingsPageForm {
            if customSources.hasEnabledSources || settings.playbackSourceMode == .custom {
                PlaybackSourceModeSection()
            }
            PlaybackQualitySection()
            Section {
                Toggle(isOn: $settings.stallAutoSwitch) {
                    Label("卡顿自动换源", systemImage: "arrow.triangle.2.circlepath")
                }
                if settings.stallAutoSwitch {
                    Stepper(value: $settings.stallSwitchCount, in: 2...5) {
                        HStack {
                            Text("连续卡顿触发次数")
                            Spacer()
                            Text("\(settings.stallSwitchCount) 次").foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("30 秒内连续卡顿达到次数时，自动切到你的自定义音源；已在自定义音源时降一档音质。")
            }
            Section {
                HStack {
                    Label("预加载下一首", systemImage: "forward.fill")
                    Spacer()
                    Text(settings.preloadNextPercent == 0 ? "关闭" : "播放到 \(settings.preloadNextPercent)%")
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(settings.preloadNextPercent) },
                    set: { settings.preloadNextPercent = Int(($0 / 5).rounded()) * 5 }
                ), in: 0...95, step: 5)
            } footer: {
                Text("当前歌曲播放到这个进度时，提前把下一首加载进缓存，切歌不用等。0% 为关闭。需要歌曲缓存开启。")
            }
            Section {
                if let track = player.currentTrack {
                    Button {
                        MeteredDownloadCenter.shared.playbackSourceRequest =
                            DownloadSourceRequest(track: track)
                    } label: {
                        Label("当前歌曲的音源优选", systemImage: "waveform")
                    }
                    Text(track.name)
                        .font(.appText(.footnote))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("没有正在播放的歌曲")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("比对本地文件、各已启用平台与自定义音源，切换到音质最高的一个，只影响当前歌曲。播放器里点音质只切换音质。")
            }
        }
        .settingsPageTitle("音源优选")
    }
}

private struct MineBackgroundSettingsLink: View {
    @ObservedObject private var backgroundStore = MineHeaderBackgroundStore.shared

    var body: some View {
        SettingsPageLink(page: .mineBackground, title: "我的页背景", systemImage: "photo") {
            Text(backgroundStore.image == nil ? "默认" : "自定义")
        }
    }
}

/// Pick the photo behind the 「我的」 header, or restore the grey gradient.
private struct MineBackgroundSettingsPage: View {
    @ObservedObject private var backgroundStore = MineHeaderBackgroundStore.shared
    @State private var showsPicker = false
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        SettingsPageForm {
            Section {
                if let image = backgroundStore.image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 160)
                        .clipped()
                        .listRowInsets(EdgeInsets())
                }
                Button {
                    showsPicker = true
                } label: {
                    Label("更换背景图", systemImage: "photo")
                }
                if backgroundStore.image != nil {
                    Button(role: .destructive) {
                        backgroundStore.remove()
                    } label: {
                        Label("恢复默认背景", systemImage: "arrow.counterclockwise")
                    }
                }
            } footer: {
                Text("背景图铺满「我的」页头部并覆盖状态栏。")
            }
        }
        .settingsPageTitle("我的页背景")
        .photosPicker(isPresented: $showsPicker,
                      selection: $pickerItem,
                      matching: .images)
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    backgroundStore.save(data)
                }
                pickerItem = nil
            }
        }
    }
}

private struct GlassOpacitySettingsLink: View {
    @AppStorage(GlassSurfaceStyle.opacityStorageKey)
    private var glassOpacity = GlassSurfaceStyle.defaultOpacity

    var body: some View {
        SettingsPageLink(page: .glassOpacity, title: "液态玻璃", systemImage: "circle.lefthalf.filled") {
            Text(GlassSurfaceStyle.percentText(glassOpacity))
                .monospacedDigit()
        }
    }
}

/// Liquid Glass concentration: 0% is pure clear glass, 60% frosted.
/// Saved as it drags; every floating glass surface restyles at once.
private struct GlassOpacitySettingsPage: View {
    @AppStorage(GlassSurfaceStyle.opacityStorageKey)
    private var glassOpacity = GlassSurfaceStyle.defaultOpacity

    var body: some View {
        SettingsPageForm {
            Section {
                preview
                    .listRowInsets(EdgeInsets())
            }

            Section {
                VStack(spacing: 8) {
                    HStack {
                        Text("浓度")
                        Spacer()
                        Text(GlassSurfaceStyle.percentText(glassOpacity))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    HStack(spacing: 12) {
                        Text("清透")
                            .font(.appText(.footnote))
                            .foregroundStyle(.secondary)
                        Slider(value: $glassOpacity,
                               in: GlassSurfaceStyle.opacityRange, step: 0.01)
                            .accessibilityLabel("液态玻璃浓度")
                            .accessibilityValue(GlassSurfaceStyle.percentText(glassOpacity))
                        Text("磨砂")
                            .font(.appText(.footnote))
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("作用于底栏、播放条等浮动玻璃的染色深浅，拖动即时生效。")
            }

            Section {
                Button("恢复默认") {
                    glassOpacity = GlassSurfaceStyle.defaultOpacity
                }
                .disabled(abs(glassOpacity - GlassSurfaceStyle.defaultOpacity) < 0.0001)
            }
        }
        .settingsPageTitle("液态玻璃")
    }

    /// Live preview: the same compatGlass the chrome uses, over a
    /// colorful backdrop so the concentration is easy to judge.
    private var preview: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent, .orange, .purple],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "music.note")
                    Text("浮动玻璃预览")
                        .font(.appText(.subheadline, weight: .medium))
                }
                .padding(.horizontal, 18)
                .frame(height: 44)
                .compatGlass(interactive: true, in: Capsule())

                HStack(spacing: 18) {
                    ForEach(["backward.fill", "play.fill", "forward.fill"], id: \.self) { symbol in
                        Image(systemName: symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .compatGlass(interactive: true, in: Circle())
                    }
                }
            }
            .foregroundStyle(.primary)
            .padding(.vertical, 26)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("液态玻璃预览，浓度 \(GlassSurfaceStyle.percentText(glassOpacity))")
    }
}

private struct FontSettingsLink: View {
    @ObservedObject private var fontManager = FontManager.shared

    var body: some View {
        SettingsPageLink(page: .font, title: "字体", systemImage: "textformat") {
            Text(fontManager.currentFamily ?? String(localized: "系统默认"))
                .lineLimit(1)
        }
    }
}

/// Import a ttf/otf/ttc and use it across the app. Switching rebuilds the
/// interface (navigation and playback survive; scroll positions reset).
private struct FontSettingsPage: View {
    @ObservedObject private var fontManager = FontManager.shared
    @StateObject private var fileImporter = FilePicker()
    @State private var errorMessage: String?
    @State private var pendingDeletion: ImportedFont?

    var body: some View {
        SettingsPageForm {
            Section {
                HStack {
                    Text("字体大小")
                    Spacer()
                    Text("\(fontManager.scalePercent)%")
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(fontManager.scalePercent) },
                    set: { fontManager.scalePercent = Int($0.rounded()) }
                ), in: 80...130, step: 5)
                Text("预览：夜空中最亮的星 123")
                    .font(.app(size: 17))
            } footer: {
                Text("100% 为默认大小，拖动后全 App 文字立即缩放，界面会刷新一次。")
            }

            Section {
                fontRow(title: String(localized: "系统默认"), family: nil)
                ForEach(fontManager.fonts) { font in
                    fontRow(title: font.family, family: font.family)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                pendingDeletion = font
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
            } header: {
                Text("当前字体")
            } footer: {
                Text("支持导入 ttf、otf、ttc 字体文件，导入后自动启用并全 App 生效；字体缺失的字自动回退系统字体。切换字体时界面会刷新一次，播放不受影响。删除已导入字体后，重启 App 才彻底卸载。")
            }

            Section {
                Button {
                    fileImporter.present(FontManager.contentTypes, asCopy: true) { result in
                        switch result {
                        case .success(let urls):
                            guard let url = urls.first else { return }
                            do {
                                try fontManager.importFont(from: url)
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        case .failure(let error):
                            errorMessage = error.localizedDescription
                        }
                    }
                } label: {
                    Label("导入字体", systemImage: "square.and.arrow.down")
                }
            }
        }
        .filePickerHost(fileImporter)
        .settingsPageTitle("字体")
        .alert("导入失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(
            "删除字体「\(pendingDeletion?.family ?? "")」？",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let pendingDeletion { fontManager.delete(pendingDeletion) }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("字体文件会从 App 中移除；正在使用时自动切回系统默认。")
        }
    }

    private func fontRow(title: String, family: String?) -> some View {
        HStack(spacing: 12) {
            Button {
                fontManager.select(family)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        // Preview in the font itself (system row previews system).
                        Text("寻也啊 Coda 123")
                            .font(family.map { Font.custom($0, size: 17) } ?? .appText(.body))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if fontManager.selectedFamily == (family ?? "") {
                        Image(systemName: "checkmark")
                            .font(.appText(.body, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(fontManager.selectedFamily == (family ?? "") ? [.isSelected] : [])

            if let family, let font = fontManager.fonts.first(where: { $0.family == family }) {
                Button(role: .destructive) {
                    pendingDeletion = font
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除字体 \(family)")
            }
        }
    }
}

private struct AutoMixSettingsLink: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageLink(page: .autoMix, title: "AutoMix", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
            Text(settings.automixEnabled ? "已开启" : "已关闭")
        }
    }
}

#if os(iOS)
private struct PlayerInterfaceSettingsLink: View {
    @AppStorage(PlayerInterfaceStyle.storageKey)
    private var styleRaw = PlayerInterfaceStyle.original.rawValue

    var body: some View {
        SettingsPageLink(page: .playerInterface, title: "播放界面", systemImage: "opticaldisc") {
            Text(PlayerInterfaceStyle(rawValue: styleRaw)?.title ?? PlayerInterfaceStyle.original.title)
        }
    }
}

/// Pick the full-screen player presentation. Saved at once; the next time
/// the player opens it uses the chosen style.
private struct PlayerInterfaceSettingsPage: View {
    @AppStorage(PlayerInterfaceStyle.storageKey)
    private var styleRaw = PlayerInterfaceStyle.original.rawValue

    var body: some View {
        SettingsPageForm {
            Section {
                ForEach(PlayerInterfaceStyle.allCases) { style in
                    Button {
                        styleRaw = style.rawValue
                    } label: {
                        HStack(spacing: 14) {
                            preview(for: style)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.title)
                                    .foregroundStyle(.primary)
                                Text(style.detail)
                                    .font(.appText(.footnote))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if styleRaw == style.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.appText(.body, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(styleRaw == style.rawValue ? [.isSelected] : [])
                }
            } footer: {
                Text("只影响 iPhone 上的全屏播放页；迷你播放条和后台播放不变。下次打开播放页生效。")
            }
        }
        .settingsPageTitle("播放界面")
    }

    /// Schematic thumbnails, drawn — not screenshots.
    @ViewBuilder
    private func preview(for style: PlayerInterfaceStyle) -> some View {
        switch style {
        case .original:
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(LinearGradient(colors: [.gray.opacity(0.55), .gray.opacity(0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                Capsule().fill(.secondary.opacity(0.5)).frame(width: 30, height: 3)
                Capsule().fill(.secondary.opacity(0.3)).frame(width: 22, height: 3)
            }
            .frame(width: 44, height: 52)
        case .netease:
            ZStack(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(Color(red: 0.1, green: 0.1, blue: 0.11))
                    Circle().fill(.gray.opacity(0.65)).frame(width: 24, height: 24)
                    Circle().fill(.white).frame(width: 5, height: 5)
                }
                .frame(width: 42, height: 42)
                Capsule()
                    .fill(.secondary)
                    .frame(width: 3, height: 24)
                    .rotationEffect(.degrees(24), anchor: .top)
                    .offset(x: -2, y: -4)
            }
            .frame(width: 44, height: 52)
        }
    }
}
#endif

/// Flags a sync problem, or plugins waiting for approval, that only the page itself can resolve.
private struct SyncSettingsLink: View {
    @ObservedObject private var sync = SyncService.shared
    @ObservedObject private var plugins = PluginManager.shared

    var body: some View {
        SettingsPageLink(page: .sync, title: "iCloud 同步", systemImage: "icloud") {
            if sync.errorMessage != nil || (sync.connected && !plugins.pluginsAwaitingApproval.isEmpty) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("需要处理")
            }
            Text(sync.enabled ? "已开启" : "已关闭")
        }
    }
}

// MARK: - Pages

/// The grouped form shared by the settings root and its pages.
struct SettingsPageForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }
                .pageFormRows()
        }
        .pageFormStyle()
        .nativeTabBarScrolling()
    }
}

/// Names a page above its first section on Mac, where the window hides the
/// navigation title; iOS already shows it in the navigation bar.
struct SettingsPageHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(macOS)
        Text(title)
        #endif
    }
}

extension View {
    func settingsPageTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}

private struct GeneralSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        #if os(macOS)
        SettingsPageForm {
            Section("外观") {
                themePicker
            }
            Section {
                Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
                if settings.showDesktopLyrics {
                    Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered)
                }
            } footer: {
                Text("在屏幕上悬浮显示当前歌词，可拖动调整位置")
            }
        }
        .settingsPageTitle("外观")
        #else
        SettingsPageForm {
            Section { themePicker }
            Section {
                toggle("播放页常亮", detail: "停留在播放页时屏幕不会自动锁定", isOn: $settings.keepNowPlayingAwake)
                toggle("允许与其他应用同时播放", detail: "锁屏、控制中心与车载将不显示播放的歌曲", isOn: $settings.mixWithOtherApps)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    toggle("摇一摇切换横竖屏", detail: "开启系统竖排方向锁定时也可切换", isOn: $settings.shakeToRotate)
                }
            }
            if UIDevice.current.userInterfaceIdiom == .phone {
                Section {
                    toggle("动态封面", detail: "用歌名、歌手与专辑名在 Apple Music 网页匹配动态封面，在播放页大封面中全屏显示", isOn: $settings.motionCoverEnabled)
                } header: {
                    Text("实验性功能")
                } footer: {
                    Text("每张专辑的视频约 10 MB，仅下载一次，低数据模式下不下载。匹配不到时显示静态封面。")
                }
            }
        }
        .settingsPageTitle("通用")
        #endif
    }

    private var themePicker: some View {
        Picker("主题", selection: $settings.appearance) {
            ForEach(AppAppearance.allCases) { appearance in
                Text(appearance.displayName).tag(appearance)
            }
        }
    }

    #if os(iOS)
    private func toggle(_ title: LocalizedStringKey, detail: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(title)
                Text(detail)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
    #endif
}

private struct AutoMixSettingsPage: View {
    var body: some View {
        SettingsPageForm { AutoMixSettingsSection() }
            .settingsPageTitle("AutoMix")
    }
}

private struct CustomSourcesSettingsPage: View {
    @StateObject private var presentation = CustomSourcesPresentation()
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        // Alerts hang off the container, not the Form, so they survive List updates.
        VStack(spacing: 0) {
            SettingsPageForm { CustomSourcesSection(presentation: presentation) }
                .filePickerHost(fileImporter)
        }
        .modifier(CustomSourcesPresenter(presentation: presentation))
        .settingsPageTitle("自定义源管理")
    }
}

private struct StorageSettingsPage: View {
    @StateObject private var model = StorageSpaceModel()
    @State private var pendingDeletion: StorageItem?
    @State private var automaticLimitMB: Int?
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        SettingsPageForm {
            // On iPhone the sheet's openDestination closes settings first.
            StorageSpaceSections(model: model, pendingDeletion: $pendingDeletion,
                                 automaticLimitMB: automaticLimitMB) {
                openDestination(.downloaded)
            }
        }
        .storageSpaceHost(model: model, pendingDeletion: $pendingDeletion, automaticLimitMB: $automaticLimitMB)
        .settingsPageTitle("存储空间")
    }
}

private struct SyncSettingsPage: View {
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        SettingsPageForm { SyncSettingsSection() }
            .filePickerHost(fileImporter)
            .settingsPageTitle("iCloud 同步")
    }
}

private struct AboutSettingsPage: View {
    @State private var showsDisclaimer = false

    var body: some View {
        SettingsPageForm { AboutSections(showsDisclaimer: $showsDisclaimer) }
            .sheet(isPresented: $showsDisclaimer) { DisclaimerView() }
            .settingsPageTitle("关于")
    }
}


/// 首页平台: home shows one platform at a time, chosen here.
private struct HomePlatformSettingsPage: View {
    @ObservedObject private var mode = AggregateMode.shared
    @AppStorage("home.selectedProvider") private var selectedProviderRaw = ""
    var body: some View {
        SettingsPageForm {
            Section {
                ForEach(mode.browsingProviders, id: \.rawValue) { provider in
                    Button { selectedProviderRaw = provider.rawValue } label: {
                        HStack {
                            Text(provider.name).foregroundStyle(.primary)
                            Spacer()
                            if selectedProviderRaw == provider.rawValue
                                || (selectedProviderRaw.isEmpty && provider == mode.browsingProviders.first) {
                                Image(systemName: "checkmark").foregroundStyle(.red)
                            }
                        }
                    }
                }
            } footer: {
                Text("首页只显示所选平台的推荐内容。")
            }
        }
        .settingsPageTitle("首页平台")
    }
}
