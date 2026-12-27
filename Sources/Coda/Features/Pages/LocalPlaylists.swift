import SwiftUI

/// A playlist kept only on this device, independent of any platform.
struct LocalPlaylist: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var tracks: [Track] = []
    /// The heart button's playlist.
    var isDefault = false
}

@MainActor
final class LocalPlaylistStore: ObservableObject {
    static let shared = LocalPlaylistStore()
    @Published private(set) var playlists: [LocalPlaylist] = []

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LocalPlaylists/playlists.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([LocalPlaylist].self, from: data) {
            playlists = decoded
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(playlists) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    @discardableResult
    func create(name: String) -> LocalPlaylist {
        let playlist = LocalPlaylist(name: name, isDefault: playlists.isEmpty)
        playlists.append(playlist)
        save()
        return playlist
    }

    func delete(_ playlist: LocalPlaylist) {
        playlists.removeAll { $0.id == playlist.id }
        if !playlists.isEmpty, !playlists.contains(where: \.isDefault) {
            playlists[0].isDefault = true
        }
        save()
    }

    func contains(_ track: Track, in playlist: LocalPlaylist) -> Bool {
        playlist.tracks.contains { $0.id == track.id }
    }

    /// Adds (or removes) the track; returns true when it is now included.
    @discardableResult
    func toggle(_ track: Track, in playlistID: UUID) -> Bool {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return false }
        if let existing = playlists[index].tracks.firstIndex(where: { $0.id == track.id }) {
            playlists[index].tracks.remove(at: existing)
            save()
            return false
        }
        playlists[index].tracks.insert(track, at: 0)
        save()
        return true
    }

    func remove(_ track: Track, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].tracks.removeAll { $0.id == track.id }
        save()
    }

    /// The heart playlist, created on first use.
    var defaultPlaylist: LocalPlaylist {
        if let existing = playlists.first(where: \.isDefault) ?? playlists.first {
            return existing
        }
        return create(name: String(localized: "本地收藏"))
    }

    func isInDefault(_ track: Track) -> Bool {
        guard let playlist = playlists.first(where: \.isDefault) ?? playlists.first else { return false }
        return contains(track, in: playlist)
    }
}

/// 本地歌单封面：取第一首歌的专辑图，没有歌时显示图标。
private struct LocalPlaylistCover: View {
    let playlist: LocalPlaylist
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Group {
            if let cover = playlist.tracks.first?.album.picUrl, !cover.isEmpty,
               let url = URL(string: cover) {
                CachedAsyncImage(url: url.resizedImageURL(Int(size * 3)))
            } else {
                Image(systemName: playlist.isDefault ? "heart.fill" : "music.note.list")
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.accent.opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
    }
}

/// 「本地歌单」 section on the 我的 page: create, open, delete.
struct LocalPlaylistsSection: View {
    @ObservedObject private var store = LocalPlaylistStore.shared
    @Environment(\.openDestination) private var openDestination
    @State private var showsCreate = false
    @State private var newName = ""
    @State private var removing: LocalPlaylist?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            HStack(spacing: Theme.Spacing.small) {
                Text("本地歌单")
                    .font(Theme.Typography.cardTitle)
                Text("\(store.playlists.count) 个歌单")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 0)
                Button { showsCreate = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .libraryGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建本地歌单")
            }
            if store.playlists.isEmpty {
                Text("还没有本地歌单，点右上角 + 新建；播放页点红心会直接收藏进本地歌单。")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 0) {
                ForEach(store.playlists) { playlist in
                    Button { openDestination(.localPlaylist(playlist.id)) } label: {
                        row(playlist)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { removing = playlist } label: {
                            Label("删除歌单", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .alert("新建本地歌单", isPresented: $showsCreate) {
            TextField("歌单名称", text: $newName)
            Button("取消", role: .cancel) { newName = "" }
            Button("创建") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.create(name: name) }
                newName = ""
            }
        }
        .alert("删除歌单？", isPresented: Binding(get: { removing != nil },
                                             set: { if !$0 { removing = nil } }),
               presenting: removing) { playlist in
            Button("删除", role: .destructive) { store.delete(playlist) }
            Button("取消", role: .cancel) {}
        } message: { playlist in
            Text(playlist.name)
        }
    }

    private func row(_ playlist: LocalPlaylist) -> some View {
        HStack(spacing: Theme.Spacing.component) {
            LocalPlaylistCover(playlist: playlist, size: 56)
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(playlist.name)
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(playlist.tracks.count) 首")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// One local playlist page: same song rows as other lists, swipe to remove.
struct LocalPlaylistDetailView: View {
    let playlistID: UUID
    @ObservedObject private var store = LocalPlaylistStore.shared

    private var playlist: LocalPlaylist? { store.playlists.first { $0.id == playlistID } }

    var body: some View {
        List {
            if let playlist {
                header(playlist)
                    .listRowSeparator(.hidden)
                if playlist.tracks.isEmpty {
                    Text("还没有歌曲。播放时点红心即可收藏。")
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
                ForEach(Array(playlist.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, index: index, showsMoreButton: true) {
                        play(playlist, from: track)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.remove(track, from: playlistID)
                        } label: { Label("移除", systemImage: "trash") }
                    }
                }
            }
            PlayerClearanceSpacer()
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle(playlist?.name ?? String(localized: "本地歌单"))
    }

    private func header(_ playlist: LocalPlaylist) -> some View {
        HStack(spacing: Theme.Spacing.component) {
            LocalPlaylistCover(playlist: playlist, size: 96)
            VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                Text(playlist.name).font(Theme.Typography.cardTitle).lineLimit(2)
                Text("\(playlist.tracks.count) 首")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                if let first = playlist.tracks.first {
                    Button { play(playlist, from: first) } label: {
                        Label("播放全部", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func play(_ playlist: LocalPlaylist, from track: Track) {
        PlayerService.shared.play(tracks: playlist.tracks, source: .none, startAt: track)
    }
}
