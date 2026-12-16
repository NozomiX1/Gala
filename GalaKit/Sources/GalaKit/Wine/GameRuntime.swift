import Foundation

/// Why a game cannot be launched right now.
public enum LaunchBlocker: Error, Equatable, LocalizedError, Sendable {
    case notConfigured
    case wineMissing
    case dxmtMissing
    case mediaFoundationMissing
    case mesaOpenGLMissing
    case bottleMissing
    case presetOutdated
    case stateUnreadable(String)

    /// The stored "configured" flag is wrong and the runtime has to be configured again.
    public var requiresReconfiguration: Bool {
        switch self {
        case .dxmtMissing, .mediaFoundationMissing, .mesaOpenGLMissing, .bottleMissing, .presetOutdated: return true
        case .notConfigured, .wineMissing, .stateUnreadable: return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "请先配置运行环境。"
        case .wineMissing: return "Wine 未安装，请先安装。"
        case .dxmtMissing: return "DXMT 图形运行时未配置，请重新配置运行环境。"
        case .mediaFoundationMissing: return "新式视频组件未下载，请重新配置运行环境。"
        case .mesaOpenGLMissing: return "Mesa OpenGL 图形组件未下载，请重新配置运行环境。"
        case .bottleMissing: return "运行环境不存在或未完成，请重新配置环境。"
        case .presetOutdated: return "运行环境配置已过期，请重新配置环境。"
        case .stateUnreadable(let detail): return "运行环境状态检查失败：\(detail)"
        }
    }
}

/// The steps between "a game in the library" and "a Wine process", shared by the app and gala-cli.
public struct GameRuntime: Sendable {
    public let wineManager: WineManager

    public init(wineManager: WineManager) {
        self.wineManager = wineManager
    }

    private var bottleManager: BottleManager {
        BottleManager(bottlesDirectory: wineManager.bottlesDirectory, wineManager: wineManager)
    }

    /// The recipe this game runs with; pass it to `WineProcess.launch` so a hand-picked profile is honoured.
    public func recipe(for game: Game) -> RuntimeRecipe? {
        wineManager.profiles.recipe(for: game)
    }

    /// Creates the bottle and applies the engine preset, skipping whatever an existing bottle already has.
    public func configure(
        _ game: Game,
        progress: @escaping @Sendable (_ message: String, _ fraction: Double?) -> Void
    ) async throws {
        guard let baseWineBinary = wineManager.wineBinaryURL else { throw LaunchBlocker.wineMissing }
        _ = WineManager.patchWineGStreamerAudioSampleLimitIfNeeded(forWineBinary: baseWineBinary)

        progress("检查运行环境...", nil)
        let bottleManager = bottleManager
        let bottleReady = bottleManager.isBottleReady(for: game)
        let needsBottle = RuntimeConfigurationPolicy.needsRuntimeConfiguration(for: game, bottleReady: bottleReady)
        let needsPreset = RuntimeConfigurationPolicy.needsEnginePreset(
            for: game,
            bottleReady: bottleReady,
            runtimeMarkerStatus: try bottleManager.runtimeMarkerStatus(for: game),
            managedRuntimeReady: wineManager.isManagedRuntimeReady(for: game)
        )

        if needsBottle {
            progress("初始化 Wine 前缀...", nil)
            try await bottleManager.createBottle(for: game)
        }

        // A game can ask for DXMT, Media Foundation, or Mesa OpenGL through its launch switches even when its profile does not.
        if wineManager.usesDXMTWine(for: game) {
            try await wineManager.ensureDXMTWineVariant { progress("正在下载 DXMT 图形运行时...", $0) }
        }
        if wineManager.usesMediaFoundationRuntime(for: game) {
            try await wineManager.ensureMediaFoundationRuntime { progress("正在下载新式视频组件...", $0) }
        }
        if wineManager.usesMesaOpenGL(for: game) {
            try await wineManager.ensureMesaOpenGLRuntime { progress("正在下载 Mesa OpenGL 图形组件...", $0) }
        }

        guard needsBottle || needsPreset else {
            progress("复用已有运行环境...", nil)
            return
        }

        progress("应用引擎预设...", 0)
        try await bottleManager.applyEnginePreset(for: game) { step in
            progress(step.message, step.currentItemProgress ?? step.fraction)
        }
        try bottleManager.writeRuntimeMarker(for: game)
    }

