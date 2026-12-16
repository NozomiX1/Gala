import Foundation

public struct MesaOpenGLRuntime: Equatable, Sendable {
    public enum Architecture: String, Equatable, Sendable {
        case x64
        case x86
    }

    public static let dllNames = ["opengl32.dll", "libgallium_wgl.dll"]

    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public func dllDirectory(for architecture: Architecture) -> URL {
        rootURL.appendingPathComponent(architecture.rawValue)
    }

    public func dllURLs(for architecture: Architecture) -> [URL] {
        let directory = dllDirectory(for: architecture)
        return Self.dllNames.map { directory.appendingPathComponent($0) }
    }
}

public enum MesaOpenGLOverlayError: Error, LocalizedError, Equatable, Sendable {
    case missingDLL(String)

    public var errorDescription: String? {
        switch self {
        case .missingDLL(let path):
            return "缺少 Mesa OpenGL 组件文件：\(path)"
        }
    }
}

/// Builds a lightweight symlink overlay directory next to Gala's data folder so Mesa's
/// `opengl32.dll` and `libgallium_wgl.dll` take precedence over Wine's `system32` without
/// touching the user's original game directory or shared Wine prefix.
public struct MesaOpenGLOverlayManager: Sendable {
    private let overlaysDirectory: URL

    public init(overlaysDirectory: URL) {
        self.overlaysDirectory = overlaysDirectory
    }

    public func prepareLaunchGame(for game: Game, runtime: MesaOpenGLRuntime) throws -> Game {
        let sourceExecutable = URL(fileURLWithPath: game.executablePath)
        let sourceRoot = sourceExecutable.deletingLastPathComponent()
        let architecture = Self.executableArchitecture(at: sourceExecutable)
        let mesaDLLs = runtime.dllURLs(for: architecture)

        let fm = FileManager.default
        for dll in mesaDLLs where !fm.fileExists(atPath: dll.path) {
            throw MesaOpenGLOverlayError.missingDLL(dll.path)
        }

        let overlayRoot = overlaysDirectory.appendingPathComponent(game.id.uuidString)
        try fm.createDirectory(at: overlayRoot, withIntermediateDirectories: true)

        let mesaNamesLower = Set(MesaOpenGLRuntime.dllNames.map { $0.lowercased() })
        try syncRootEntries(from: sourceRoot, to: overlayRoot, overridingLowercasedNames: mesaNamesLower)

        for dll in mesaDLLs {
            let destination = overlayRoot.appendingPathComponent(dll.lastPathComponent)
            try replaceWithSymbolicLink(at: destination, to: dll, allowReplacingRegularItem: true)
        }

        var launchGame = game
        launchGame.executablePath = overlayRoot
            .appendingPathComponent(sourceExecutable.lastPathComponent)
            .path
        return launchGame
    }

    /// Reads the Windows PE COFF machine field (`0x014C` -> x86, `0x8664` / `0xAA64` -> x64).
    /// Falls back to `.x64` when the file cannot be parsed as a PE executable.
    public static func executableArchitecture(at executableURL: URL) -> MesaOpenGLRuntime.Architecture {
        guard let handle = try? FileHandle(forReadingFrom: executableURL) else { return .x64 }
        defer { try? handle.close() }

        guard let dosHeader = try? handle.read(upToCount: 0x40),
              dosHeader.count >= 0x40,
              dosHeader[0] == 0x4D, dosHeader[1] == 0x5A else {
            return .x64
        }

        let peOffset = UInt64(dosHeader[0x3C])
            | (UInt64(dosHeader[0x3D]) << 8)
            | (UInt64(dosHeader[0x3E]) << 16)
            | (UInt64(dosHeader[0x3F]) << 24)

        guard (try? handle.seek(toOffset: peOffset)) != nil,
              let peHeader = try? handle.read(upToCount: 6),
              peHeader.count == 6,
              peHeader[0] == 0x50, peHeader[1] == 0x45, peHeader[2] == 0x00, peHeader[3] == 0x00 else {
            return .x64
        }

        let machine = UInt16(peHeader[4]) | (UInt16(peHeader[5]) << 8)
        switch machine {
        case 0x014C:
            return .x86
        case 0x8664, 0xAA64:
            return .x64
        default:
            return .x64
        }
    }

    private func syncRootEntries(
        from sourceRoot: URL,
        to overlayRoot: URL,
        overridingLowercasedNames: Set<String>
    ) throws {
        let fm = FileManager.default
        let entries = try fm.contentsOfDirectory(
            at: sourceRoot,
            includingPropertiesForKeys: nil,
            options: []
        ).filter { $0.lastPathComponent != ".DS_Store" }

        var expectedNames = Set(entries.map(\.lastPathComponent))
        for name in MesaOpenGLRuntime.dllNames {
            expectedNames.insert(name)
        }

        let existingOverlayEntries = try fm.contentsOfDirectory(
            at: overlayRoot,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        )
        for entry in existingOverlayEntries
            where !expectedNames.contains(entry.lastPathComponent) && Self.isSymbolicLink(entry) {
            try? fm.removeItem(at: entry)
        }

        for entry in entries where !overridingLowercasedNames.contains(entry.lastPathComponent.lowercased()) {
            let destination = overlayRoot.appendingPathComponent(entry.lastPathComponent)
            try replaceWithSymbolicLink(at: destination, to: entry, allowReplacingRegularItem: false)
        }
    }

    private func replaceWithSymbolicLink(
        at destination: URL,
        to target: URL,
        allowReplacingRegularItem: Bool
    ) throws {
        let fm = FileManager.default
        let targetPath = target.path

        if Self.isSymbolicLink(destination) {
            if let existingTarget = try? fm.destinationOfSymbolicLink(atPath: destination.path),
               existingTarget == targetPath {
                return
            }
            try fm.removeItem(at: destination)
        } else if fm.fileExists(atPath: destination.path) {
            guard allowReplacingRegularItem else { return }
            try fm.removeItem(at: destination)
        }

        try fm.createSymbolicLink(atPath: destination.path, withDestinationPath: targetPath)
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }
}
