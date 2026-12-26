import PhotosUI
import SwiftUI

/// One signed-in platform's account as the library header shows it.
struct LibraryAccountEntry: Identifiable, Equatable {
    let provider: MusicProvider
    let nickname: String
    let avatarURL: String?
    var id: MusicProvider { provider }
}

extension LibraryAccountEntry {
    /// Every signed-in, enabled account, in the user's platform order.
    @MainActor static var enabled: [LibraryAccountEntry] {
        let mode = AggregateMode.shared, account = AccountStore.shared
        return mode.providers.compactMap { provider in
            if provider == account.provider, let profile = account.profile {
                return LibraryAccountEntry(provider: provider, nickname: profile.nickname, avatarURL: profile.avatarUrl)
            }
            guard let item = mode.account(of: provider) else { return nil }
            return LibraryAccountEntry(provider: provider, nickname: item.nickname, avatarURL: item.avatarURL)
        }
    }
}

/// A shortcut beyond cloud, recents and downloads: a labeled capsule where the
/// header has room, else an item of its "more" menu.
struct LibraryShortcut: Identifiable {
    let title: String
    let icon: String
    let action: () -> Void
    var id: String { icon }
}

/// Every signed-in platform at the top of the library at once: the avatars on
/// the left, the platforms' marks and the first account's name on the right,
/// then the shortcuts. The accounts are shown, not tapped.
struct LibraryAccountHeader: View {
    typealias Entry = LibraryAccountEntry

    let entries: [Entry]
    let hasCloud: Bool
    let onLogin: () -> Void
    let onCloud: () -> Void
    let onRecents: () -> Void
    let onDownloads: () -> Void
    /// Shortcuts that sit behind "more" where the row is narrow.
    let extras: [LibraryShortcut]

    @State private var width: CGFloat = 0
    @State private var shortcutsWidth: CGFloat = 0
    /// The labeled rows' natural widths, read off `shortcutRulers`.
    @State private var fullRowWidth: CGFloat = .infinity
    @State private var mainRowWidth: CGFloat = .infinity

    /// The avatar's side, which is also the right column's height: the platform
    /// line sits on the avatar's top edge and the shortcuts on its bottom edge.
    static var height: CGFloat { 100 }
    /// From this width on, every account's avatar is laid out side by side.
    private static let wideWidth: CGFloat = 600

