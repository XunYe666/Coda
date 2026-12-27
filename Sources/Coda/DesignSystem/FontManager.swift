import Combine
import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// One user-imported font file, kept in Application Support/Fonts.
struct ImportedFont: Codable, Identifiable, Hashable {
    var id: UUID
    /// Family name read from the font itself; what `Font.custom` selects by.
    var family: String
    var postScriptNames: [String]
    /// File name inside the Fonts directory (UUID-based, extension kept).
    var fileName: String
    var importedAt: Date
}

enum FontImportError: LocalizedError {
    case unsupportedFile
    case unreadableFont
    case duplicate(String)
    case registrationFailed(String)
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFile:
            return String(localized: "只支持 ttf、otf、ttc 字体文件")
        case .unreadableFont:
            return String(localized: "读不出这个字体文件，可能已损坏或不是字体")
        case .duplicate(let family):
            return String(localized: "「\(family)」已经导入过了")
        case .registrationFailed(let message):
            return String(localized: "字体注册失败：\(message)")
        case .copyFailed(let message):
            return String(localized: "字体文件保存失败：\(message)")
        }
    }
}

/// Imported custom fonts: registration, persistence and the current choice.
/// The choice lives in UserDefaults (`font.family`, empty = system) so the
/// nonisolated `Font.app` helpers can read it while building any view; the
/// root views observe this object and rebuild when it changes.
@MainActor
final class FontManager: ObservableObject {
    static let shared = FontManager()
    static let familyStorageKey = "font.family"
    static let scaleStorageKey = "font.scalePercent"

    /// User font-size scale, percent (100 = as designed).
    @Published var scalePercent: Int {
        didSet {
            let clamped = min(max(scalePercent, 80), 130)
            if clamped != scalePercent { scalePercent = clamped; return }
            UserDefaults.standard.set(scalePercent, forKey: Self.scaleStorageKey)
        }
    }

    nonisolated static var storedScale: CGFloat {
        let value = UserDefaults.standard.integer(forKey: scaleStorageKey)
        return CGFloat(value == 0 ? 100 : min(max(value, 80), 130)) / 100
    }

    @Published private(set) var fonts: [ImportedFont] = []
    /// Selected family name, empty for the system font.
    @Published private(set) var selectedFamily: String = ""

    private init() {
        let storedScale = UserDefaults.standard.integer(forKey: Self.scaleStorageKey)
        scalePercent = storedScale == 0 ? 100 : min(max(storedScale, 80), 130)
        fonts = Self.loadMetadata()
        let stored = UserDefaults.standard.string(forKey: Self.familyStorageKey) ?? ""
        selectedFamily = fonts.contains { $0.family == stored } ? stored : ""
        if selectedFamily != stored {
            UserDefaults.standard.set(selectedFamily, forKey: Self.familyStorageKey)
        }
        // Register everything up front (a handful of files at most) so the
        // first frame already renders in the chosen font and previews of
        // unselected fonts work in settings.
        for font in fonts { Self.register(Self.fileURL(for: font), family: font.family) }
    }

    var currentFamily: String? { selectedFamily.isEmpty ? nil : selectedFamily }

    /// The selected family as stored, for nonisolated callers (`Font.app`,
    /// lyric rendering). Registration is `FontManager`'s job; a family that
    /// is not registered simply falls back to the system font in CoreText.
    nonisolated static var storedFamily: String? {
        let family = UserDefaults.standard.string(forKey: familyStorageKey) ?? ""
        return family.isEmpty ? nil : family
    }

    static var contentTypes: [UTType] {
        var types: [UTType] = [.font]
        for ext in ["ttf", "otf", "ttc"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    func select(_ family: String?) {
        selectedFamily = family ?? ""
        UserDefaults.standard.set(selectedFamily, forKey: Self.familyStorageKey)
    }

    /// Copies the picked file into Application Support/Fonts, registers it
    /// for this process and selects it. Throws a user-readable error.
    @discardableResult
    func importFont(from url: URL) throws -> ImportedFont {
        let ext = url.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else { throw FontImportError.unsupportedFile }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            throw FontImportError.unreadableFont
        }
        var family: String?
        var postScriptNames: [String] = []
        for descriptor in descriptors {
            if family == nil {
                family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String
            }
            if let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
               !postScriptNames.contains(name) {
                postScriptNames.append(name)
            }
        }
        guard let family, !family.isEmpty else { throw FontImportError.unreadableFont }
        guard !fonts.contains(where: { $0.family == family }) else {
            throw FontImportError.duplicate(family)
        }

        let id = UUID()
        let fileName = "\(id.uuidString).\(ext)"
        let destination = Self.fontsDirectory.appendingPathComponent(fileName)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            throw FontImportError.copyFailed(error.localizedDescription)
        }
        if let failure = Self.register(destination, family: family) {
            try? FileManager.default.removeItem(at: destination)
            throw FontImportError.registrationFailed(failure)
        }

        let imported = ImportedFont(id: id, family: family, postScriptNames: postScriptNames,
                                    fileName: fileName, importedAt: Date())
        fonts.append(imported)
        fonts.sort { $0.family.localizedCompare($1.family) == .orderedAscending }
        saveMetadata()
        select(family)
        return imported
    }