    /// Checks that the game can launch and returns the Wine binary to launch it with.
    public func wineBinaryForLaunch(_ game: Game) throws -> URL {
        guard game.isRuntimeConfigured else { throw LaunchBlocker.notConfigured }
        guard let wineBinary = wineManager.wineBinaryURL(for: game) else {
            throw wineManager.usesDXMTWine(for: game) ? LaunchBlocker.dxmtMissing : LaunchBlocker.wineMissing
        }
        if wineManager.usesMediaFoundationRuntime(for: game), !wineManager.isMediaFoundationRuntimeInstalled {
            throw LaunchBlocker.mediaFoundationMissing
        }
        if wineManager.usesMesaOpenGL(for: game), !wineManager.isMesaOpenGLRuntimeInstalled {
            throw LaunchBlocker.mesaOpenGLMissing
        }

        let bottleManager = bottleManager
        guard bottleManager.isBottleReady(for: game) else { throw LaunchBlocker.bottleMissing }

        let markerStatus: RuntimeMarkerStatus
        do {
            markerStatus = try bottleManager.runtimeMarkerStatus(for: game)
        } catch {
            throw LaunchBlocker.stateUnreadable(error.localizedDescription)
        }
        if RuntimeConfigurationPolicy.needsEnginePreset(
            for: game,
            bottleReady: true,
            runtimeMarkerStatus: markerStatus,
            managedRuntimeReady: wineManager.isManagedRuntimeReady(for: game)
        ) {
            throw LaunchBlocker.presetOutdated
        }
        bottleManager.adoptOlderMarker(for: game)
        _ = WineManager.patchWineGStreamerAudioSampleLimitIfNeeded(forWineBinary: wineBinary)
        return wineBinary
    }

    /// Whether launching this game will actually run WMV overlay preparation or GStreamer registry warmup.
    public func needsMediaPreparation(for game: Game) -> Bool {
        guard let recipe = recipe(for: game), wineManager.usesMediaFoundationRuntime(for: game) else {
            return false
        }
        if recipe.usesWMVAudioOverlay {
            let movieDir = URL(fileURLWithPath: game.executablePath)
                .deletingLastPathComponent()
                .appendingPathComponent("movie")
            if FileManager.default.fileExists(atPath: movieDir.path) {
                return true
            }
        }
        if let runtime = wineManager.mediaFoundationRuntime,
           !Self.isGStreamerRegistryCurrent(
               registry: runtime.gStreamerRegistryURL,
               pluginDirectory: runtime.rootURL.appendingPathComponent("lib/gstreamer-1.0")
           ) {
            return true
        }
        return false
    }

    /// Builds any launch-time overlays (WMV media overlay, GStreamer registry warmup, Mesa OpenGL DLL symlinks)
    /// and returns the game entry to launch. Shared by the app and `gala-cli`.
    public func prepareLaunch(
        for game: Game,
        progress: @escaping @Sendable (MediaCompatibilityProgress) -> Void
    ) async throws -> Game {
        var launchGame = try await prepareMedia(for: game, progress: progress)
        if wineManager.usesMesaOpenGL(for: game) {
            guard let mesaRuntime = wineManager.mesaOpenGLRuntime else {
                throw LaunchBlocker.mesaOpenGLMissing
            }
            let manager = MesaOpenGLOverlayManager(overlaysDirectory: wineManager.launchOverlaysDirectory)
            launchGame = try manager.prepareLaunchGame(for: launchGame, runtime: mesaRuntime)
        }
        return launchGame
    }

    /// Builds the media overlay some profiles need and pre-warms the GStreamer registry; returns the game to actually launch.
    public func prepareMedia(
        for game: Game,
        progress: @escaping @Sendable (MediaCompatibilityProgress) -> Void
    ) async throws -> Game {
        guard let recipe = recipe(for: game), wineManager.usesMediaFoundationRuntime(for: game) else { return game }
        let launchGame: Game
        if recipe.usesWMVAudioOverlay {
            let manager = MediaCompatibilityManager(
                overlaysDirectory: wineManager.mediaOverlaysDirectory,
                ffmpegURL: wineManager.mediaFoundationFFmpegURL
            )
            launchGame = try await manager.prepareLaunchGame(for: game, recipe: recipe, progressHandler: progress)
        } else {
            launchGame = game
        }
        buildGStreamerRegistryIfStale(for: launchGame, recipe: recipe, progress: progress)
        return launchGame
    }

