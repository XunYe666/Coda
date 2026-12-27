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

/// 「本地歌单」 section on the 我的 page: create, open, delete.
struct LocalPlaylistsSection: View {
    @ObservedObject private var store = LocalPlaylistStore.shared
    @State private var showsCreate = false
    @State private var newName = ""
    @State private var opened: LocalPlaylist?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地歌单").font(.app(size: 17, weight: .bold))
                Spacer()
                Button { showsCreate = true } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建本地歌单")
            }
            if store.playlists.isEmpty {
                Text("还没有本地歌单，点右上角 + 新建；播放页点红心会直接收藏进本地歌单。")
                    .font(.appText(.footnote)).foregroundStyle(.secondary)
            }
            ForEach(store.playlists) { playlist in
                Button { opened = playlist } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.red.opacity(0.12))
                            .frame(width: 52, height: 52)
                            .overlay {
                                Image(systemName: playlist.isDefault ? "heart.fill" : "music.note.list")
                                    .foregroundStyle(.red)
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.name).font(.app(size: 16, weight: .semibold))
                                .foregroundStyle(.primary).lineLimit(1)
                            Text("\(playlist.tracks.count) 首").font(.appText(.footnote))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) { store.delete(playlist) } label: {
                        Label("删除歌单", systemImage: "trash")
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
        .sheet(item: $opened) { LocalPlaylistDetailView(playlistID: $0.id) }
    }
}

/// One local playlist: tap a song to play the list from there, swipe to remove.
struct LocalPlaylistDetailView: View {
    let playlistID: UUID
    @ObservedObject private var store = LocalPlaylistStore.shared
    @Environment(\.dismiss) private var dismiss

    private var playlist: LocalPlaylist? { store.playlists.first { $0.id == playlistID } }

    var body: some View {
        NavigationStack {
            List {
                if let playlist {
                    if playlist.tracks.isEmpty {
                        Text("还没有歌曲。播放时点红心，或点下方添加到歌单按钮选择这个歌单。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(playlist.tracks) { track in
                        Button {
                            PlayerService.shared.play(tracks: playlist.tracks, source: .none, startAt: track)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.name).foregroundStyle(.primary).lineLimit(1)
                                Text(track.artistNames).font(.appText(.footnote))
                                    .foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                store.remove(track, from: playlistID)
                            } label: { Label("移除", systemImage: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(playlist?.name ?? String(localized: "本地歌单"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
