import Foundation

public struct MediaFoundationRuntime: Sendable {
    public let rootURL: URL
    public let gStreamerRegistryURL: URL

    public init(rootURL: URL, gStreamerRegistryURL: URL) {
        self.rootURL = rootURL
        self.gStreamerRegistryURL = gStreamerRegistryURL
    }
}

public struct WineLaunchConfig: Sendable {
    public struct DriveMapping: Sendable {
        public let driveLetter: String
        public let targetPath: String
    }

    public let arguments: [String]
    public let workingDirectory: URL?
    public let driveMapping: DriveMapping?

    public static func buildEnvironment(
        game: Game,
        wineBinary: URL,
        mediaFoundationRuntime: MediaFoundationRuntime? = nil,
        debug: Bool = false,
        recipe: RuntimeRecipe? = nil
    ) -> [String: String] {
        let recipe = recipe ?? ProfileStore.bundled.recipe(for: game)
        var env = ProcessInfo.processInfo.environment

        env["WINEPREFIX"] = game.bottleConfig.prefixPath
        env["LANG"] = game.launchLocale(recipe: recipe)
        env["LC_ALL"] = game.launchLocale(recipe: recipe)
        // Errors are always kept, so the first failed launch already has something to show, and so is which DLLs
        // load as native or builtin: `LaunchObservation` reads from them what the game really uses. Debug adds fixme lines.
        env["WINEDEBUG"] = debug ? "+loaddll" : "fixme-all,+loaddll"
        env["MVK_CONFIG_LOG_LEVEL"] = "0"

        // Only set DYLD_FALLBACK_LIBRARY_PATH if the lib directories actually exist.
        // Setting it to non-existent paths overrides system defaults and breaks Wine.
        let wineRoot = wineBinary
            .deletingLastPathComponent().deletingLastPathComponent()
        let libExternal = wineRoot.appendingPathComponent("lib/external").path
        let lib = wineRoot.appendingPathComponent("lib").path
        let existingLibPaths = [libExternal, lib].filter {
            FileManager.default.fileExists(atPath: $0)
        }
        if !existingLibPaths.isEmpty {
            prependLibraryPaths(existingLibPaths, to: &env)
        }

        if game.usesMediaFoundationRuntime(recipe: recipe), let mediaFoundationRuntime {
            applyMediaFoundationRuntime(mediaFoundationRuntime, to: &env)
        }

        let usesMesaOpenGL = game.usesMesaOpenGL(recipe: recipe)
        if usesMesaOpenGL {
            // Software llvmpipe avoids macOS's missing OpenGL 3.1 / Compatibility Profile and
            // MoltenVK's current Zink limitations; cap worker threads so menus stay responsive.
            env["GALLIUM_DRIVER"] = "llvmpipe"
            env["LP_NUM_THREADS"] = "4"
        }

        // The profile's choices first, then the game's switches and hand-written ones on top.
        var baseOverrides = recipe?.preset.dllOverrides ?? [:]
        if usesMesaOpenGL, baseOverrides["opengl32"] == nil {
            baseOverrides["opengl32"] = "native,builtin"
        }
        let dllOverrides = baseOverrides.merging(game.launchDLLOverrides) { _, own in own }
        if !dllOverrides.isEmpty {
            env["WINEDLLOVERRIDES"] = dllOverrides.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        }

        // The profile's first, so what the user typed for this one game wins.
        for (key, value) in (recipe?.environment ?? [:]).merging(game.bottleConfig.environment, uniquingKeysWith: { _, own in own }) {
            env[key] = value
        }

        return env
    }

    private static func applyMediaFoundationRuntime(
        _ runtime: MediaFoundationRuntime,
        to env: inout [String: String]
    ) {
        let lib = runtime.rootURL.appendingPathComponent("lib")
        let pluginDir = runtime.rootURL.appendingPathComponent("lib/gstreamer-1.0")
        let scanner = runtime.rootURL.appendingPathComponent("libexec/gstreamer-1.0/gst-plugin-scanner")

        if FileManager.default.fileExists(atPath: lib.path) {
            prependLibraryPaths([lib.path], to: &env)
        }
        if FileManager.default.fileExists(atPath: pluginDir.path) {
            env["GST_PLUGIN_PATH_1_0"] = pluginDir.path
            env["GST_PLUGIN_SYSTEM_PATH_1_0"] = ""
        }
        if FileManager.default.isExecutableFile(atPath: scanner.path) {
            env["GST_PLUGIN_SCANNER_1_0"] = scanner.path
        }

        env["GST_REGISTRY"] = runtime.gStreamerRegistryURL.path
        env["GST_REGISTRY_FORK"] = "no"
    }

    private static func prependLibraryPaths(_ paths: [String], to env: inout [String: String]) {
        let existing = env["DYLD_FALLBACK_LIBRARY_PATH"] ?? ""
        let all = paths + (existing.isEmpty ? [] : [existing])
        env["DYLD_FALLBACK_LIBRARY_PATH"] = all.joined(separator: ":")
    }

    public static func resolve(game: Game, recipe: RuntimeRecipe? = nil) throws -> WineLaunchConfig {
        let recipe = recipe ?? ProfileStore.bundled.recipe(for: game)
        let exeURL = URL(fileURLWithPath: game.executablePath)
        let gameDir = exeURL.deletingLastPathComponent()
        let exeName = exeURL.lastPathComponent
        let shouldMapGameDirectory = recipe?.features.contains(.gameDriveG) == true ||
            !gameDir.path.canBeConverted(to: .ascii)

        if !shouldMapGameDirectory {
            return WineLaunchConfig(
                // The game's arguments follow its executable; before it, Wine would take the first one for the program to run.
                arguments: [exeName] + game.launchArguments(recipe: recipe),
                workingDirectory: gameDir,
                driveMapping: nil
            )
        }

        // Map the game directory as G: for non-ASCII paths and for games whose
        // install registry points at G:\.
        let dosdevices = URL(fileURLWithPath: game.bottleConfig.prefixPath)
            .appendingPathComponent("dosdevices")
        try FileManager.default.createDirectory(at: dosdevices, withIntermediateDirectories: true)
        let gDrive = dosdevices.appendingPathComponent("g:")
        try? FileManager.default.removeItem(at: gDrive)
        try FileManager.default.createSymbolicLink(
            atPath: gDrive.path, withDestinationPath: gameDir.path
        )

        return WineLaunchConfig(
            arguments: ["g:\\" + exeName] + game.launchArguments(recipe: recipe),
            workingDirectory: gameDir,
            driveMapping: DriveMapping(driveLetter: "g:", targetPath: gameDir.path)
        )
    }
}