    /// What the latest launch of this game loaded; nil before the first launch.
    public func observation(for game: Game) -> LaunchObservation? {
        guard let url = LaunchLog.latest(gameID: game.id, logsDirectory: wineManager.logsDirectory),
              let log = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let observation = LaunchObservation(log: log)
        return observation.isEmpty ? nil : observation
    }

    /// Things the user could do for this game: what its profile's author says, then what the last launch showed.
    public func adviceItems(for game: Game) -> [RuntimeAdvice] {
        let recipe = recipe(for: game)
        let observed = observation(for: game)?.adviceItems(
            usesDXMTWine: wineManager.usesDXMTWine(for: game),
            usesMediaFoundationRuntime: wineManager.usesMediaFoundationRuntime(for: game),
            usesMesaOpenGL: wineManager.usesMesaOpenGL(for: game)
        ) ?? []
        return [recipe?.advice.map { RuntimeAdvice(message: $0) }].compactMap { $0 } + observed
    }

    public func advice(for game: Game) -> [String] {
        adviceItems(for: game).map(\.message)
    }

    /// Whether GStreamer will accept its index as it is. It rebuilds one that names another plugin folder or is older
    /// than a plugin, and inside the game that rebuild is the black window this exists to prevent: a present file is not enough.
    static func isGStreamerRegistryCurrent(registry: URL, pluginDirectory: URL) -> Bool {
        let fm = FileManager.default
        func modified(_ url: URL) -> Date? { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }
        guard let written = modified(registry),
              let data = try? Data(contentsOf: registry),
              data.range(of: Data((pluginDirectory.path + "/").utf8)) != nil else { return false }
        let plugins = (try? fm.contentsOfDirectory(at: pluginDirectory, includingPropertiesForKeys: nil)) ?? []
        return plugins.allSatisfy { (modified($0) ?? .distantPast) <= written }
    }

    /// GStreamer indexes its plugins the first time it starts. Inside the game that takes most of a minute with the window
    /// black, after which the game quits. Wine's own dxdiag touches the DirectShow filters and gets the same index written in seconds.
    private func buildGStreamerRegistryIfStale(
        for game: Game,
        recipe: RuntimeRecipe,
        progress: @escaping @Sendable (MediaCompatibilityProgress) -> Void
    ) {
        guard let runtime = wineManager.mediaFoundationRuntime,
              !Self.isGStreamerRegistryCurrent(
                  registry: runtime.gStreamerRegistryURL,
                  pluginDirectory: runtime.rootURL.appendingPathComponent("lib/gstreamer-1.0")
              ),
              let wineBinary = try? wineBinaryForLaunch(game) else { return }
        progress(MediaCompatibilityProgress(message: "准备视频组件...", completedUnitCount: 0, totalUnitCount: 0))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gala-dxdiag-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let process = Process()
        process.executableURL = wineBinary
        process.arguments = ["dxdiag", "/whql:off", "/t", "report.txt"]
        process.currentDirectoryURL = directory
        process.environment = WineLaunchConfig.buildEnvironment(
            game: game,
            wineBinary: wineBinary,
            mediaFoundationRuntime: runtime,
            recipe: recipe
        )
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // Best effort: without the index the game still starts, the slow way.
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
        WineProcess.waitForWineDescendants(wineBinary: wineBinary, environment: process.environment)
    }
}

extension Game {
    /// Moves the game to another profile's prefix; nil goes back to its engine's default.
    /// The game then needs configuring, which is instant when that prefix already exists and is current.
    public mutating func useProfile(_ id: String?, bottlesDirectory: URL, profiles: ProfileStore = .bundled) {
        profileID = id
        bottleConfig.prefixPath = id.map { BottleManager.prefixPath(forProfile: $0, bottlesDirectory: bottlesDirectory, profiles: profiles) }
            ?? BottleManager.prefixPath(for: engine, bottlesDirectory: bottlesDirectory, profiles: profiles)
        isRuntimeConfigured = false
    }
}
