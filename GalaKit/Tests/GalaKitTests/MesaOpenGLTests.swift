import Foundation
import Testing
@testable import GalaKit

struct MesaOpenGLTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gala-mesa-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makePEExecutable(at url: URL, machine: UInt16) throws {
        var bytes = [UInt8](repeating: 0, count: 0x90)
        // MZ signature
        bytes[0] = 0x4D
        bytes[1] = 0x5A
        // e_lfanew = 0x80
        bytes[0x3C] = 0x80
        // PE\0\0
        bytes[0x80] = 0x50
        bytes[0x81] = 0x45
        bytes[0x82] = 0x00
        bytes[0x83] = 0x00
        // COFF Machine
        bytes[0x84] = UInt8(machine & 0xFF)
        bytes[0x85] = UInt8((machine >> 8) & 0xFF)
        try Data(bytes).write(to: url)
    }

    private func makeFakeMesaRuntime(at root: URL) throws -> MesaOpenGLRuntime {
        let fm = FileManager.default
        for arch in ["x64", "x86"] {
            let dir = root.appendingPathComponent(arch)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for name in MesaOpenGLRuntime.dllNames {
                try Data("\(arch)-\(name)".utf8).write(to: dir.appendingPathComponent(name))
            }
        }
        return MesaOpenGLRuntime(rootURL: root)
    }

    @Test func detectsExecutablePEArchitecture() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let x64Exe = dir.appendingPathComponent("game64.exe")
        let x86Exe = dir.appendingPathComponent("game32.exe")
        let junkExe = dir.appendingPathComponent("junk.exe")

        try makePEExecutable(at: x64Exe, machine: 0x8664)
        try makePEExecutable(at: x86Exe, machine: 0x014C)
        try Data("not a pe".utf8).write(to: junkExe)

        #expect(MesaOpenGLOverlayManager.executableArchitecture(at: x64Exe) == .x64)
        #expect(MesaOpenGLOverlayManager.executableArchitecture(at: x86Exe) == .x86)
        #expect(MesaOpenGLOverlayManager.executableArchitecture(at: junkExe) == .x64)
    }

    @Test func overlayLinksMatchingArchDLLsAndPreservesUserFiles() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let gameDir = dir.appendingPathComponent("Game")
        let overlaysDir = dir.appendingPathComponent("Overlays")
        let runtimeDir = dir.appendingPathComponent("Mesa")
        try FileManager.default.createDirectory(at: gameDir, withIntermediateDirectories: true)

        let exe = gameDir.appendingPathComponent("fsn2.exe")
        try makePEExecutable(at: exe, machine: 0x8664)
        try Data("pack".utf8).write(to: gameDir.appendingPathComponent("data.bin"))
        let runtime = try makeFakeMesaRuntime(at: runtimeDir)

        let game = Game(title: "Fate", executablePath: exe.path, engine: .unknown)
        let manager = MesaOpenGLOverlayManager(overlaysDirectory: overlaysDir)
        let launchGame = try manager.prepareLaunchGame(for: game, runtime: runtime)

        let overlayRoot = overlaysDir.appendingPathComponent(game.id.uuidString)
        #expect(launchGame.executablePath == overlayRoot.appendingPathComponent("fsn2.exe").path)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: overlayRoot.appendingPathComponent("opengl32.dll").path)
            == runtime.dllDirectory(for: .x64).appendingPathComponent("opengl32.dll").path)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: overlayRoot.appendingPathComponent("libgallium_wgl.dll").path)
            == runtime.dllDirectory(for: .x64).appendingPathComponent("libgallium_wgl.dll").path)
        // Original game folder remains untouched.
        #expect(!FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("opengl32.dll").path))

        // Regular files written by the game inside the overlay (e.g. local config) are preserved across re-sync,
        // while stale symlinks are cleaned up.
        let savedConfig = overlayRoot.appendingPathComponent("user.cfg")
        try Data("saved=1".utf8).write(to: savedConfig)
        let staleLink = overlayRoot.appendingPathComponent("removed.dat")
        try FileManager.default.createSymbolicLink(atPath: staleLink.path, withDestinationPath: "/tmp/nonexistent")

        _ = try manager.prepareLaunchGame(for: game, runtime: runtime)
        #expect(FileManager.default.fileExists(atPath: savedConfig.path))
        #expect(!FileManager.default.fileExists(atPath: staleLink.path))
    }

    @Test func overlaySelectsX86DLLsFor32BitExecutable() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let gameDir = dir.appendingPathComponent("Game32")
        try FileManager.default.createDirectory(at: gameDir, withIntermediateDirectories: true)
        let exe = gameDir.appendingPathComponent("old32.exe")
        try makePEExecutable(at: exe, machine: 0x014C)
        let runtime = try makeFakeMesaRuntime(at: dir.appendingPathComponent("Mesa"))

        let game = Game(title: "Old32", executablePath: exe.path, engine: .unknown)
        let manager = MesaOpenGLOverlayManager(overlaysDirectory: dir.appendingPathComponent("Overlays"))
        let launchGame = try manager.prepareLaunchGame(for: game, runtime: runtime)
        let overlayRoot = URL(fileURLWithPath: launchGame.executablePath).deletingLastPathComponent()

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: overlayRoot.appendingPathComponent("opengl32.dll").path)
            == runtime.dllDirectory(for: .x86).appendingPathComponent("opengl32.dll").path)
    }

    @Test func mesaGraphicsSwitchBuildsEnvironmentAndDisablesDXMT() {
        var game = Game(
            title: "Fate",
            executablePath: "/tmp/fsn2.exe",
            engine: .artemisD3D11
        )
        game.launchSwitches = [LaunchSwitch.graphics.id: "mesa"]
        #expect(game.forcesDXMTWine == false)
        #expect(game.forcesMesaOpenGL == true)
        #expect(game.usesMesaOpenGL(recipe: ProfileStore.bundled.recipe(id: "common")) == true)

        let env = WineLaunchConfig.buildEnvironment(
            game: game,
            wineBinary: URL(fileURLWithPath: "/tmp/wine/bin/wine"),
            recipe: ProfileStore.bundled.recipe(id: "common")
        )
        #expect(env["GALLIUM_DRIVER"] == "llvmpipe")
        #expect(env["LP_NUM_THREADS"] == "4")
        #expect(env["WINEDLLOVERRIDES"]?.contains("opengl32=native,builtin") == true)

        // User-supplied environment variables override the Mesa defaults.
        game.bottleConfig.environment["LP_NUM_THREADS"] = "2"
        let customEnv = WineLaunchConfig.buildEnvironment(
            game: game,
            wineBinary: URL(fileURLWithPath: "/tmp/wine/bin/wine"),
            recipe: ProfileStore.bundled.recipe(id: "common")
        )
        #expect(customEnv["LP_NUM_THREADS"] == "2")
    }

    @Test func launchObservationSuggestsMesaForPureOpenGLGames() {
        let openGLLog = """
        0024:trace:loaddll:build_module Loaded L"C:\\windows\\system32\\OPENGL32.dll" at 000000007BC50000: builtin
        0024:trace:loaddll:build_module Loaded L"C:\\windows\\system32\\dinput8.dll" at 00006FFFFB120000: builtin
        """
        let observation = LaunchObservation(log: openGLLog)
        #expect(observation.usesOpenGLOnly == true)

        let advice = observation.adviceItems(usesDXMTWine: false, usesMediaFoundationRuntime: false, usesMesaOpenGL: false)
        #expect(advice.count == 1)
        #expect(advice[0].message.contains("Mesa OpenGL"))
        #expect(advice[0].action == .init(launchSwitches: [LaunchSwitch.graphics.id: "mesa"]))

        let alreadyEnabled = observation.adviceItems(usesDXMTWine: false, usesMediaFoundationRuntime: false, usesMesaOpenGL: true)
        #expect(alreadyEnabled.isEmpty)
    }

    @Test func exportedProfileIncludesMesaOpenGLManagedComponent() throws {
        let base = try #require(ProfileStore.bundled.recipe(id: "common"))
        var game = Game(
            title: "Fate",
            executablePath: "/tmp/fsn2.exe",
            engine: .unknown
        )
        game.launchSwitches = [LaunchSwitch.graphics.id: "mesa"]
        let exported = game.exportedProfile(base: base)
        #expect(exported.managedComponents == ["mesaOpenGL"])
        #expect(exported.wine == .standard)

        let store = try ProfileStore(files: ProfileStore.bundledFiles + [exported])
        let resolved = try #require(store.recipe(id: exported.id))
        #expect(resolved.usesMesaOpenGL == true)
        #expect(resolved.bottleID == "common")
        #expect(store.detail(of: resolved).rows.contains { $0.label == "图形组件" && $0.value.contains("Mesa OpenGL") })
    }

    @Test func wineBinaryForLaunchRequiresMesaRuntimeWhenEnabled() throws {
        let home = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: home) }

        let wineManager = WineManager(baseURL: home)
        let wineBin = wineManager.wineDirectory
            .appendingPathComponent(WineManager.wineVersionName)
            .appendingPathComponent("bin/wine")
        try FileManager.default.createDirectory(at: wineBin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: wineBin)

        var game = Game(
            title: "Fate",
            executablePath: "/tmp/fsn2.exe",
            engine: .unknown,
            isRuntimeConfigured: true
        )
        game.launchSwitches = [LaunchSwitch.graphics.id: "mesa"]
        let runtime = GameRuntime(wineManager: wineManager)
        #expect(throws: LaunchBlocker.mesaOpenGLMissing) {
            _ = try runtime.wineBinaryForLaunch(game)
        }
        #expect(LaunchBlocker.mesaOpenGLMissing.requiresReconfiguration == true)
    }
}