    /// Removes the file and metadata. A font already registered in this
    /// process stays usable until the app restarts; the settings page says so.
    func delete(_ font: ImportedFont) {
        fonts.removeAll { $0.id == font.id }
        try? FileManager.default.removeItem(at: Self.fileURL(for: font))
        saveMetadata()
        if selectedFamily == font.family { select(nil) }
    }

    // MARK: - Storage

    private static var fontsDirectory: URL {
        CodaDirectories.applicationSupport("Fonts")
    }

    private static var metadataURL: URL {
        fontsDirectory.appendingPathComponent("metadata.json")
    }

    private static func fileURL(for font: ImportedFont) -> URL {
        fontsDirectory.appendingPathComponent(font.fileName)
    }

    private static func loadMetadata() -> [ImportedFont] {
        guard let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([ImportedFont].self, from: data) else {
            return []
        }
        return decoded.filter {
            FileManager.default.fileExists(atPath: fileURL(for: $0).path)
        }
    }

    private func saveMetadata() {
        guard let data = try? JSONEncoder().encode(fonts) else { return }
        try? data.write(to: Self.metadataURL, options: .atomic)
    }

    /// Registers a font file with CoreText for this process. Returns an
    /// error message, or nil on success (already-registered counts).
    /// `CTFontManagerRegisterFontsForURL` rejects some perfectly readable
    /// fonts on iOS with a generic failure, so fall back to registering
    /// the graphics font from the file data, and finally accept the font
    /// if its family already resolves (e.g. it duplicates a system font).
    @discardableResult
    private static func register(_ url: URL, family: String? = nil) -> String? {
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
            return nil
        }
        let urlError = error?.takeRetainedValue()
        // kCTFontManagerErrorAlreadyRegistered: re-importing or a second
        // launch path registering the same file is not a failure.
        if let urlError, CFErrorGetCode(urlError) == 105 { return nil }

        if let data = try? Data(contentsOf: url),
           let provider = CGDataProvider(data: data as CFData),
           let cgFont = CGFont(provider) {
            var graphicsError: Unmanaged<CFError>?
            if CTFontManagerRegisterGraphicsFont(cgFont, &graphicsError) {
                return nil
            }
            if let graphicsError,
               CFErrorGetCode(graphicsError.takeRetainedValue()) == 105 {
                return nil
            }
        }

        if let family, isFamilyAvailable(family) { return nil }

        if let urlError {
            let description = (CFErrorCopyDescription(urlError) as String?) ?? "未知错误"
            return "\(description)（错误码 \(CFErrorGetCode(urlError))）"
        }
        return "未知错误"
    }

    /// Whether CoreText already resolves this family name to a real font
    /// (registered earlier in the process, or shipped with the system).
    private static func isFamilyAvailable(_ family: String) -> Bool {
        let attributes = [kCTFontFamilyNameAttribute: family] as CFDictionary
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes)
        let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
        return (CTFontCopyFamilyName(font) as String) == family
    }
}

extension Font {
    /// `Font.app(size:weight:design:)` routed through the imported font:
    /// with a custom family the design is ignored and the weight is matched
    /// against the family's faces (single-weight fonts render as-is or with
    /// synthesized emphasis, per CoreText); without one this is the system
    /// font exactly as before. Missing glyphs fall back automatically.
    static func app(size: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font {
        let size = size * FontManager.storedScale
        if let family = FontManager.storedFamily {
            return .custom(family, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: design)
    }

    /// A semantic text style routed through the imported font, keeping
    /// Dynamic Type scaling via `relativeTo:`.
    static func appText(_ style: TextStyle, weight: Weight? = nil) -> Font {
        let family = FontManager.storedFamily
        if family == nil, FontManager.storedScale == 1 {
            let base = Font.system(style)
            return weight.map { base.weight($0) } ?? base
        }
        #if os(iOS)
        let size: CGFloat = switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
        #else
        let size: CGFloat = switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        case .footnote, .caption: 10
        case .caption2: 9
        @unknown default: 13
        }
        #endif
        let effectiveWeight = weight ?? (style == .headline ? .semibold : .regular)
        if let family {
            return .custom(family, size: size * FontManager.storedScale, relativeTo: style).weight(effectiveWeight)
        }
        return .system(size: size * FontManager.storedScale, weight: effectiveWeight)
    }

    /// Environment font for text that sets no font of its own; nil keeps the
    /// system default untouched.
    static var appEnvironment: Font? {
        guard FontManager.storedFamily != nil else { return nil }
        return appText(.body)
    }
}

extension View {
    /// Applies the imported font to unstyled text in this subtree.
    @ViewBuilder
    func appFontEnvironment() -> some View {
        if let font = Font.appEnvironment {
            environment(\.font, font)
        } else {
            self
        }
    }
}