    private var isWide: Bool { width >= Self.wideWidth }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.component) {
            LibraryAvatarStack(entries: entries, side: Self.height, fansOut: isWide)
            VStack(alignment: .leading, spacing: 0) {
                platformLine
                Spacer(minLength: 2)
                nameLine
                Spacer(minLength: 2)
                shortcuts
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: Self.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private var platformLine: some View {
        Group {
            if entries.count > 1 {
                HStack(spacing: 6) {
                    ForEach(entries) { PlatformMark(provider: $0.provider, size: 16) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entries.map(\.provider.name).joined(separator: "、"))
            } else if let provider = entries.first?.provider {
                HStack(spacing: 6) {
                    PlatformMark(provider: provider, size: 16)
                    Text(provider.name)
                        .font(.app(size: 13, weight: .medium))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            } else {
                HStack(spacing: 6) {
                    AppIconImage(cornerRadius: 4)
                        .frame(width: 16, height: 16)
                        .accessibilityHidden(true)
                    Text(verbatim: "Coda")
                        .font(.app(size: 13, weight: .medium))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: 16)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var nameLine: some View {
        if let first = entries.first {
            Text(first.nickname)
                .font(.app(size: 22, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
        } else {
            Button(action: onLogin) {
                Text("登录 Coda")
                    .font(.app(size: 20, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(.plain)
        }
    }

    /// The widest row that fits: every shortcut labeled, then the three main ones
    /// labeled with the rest behind "more", then four equally spaced circles.
    ///
    /// Not a `ViewThatFits`: it rebuilds its candidates on every measurement, and
    /// on iOS 18 a `Menu` among them invalidates the layout each time it is
    /// rebuilt. The library tab stays mounted, so that loop held the main thread
    /// at 100% CPU on every page from launch on. Static labels are measured
    /// instead, and only the row on screen is ever built.
    private var shortcuts: some View {
        Group {
            if fullRowWidth <= shortcutsWidth {
                labeledRow(includingExtras: true)
            } else if mainRowWidth <= shortcutsWidth {
                labeledRow(includingExtras: false)
            } else {
                circleRow
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        // `minWidth: 0` keeps a wide row from stretching the width it is chosen by.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shortcutsWidth = $0 }
        .background { shortcutRulers }
    }

    private var shortcutRulers: some View {
        ZStack {
            labeledRowRuler(includingExtras: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullRowWidth = $0 }
            labeledRowRuler(includingExtras: false)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { mainRowWidth = $0 }
        }
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `labeledRow`'s size without its buttons, menu and glass.
    private func labeledRowRuler(includingExtras: Bool) -> some View {
        HStack(spacing: Self.labeledRowSpacing) {
            LibraryShortcutCapsuleLabel(title: String(localized: "云盘"), icon: "icloud")
            LibraryShortcutCapsuleLabel(title: String(localized: "最近"), icon: "clock")
            LibraryShortcutCapsuleLabel(title: String(localized: "下载"), icon: "arrow.down")
            if includingExtras {
                ForEach(extras) { LibraryShortcutCapsuleLabel(title: $0.title, icon: $0.icon) }
            } else if !extras.isEmpty {
                Color.clear.frame(width: LibraryShortcutCapsule.height, height: LibraryShortcutCapsule.height)
            }
        }
        .fixedSize()
    }

    private static let labeledRowSpacing: CGFloat = 8

    // These push a page: static glass with a press scale, since interactive glass
    // keeps animating its touch response under the push on iOS 26.
    private func labeledRow(includingExtras: Bool) -> some View {
        HStack(spacing: Self.labeledRowSpacing) {
            cloudButton { LibraryShortcutCapsule(title: String(localized: "云盘"), icon: "icloud") }
            Button(action: onRecents) { LibraryShortcutCapsule(title: String(localized: "最近"), icon: "clock") }
                .buttonStyle(.pressable)
            Button(action: onDownloads) { LibraryShortcutCapsule(title: String(localized: "下载"), icon: "arrow.down") }
                .buttonStyle(.pressable)
            if includingExtras {
                ForEach(extras) { extra in
                    Button(action: extra.action) { LibraryShortcutCapsule(title: extra.title, icon: extra.icon) }
                        .buttonStyle(.pressable)
                }
            } else if !extras.isEmpty {
                moreMenu(side: LibraryShortcutCapsule.height)
            }
        }
        .fixedSize()
    }

    private var circleRow: some View {
        // Equal gaps between the circles, so the row fills the column's width.
        HStack(spacing: 0) {
            cloudButton { LibraryShortcutCircle(icon: "icloud") }
            Spacer(minLength: 8)
            Button(action: onRecents) { LibraryShortcutCircle(icon: "clock") }
                .buttonStyle(.pressable)
                .accessibilityLabel("最近")
            Spacer(minLength: 8)
            Button(action: onDownloads) { LibraryShortcutCircle(icon: "arrow.down") }
                .buttonStyle(.pressable)
                .accessibilityLabel("下载")
            if !extras.isEmpty {
                Spacer(minLength: 8)
                moreMenu(side: 48)
            }
        }
    }

    private func cloudButton(@ViewBuilder label: () -> some View) -> some View {
        Button(action: onCloud, label: label)
            .buttonStyle(.pressable)
            .disabled(!hasCloud)
            .opacity(hasCloud ? 1 : 0.4)
            .accessibilityLabel("云盘")
            .accessibilityIdentifier("profileCloud")
    }

    private func moreMenu(side: CGFloat) -> some View {
        Menu {
            ForEach(extras) { extra in
                Button(action: extra.action) { Label(extra.title, systemImage: extra.icon) }
            }
        } label: {
            LibraryShortcutCircle(icon: "ellipsis", interactive: true, side: side)
        }
        #if os(macOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        #endif
        .accessibilityLabel("更多操作")
    }
}

/// One round icon-only shortcut.
private struct LibraryShortcutCircle: View {
    let icon: String
    /// Only the menu keeps the glass's own touch response; it opens in place.
    var interactive = false
    var side: CGFloat = 48

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: side * 20 / 48, weight: .semibold))
            .frame(width: side, height: side)
            .libraryGlass(in: Circle(), interactive: interactive)
    }
}

/// One shortcut as an icon and its name in a capsule, for wide headers.
private struct LibraryShortcutCapsule: View {
    static let height: CGFloat = 44
    let title: String
    let icon: String

    var body: some View {
        LibraryShortcutCapsuleLabel(title: title, icon: icon)
            .libraryGlass(in: Capsule())
    }
}

/// The capsule's content at its full size, without the glass.
private struct LibraryShortcutCapsuleLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
            Text(title)
                .font(.app(size: 14, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: LibraryShortcutCapsule.height)
    }
}

extension View {
    /// The one surface every button of the library page sits on. On iOS before 26
    /// the glass does not take taps, so the shape does (see AGENTS.md).
    func libraryGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        #if os(macOS)
        compatGlass(in: shape)
            .contentShape(Rectangle())
        #else
        compatGlass(interactive: interactive, in: shape)
            .contentShape(shape)
        #endif
    }
}

/// Every signed-in account's avatar, the first one in front. Wide, they all sit
/// side by side; narrow, at most two peek out from behind the first. Shown only:
/// the stack takes no taps.
private struct LibraryAvatarStack: View {
    typealias Entry = LibraryAccountEntry

    let entries: [Entry]
    let side: CGFloat
    let fansOut: Bool

    private var step: CGFloat { fansOut ? side * 0.4 : 14 }
    private var shownBehind: Int { min(max(entries.count - 1, 0), fansOut ? entries.count : 2) }

    var body: some View {
        let behind = shownBehind
        ZStack(alignment: .leading) {
            if entries.isEmpty {
                placeholder
                    .frame(width: side, height: side)
                    .clipShape(Circle())
            }
            ForEach(Array(entries.prefix(behind + 1).enumerated()), id: \.element.id) { depth, entry in
                avatar(entry)
                    .frame(width: side, height: side)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.background, lineWidth: depth == 0 ? 0 : 2))
                    .scaleEffect(fansOut ? 1 : 1 - CGFloat(depth) * 0.12, anchor: .trailing)
                    .offset(x: CGFloat(depth) * step)
                    .opacity(fansOut || depth == 0 ? 1 : 0.75 - Double(depth) * 0.15)
                    .zIndex(Double(entries.count - depth))
            }
        }
        .frame(width: side + CGFloat(behind) * step, height: side, alignment: .leading)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: fansOut)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entries.isEmpty ? String(localized: "未登录") : entries.map(\.nickname).joined(separator: "、"))
    }

    @ViewBuilder
    private func avatar(_ entry: Entry) -> some View {
        CachedAsyncImage(url: entry.avatarURL.flatMap(URL.init(string:))) { placeholder }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: "person.fill")
                .font(.system(size: side * 0.4))
                .foregroundStyle(.secondary)
        }
    }
}

/// NetEase-style profile header for the phone 「我的」 page: the background
/// (the user's photo, else a grey gradient) runs full-bleed under the
/// status bar, centered avatar and nickname, account counts where the
/// platform reports them, then 最近/本地/云盘/收藏 tiles. Shortcuts beyond
/// those （播放排行/听歌报告） stay reachable as capsules under the tiles.
struct NetEaseMineHeader: View {
    let entries: [LibraryAccountEntry]
    let statistics: ProfileStatistics?
    let hasCloud: Bool
    let onLogin: () -> Void
    let onRecents: () -> Void
    let onDownloads: () -> Void
    let onCloud: () -> Void
    let onCollections: () -> Void
    let extras: [LibraryShortcut]

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var backgroundStore = MineHeaderBackgroundStore.shared
    @State private var showsBackgroundPicker = false
    @State private var backgroundPickerItem: PhotosPickerItem?

    private var first: LibraryAccountEntry? { entries.first }

    private var statsLine: String? {
        var parts: [String] = []
        if let follows = statistics?.profile?.follows {
            parts.append(String(localized: "\(follows) 关注"))
        }
        if let followeds = statistics?.profile?.followeds {
            parts.append(String(localized: "\(followeds) 粉丝"))
        }
        if let level = statistics?.level {
            parts.append("Lv.\(level)")
        }
        if let listenSongs = statistics?.listenSongs {
            parts.append(String(localized: "累计听歌 \(listenSongs) 首"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "    ")
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.control) {
            HStack {
                backgroundMenu
                Spacer()
            }
            avatar
            nameLine
            if let statsLine {
                Text(statsLine)
                    .font(.app(size: 14))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if entries.count > 1 {
                HStack(spacing: 6) {
                    ForEach(entries) { PlatformMark(provider: $0.provider, size: 16) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entries.map(\.provider.name).joined(separator: "、"))
            }
            tiles
            if !extras.isEmpty { extrasRow }
        }
        .padding(.horizontal, Theme.Spacing.component)
        // Clear the status bar and the toolbar row (the settings gear)
        // that float over the background.
        .padding(.top, 54)
        .padding(.bottom, Theme.Spacing.section)
        .frame(maxWidth: .infinity)
        .background {
            cardBackground
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            // Melt into the page below instead of a hard edge.
            LinearGradient(colors: [.clear, Theme.LikedMusic.background(colorScheme)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 36)
                .allowsHitTesting(false)
        }
        .photosPicker(isPresented: $showsBackgroundPicker,
                      selection: $backgroundPickerItem,
                      matching: .images)
        .onChange(of: backgroundPickerItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    backgroundStore.save(data)
                }
                backgroundPickerItem = nil
            }
        }
    }

    /// The user's own photo when they picked one (darkened a little so the
    /// white name/stats/tiles stay readable), else the grey gradient.
    /// Sits in `.background`, so the image can never stretch the card.
    @ViewBuilder
    private var cardBackground: some View {
        if let image = backgroundStore.image {
            // Sized to the header exactly: a bare scaledToFill image keeps
            // its own aspect height and spills past the header's bottom
            // over the tabs and playlist rows below.
            GeometryReader { geo in
                ZStack {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    LinearGradient(colors: [.black.opacity(0.32), .black.opacity(0.12)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        } else {
            LinearGradient(colors: [Color(red: 0.56, green: 0.59, blue: 0.64),
                                    Color(red: 0.73, green: 0.75, blue: 0.78),
                                    Color(red: 0.91, green: 0.92, blue: 0.93)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private var backgroundMenu: some View {
        Menu {
            Button {
                showsBackgroundPicker = true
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
        } label: {
            Image(systemName: "photo")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.28), in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("自定义背景图")
    }

    @ViewBuilder
    private var avatar: some View {
        if let first {
            CachedAsyncImage(url: first.avatarURL.flatMap(URL.init(string:))) { avatarPlaceholder }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .accessibilityLabel(first.nickname)
        } else {
            avatarPlaceholder
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .accessibilityLabel("未登录")
        }
    }

    private var avatarPlaceholder: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: "person.fill")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var nameLine: some View {
        if let first {
            Text(first.nickname)
                .font(.app(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            Button(action: onLogin) {
                Text("登录 Coda")
                    .font(.app(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var tiles: some View {
        HStack(spacing: Theme.Spacing.small) {
            tile(title: "最近", icon: "clock", action: onRecents)
            tile(title: "本地", icon: "arrow.down", action: onDownloads)
            tile(title: "云盘", icon: "icloud", action: onCloud)
                .disabled(!hasCloud)
                .opacity(hasCloud ? 1 : 0.45)
            tile(title: "收藏", icon: "star.fill", action: onCollections)
        }
    }

    private func tile(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.app(size: 15, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(.white.opacity(0.22),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var extrasRow: some View {
        HStack(spacing: Theme.Spacing.small) {
            ForEach(extras) { extra in
                Button(action: extra.action) {
                    HStack(spacing: 5) {
                        Image(systemName: extra.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(extra.title)
                            .font(Theme.Typography.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(.white.opacity(0.28), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The custom 「我的」 header background photo, kept in Application Support
/// so it survives relaunches and cover installs. Loaded once; the header
/// observes it so picking/removing updates the card immediately.
@MainActor
final class MineHeaderBackgroundStore: ObservableObject {
    static let shared = MineHeaderBackgroundStore()

    @Published private(set) var image: PlatformImage?

    private static var fileURL: URL {
        CodaDirectories.applicationSupport("MineHeader")
            .appendingPathComponent("background.data")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL) {
            image = PlatformImage(data: data)
        }
    }

    func save(_ data: Data) {
        guard let decoded = PlatformImage(data: data) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
        image = decoded
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        image = nil
    }
}
