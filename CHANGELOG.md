# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

## [2.5.0] - 2026-12-16

### 更新摘要
- 新增：运行设置的「图形渲染」开关新增 **Mesa OpenGL** 选项，按需下载 Mesa 26.3.1 运行库并通过轻量符号链接目录注入，解决 macOS 原生 OpenGL 缺少 3.1 及兼容模式导致 *Fate/stay night REMASTERED* 等游戏无法启动的问题（不修改游戏原目录与共享前缀）。
- 改进：启动日志检测到纯 OpenGL 游戏时，自动给出可一键采纳的切换「Mesa OpenGL」建议。
- 改进：应用内检查更新现在支持国内镜像瞬态断连重试与自动回退 GitHub 更新源，不再因偶发 DNS 解析波动或 Cloudflare 瞬时断开而直接弹出「更新错误」。

### Added
- Added `mesa` (「Mesa OpenGL」) option under `LaunchSwitch.graphics` backed by on-demand `deps-v4` (`gala-mesa-26.3.1-win.tar.xz`, x64/x86 `opengl32.dll` + `libgallium_wgl.dll`) and `ManagedRuntimeComponent.mesaOpenGL`.
- Added `MesaOpenGLOverlayManager` to detect each executable's 32/64-bit PE architecture and inject matching Mesa DLLs via a per-game symlink directory under `LaunchOverlays/<game-id>` with `opengl32=native,builtin`, `GALLIUM_DRIVER=llvmpipe`, and `LP_NUM_THREADS=4`, without modifying user game directories or shared prefixes.
- Added `LaunchObservation` advice for pure OpenGL games (`usesOpenGLOnly`) suggesting one-click switching to `graphics=mesa`.

### Changed
- Added `UpdateFeedFallback` (in `GalaKit`) and `AppUpdater` (Sparkle delegate + `SPUUserDriver` wrapper) so in-app update checks try the `gala.feng7.cn` mirror first, retry once on transient TLS/connection drops, and transparently fall back to GitHub Releases' `appcast.xml` on DNS, timeout, HTTP, or signature failures without flashing an error alert.

## [2.4.0] - 2026-11-27

### 更新摘要
- 新增：运行设置里加入独立的「新式视频解码（Media Foundation）」开关，可直接在通用环境（`common`）等任意环境下按需开启或关闭，无需为播放 MP4 影片而整体切换运行环境，也不会改动其他游戏的环境。
- 修复：修复 Wine 11.6 中 `winegstreamer.dll` 将音频包截断在 16 KB 上限的缺陷，解决部分高码率 WMA Pro 音轨 WMV 影片（如 D.C.5 过场动画）播放时卡死的问题；现有已安装的 Wine 会在启动时自动原位修补，无需重新下载。
- 改进：运行建议检测到 Media Foundation 视频时改为推荐直接打开「新式视频解码」开关；并在出现 WMA 音频包截断报错时补充禁用 `wmadmod` 的保底建议。

### Added
- Added a per-game `LaunchSwitch.mediaFoundation` (「新式视频解码」: `auto` / `on` / `off`) that injects `gala-mf-runtime-1.1` at launch and downloads it on demand without building a separate prefix; `GameRuntime.needsMediaPreparation(for:)` avoids unnecessary preparation UI when the GStreamer registry is already current and no WMV overlay applies.
- Added `ProfileFeature.wmvAudioOverlay` so *Amakano 3*'s loose `movie/*.wmv` PCM audio transcode overlay stays scoped to `artemis-mf-d3d11` instead of triggering whenever Media Foundation is enabled on another profile.
- Added `WineManager.patchWineGStreamerAudioSampleLimitIfNeeded(forWineBinary:)` to idempotently raise Wine Staging 11.6's hardcoded 16 KB (`0x4000`) audio sample buffer cap in 32-bit and 64-bit `winegstreamer.dll` (`wm_reader_read_stream_sample`) to 64 KB (`0x10000`) after exact unique byte-fingerprint matching.

### Changed
- Added `HKCU\Software\Wine\MediaFoundation\DisableGstByteStreamHandler = 1` to `common.json` so games in `common` and derived profiles can decode Media Foundation MP4 videos immediately when the `mediaFoundation` launch switch is enabled (triggers a fast in-place registry refresh for existing `common` prefixes).
- Updated `LaunchObservation` advice to recommend enabling `LaunchSwitch.mediaFoundation` (`mediaFoundation=on`) instead of switching the entire profile to `artemis-mf-d3d11`, and added a fallback rule suggesting `wmadmod=disabled` when logs show `wmadmod.dll` with `"Input packet too small"`.

### Fixed
- Fixed DirectShow/WMV3 + high-bitrate WMA Pro (`block_align > 16384`, e.g. 20,434 bytes in D.C.5) cutscenes deadlocking inside `quartz` due to Wine 11.6's 16 KB audio sample cap in `winegstreamer.dll`.

## [2.3.1] - 2026-11-26

### 更新摘要
- 改进：Wine 运行时、字体、辅助工具、DXMT、媒体运行时和应用内更新现在优先从国内加速镜像（`gala.feng7.cn`）下载，网络异常时自动回退 GitHub，降低国内首次装机卡顿。
- 改进：所有运行时依赖下载现已支持瞬态断连退避重试、断线自动续传与完整 SHA256 校验，不再因偶发断网从头重下。

### Added
- Added `scripts/r2-upload.sh` and `scripts/sync-deps-to-r2.sh`, and extended `.github/workflows/release.yml` and `scripts/release.sh` to mirror release DMGs and a signed mirror `appcast.xml` to Cloudflare R2 (`gala.feng7.cn`) alongside GitHub Releases.

### Changed
- `WineManager` now resolves Gala-managed GitHub release assets to `[mirror, github]` candidates, checks HTTP status codes before accepting a download, retries fast transient TLS/connection resets with 1 s / 3 s backoff, resumes mid-transfer drops via `URLSession` resume data, streams SHA256 verification for all managed dependencies (including `deps-v1`), and falls back to GitHub automatically on error or checksum mismatch.
- Switched Sparkle `SUFeedURL` to `https://gala.feng7.cn/releases/latest/appcast.xml` while keeping GitHub's `appcast.xml` published for earlier versions.

## [2.3.0] - 2026-11-26

### 更新摘要
- 改进：运行设置里的建议文字现在可以直接选中复制，还支持点一下「采纳」自动填入对应的运行环境、开关或 DLL 设置。
- 改进：重新梳理了运行设置与各弹窗的界面排版，统一为更克制的圆角卡片、细滚动条与玻璃按钮，跟随系统明暗外观。
- 修复：应用菜单栏（如「关于 Gala」「设置…」「退出 Gala」）与更新提示现在统一显示为简体中文，不再中英混杂。

### Added
- `LaunchObservation` and `GameRuntime.adviceItems(for:)` now attach structured one-click actions (target profile, launch switches, and DLL overrides) to actionable runtime advice; `RunSettingsView` makes advice text selectable and adds a per-item 「采纳」 button that applies the recommendation in place.

### Changed
- Redesigned `RunSettingsView` and secondary sheets (`ImportProfileView`, `HelpRequestView`, `FailureView`, `UnusedPrefixesView`, `AddGameView`) around adaptive translucent cards (`GalaSheetCard`), hairline dividers, compact menu pickers, subtle hover-pill links, and pure glass buttons on macOS 26+ while keeping macOS 14/15 fallbacks.
- Enforced macOS overlay scrollbars across scrollable views so connecting an external mouse no longer introduces thick legacy scrollbar tracks.

### Fixed
- Declared Simplified Chinese (`zh-Hans`) in `project.yml` (`developmentLanguage` and `CFBundleLocalizations`) so macOS system menus, file panels, and Sparkle update dialogs render in Chinese alongside Gala's UI.

## [2.2.2] - 2026-11-26

### 更新摘要
- 修复：使用 Media Foundation 播放 H.264/MP4 片头视频（如 D.C.5 汉化版）时，因为缺少 GStreamer 解析插件导致有声音但黑屏。
- 改进：运行建议现在能识别 Direct2D（`DrawDeviceD2D*` / `d2d1`）游戏，不再误推荐开启不兼容的 DXMT，并直接给出禁用插件以回退 D3D9 渲染的提示。

### Fixed
- Updated the Media Foundation runtime bundle to `gala-mf-runtime-1.1`, adding GStreamer 1.28.2 `libgstvideoparsersbad.dylib` (`h264parse`), `libgstaudioparsers.dylib` (`aacparse`), and `libgstisomp4.dylib` so Media Foundation H.264/AAC MP4 videos decode instead of playing audio with a black screen.
- `LaunchObservation` now reports `Direct2D` when `d2d1.dll` is loaded, stops recommending DXMT when Direct2D is layered over D3D11 (DXMT v0.80 lacks `IDXGISurface`), and advises disabling KiriKiri Z `DrawDeviceD2D*` plugins (such as `DrawDeviceD2Dv2=disabled`) so the game falls back to D3D9.

## [2.2.1] - 2026-11-05

### 更新摘要
- 修复：在 macOS 14 和 15 上，游戏页面的「···」按钮点了没有反应。

### Fixed
- The game page's ··· button opens its menu again on macOS 14 and 15, where an invisible menu laid over an ordinary button never received the click. On macOS 15 and later the button now pops up the menu itself, so it keeps the same glass as its neighbours; macOS 14 uses a plain menu button.

## [2.2.0] - 2026-10-14

### 更新摘要
- 新建运行环境快了很多：需要单独环境的游戏不再从头安装，而是从通用环境复制一份再补上自己的部分。白色相簿 2、家族计画的环境从几分钟缩短到十几秒，也几乎不多占磁盘。
- 只改了 DLL 设置的运行环境（包括你自己写的）不再需要单独的环境，改完直接启动就生效。
- 运行环境文件可以写环境变量、启动参数和文字区域了，「把当前配置导出为文件…」导出的是完整的配置。
- 可以直接导入 AI 写的运行环境：把求助信息贴给 AI，它回一段内容，在游戏页面的「···」菜单里点「导入运行环境…」粘贴进去。Gala 会先列出它要装什么、改什么，确认后自动用到这个游戏上。
- 运行设置里，运行环境下面多了一行摘要和「详情」，能看到这个环境基于谁、装了什么、改了什么。
- 「设置 → 运行环境」里能看到自己导入的运行环境，并逐个删除。「设置 → 数据」里可以找出没有游戏在用的环境，由你决定删不删。
- 修复：运行设置里填的启动参数以前会让游戏启动不了。
- 已经配置好的游戏不受影响。

### Added
- 导入运行环境… in the game page's ··· menu takes a profile as pasted text or a dropped file: one JSON object, with the rest of a chat reply around it ignored, including braces the prose has of its own. Two different profiles in one paste are refused rather than chosen between. Before anything is written it lists what the file itself asks for and what it inherits, whether a new prefix is needed, and whether it replaces one of the user's own. A misspelt field name, an unknown base, an id that belongs to a bundled profile, and an attempt to set a variable Gala manages are refused with the reason. Without an id one is made from the name. On confirming, the game is pointed at it and configured.
- A pasted profile written on top of one of the user's earlier imports is saved flat: the earlier one's contents are folded in and the file is built on the bundled profile beneath it. Its prefix still starts as a copy of the earlier attempt's, so only what is new gets installed, and the import page offers to delete the earlier attempt when no other game or profile uses it. An assistant can go on writing only its latest change while the list holds one environment per game.
- What a pasted profile merely repeats from its base is dropped, and what it removes from its base is listed. Naming one spelling of a DLL (`quartz` or `*quartz`) now changes or removes both.
- Settings list the user's own profiles with the games using each and delete them one at a time; a profile that another of the user's profiles is built on cannot be deleted until that one is. Deleting moves its games back to their engine's default and removes the prefix it owns.
- Settings can find the prefixes no game points at and delete the ones the user ticks. Nothing is deleted on its own: a prefix can hold the saves of a game that used to run in it. The shared `common` prefix is listed unticked.
- The help request tells an assistant that it may answer with such a profile, lists the fields, and carries the current profile's full contents.
- Run settings show what the selected environment is made of: a summary under the picker and the full list in a popover, each line with the file it comes from.

### Changed
- A profile now has two halves. `components` and `registry` go into the prefix; `wine`, `dllOverrides`, and the new `environment`, `launchArguments`, and `locale` are passed at every launch and are no longer written into it. Both are inherited along `base`.
- A profile's prefix is the nearest one in its `base` chain that installs something. A profile that only changes launch settings runs in its base's prefix and needs no configuring.
- A new prefix is cloned from its nearest built ancestor and only what the profile adds is installed. Measured: `leaf` and `do-kizunar` 12 s each, `siglus-engine` 75 s, where each took minutes. A profile without a `base` is still built from scratch.
- `common` no longer lists DLL overrides: winetricks sets the same ones when it installs the components.
- Prefixes built by earlier versions keep working as they are. Their markers are accepted by profile and version and rewritten in the new format when found current.
- 把当前配置导出为文件… writes the environment variables, launch arguments, and locale into the file instead of a note asking to set them by hand.

### Fixed
- The black window on the first launch of a Media Foundation game came back whenever the video component's plugin index was present but out of date: after the runtime was downloaded again, or when the data folder had been copied from elsewhere. The index is now rebuilt before the game starts in those cases too, not only when it is missing.
- Launch arguments typed in run settings were put before the game's executable, where Wine took the first one for the program to run. They now follow it.

## [2.1.0] - 2026-10-13

### 更新摘要
- 游戏页面会出现「查看建议」：Gala 记下游戏上次运行时实际用到的图形和视频组件，据此告诉你可以试什么；求助信息里也会带上这些内容。
- 运行设置里多了「文字区域」开关：想玩日文原版游戏时选日文，相当于转区。
- 吉里吉里（KiriKiri）游戏和较新的 Artemis 游戏现在和其他游戏共用同一个运行环境，新添加游戏时少建环境、少占空间。已经配置好的游戏不受影响。
- 修复：甜蜜女友 3 这类游戏配置后第一次启动会黑屏并自动退出。
- 修复：游戏页面的「···」按钮比旁边的按钮小。
- Summer Pockets 等 SiglusEngine 游戏：把游戏设置里的影片播放方式改成 MCI 后，片头可以正常播放（默认方式仍然放不出来，会被跳过）。
- 封面右键菜单里可以直接「复制求助信息…」；求助信息会提示引擎是否认得不准、启动文件是否加了壳。

### Added
- Every launch records which DLLs Wine loaded, and Gala reads from that what the game really used: D3D9 or D3D11, DirectShow, Media Foundation, MCI, the Windows Media Player control. Diagnostics show it, and where it points at something to try (D3D11 without DXMT, the Wine shell of Windows Media Player, Media Foundation outside its environment) the game page offers 查看建议 and run settings list the advice.
- A profile can carry `advice`: one thing the user has to do themselves, shown the same way. `siglus-engine` uses it for the MCI setting.
- A third per-game switch in run settings, 文字区域: start the game in a Japanese locale, for Japanese originals that fail, show mojibake, or cannot find their files under the Chinese one. It takes effect at the next launch without reconfiguring. `gala-cli` takes it as `--switch locale=ja`.
- 复制求助信息… is also in the cover's right-click menu on the library wall.
- Diagnostics and the help request carry the runtime environment's own notes, so a catch its author knew about reaches whoever reads them.
- Diagnostics say when the engine label was taken from VNDB because nothing in the game folder identified it, and when the launch file looks like it was wrapped by a protector. The second is a hint for reading a crash; it does not stop a launch.

### Changed
- KiriKiri games now run in the `common` environment, and `artemis-d3d11` shares `common`'s Wine prefix instead of building its own. A library with BGI, KiriKiri, and Artemis D3D11 games needs one prefix where it needed three. Games already configured are left exactly where they are: KiriKiri ones stay on the old environment, now listed as "KiriKiri（旧）".

### Fixed
- Engine detection counted the same kind of evidence once per file, so sixty BGI archives scored 6000, and the XP3 header it looked for matched no real archive, leaving KiriKiri to pass on the file extension alone. Each kind now counts once and the header is the real one. Detection results for the ten games on hand are unchanged.
- SiglusEngine games (Summer Pockets REFLECTION BLUE) showed a black picture with sound for the opening movie when the game was set to play movies through MCI. The environment now uses Wine's own DirectShow, which draws it. The game's default, the Windows Media Player control, still does not work here: the movie is skipped until the setting is changed in the game.
- The ··· button on the game page was drawn smaller than the buttons beside it in the released build (and square on macOS 15). It now uses the same button as the others.
- The first launch of a Media Foundation Artemis game (アマカノ3) after configuring showed a black window for most of a minute and then quit. The video component's plugin index is now built before the game starts, which takes a few seconds.
- A game whose releases use different engines (an original and a re-release on another engine) is no longer labelled with one of them by guesswork when nothing in its folder identifies the engine. It is added as unknown and runs in `common`.

## [2.0.0] - 2026-10-13

### Added
- User runtime profiles: a JSON file dropped into `Profiles/` in Gala's data directory becomes a selectable runtime environment, building on a bundled one through `base`. A broken file is skipped and reported instead of stopping the app.
- A game can be pointed at any profile by hand. `gala-cli profiles` lists them, `gala-cli use <game> <profile>` switches and saves, and `--profile` tries one for a single run.
- Run settings on the game page (the sliders button next to launch): pick the runtime profile, set the two switches, and fill in custom DLL overrides, environment variables, and launch arguments. "把当前配置导出为文件…" writes the result as a profile file someone else can use.
- Two per-game switches that take effect at the next launch without reconfiguring: 视频播放方式 (automatic, Windows original, or Wine's own DirectShow) and 图形渲染 (automatic, DXMT, or Wine's own). `gala-cli` accepts them as `--switch video=builtin` and lists them in `guide`.
- "复制求助信息…" on the game page (in the ··· menu and on a failed launch): previews, then copies, a self-contained text with the diagnostics, the settings that can be changed, and how to phrase an answer, ready to paste into an AI assistant or an issue. "导出诊断信息…" saves the diagnostics as a text file.
- A failed launch opens a sheet once with Wine's error lines, "换个运行环境试试" (opens the run settings) and "复制求助信息…". Afterwards the status line keeps a "查看原因" link; the page itself no longer shifts.
- `gala-cli`, a command-line tool inside the app bundle (`Gala.app/Contents/MacOS/gala-cli`): `list`, `diagnose`, `configure`, `launch`, and `guide`, with `--json` output. `configure` and `launch` accept one-off `--profile`, `--dll`, `--env`, and `--locale` options for trying a change without saving it.
- Diagnostics report for a game: versions, engine detection candidates with scores and reasons, runtime profile and state, launch settings, the game directory listing, and an excerpt of the last Wine log. Paths under the home directory are shortened to `~`.
- Wine output of the last three launches of each game is kept under `Logs/` in Gala's data directory.
- In-app updates through Sparkle: Gala checks for new versions, shows the release notes, and downloads and installs the update. Updates are verified against Gala's own signing key.

### Changed
- Runtime profiles are now JSON files bundled with the app instead of Swift code. Prefixes configured by earlier versions stay valid; a prefix configured from here on also remembers a fingerprint of its recipe, so a later change to its profile is noticed automatically.
- New main window: a wall of covers with the filters in the toolbar and no sidebar; clicking a cover opens the game's own page, which uses the cover art as a dark backdrop. Controls use the system glass material on macOS 26 and later and an ordinary material on older systems.
- The runtime environment sheet is now a standard Settings window (⌘,) with General, Runtime, and Data tabs; the two destructive actions sit on their own tab.
- Covers show the original-script title instead of the romanised one.
- The game page shows the Chinese title, the developer and release date, the VNDB rating with its vote count, the average time to finish, whether a Chinese version exists (official, fan translation, or none), and the engine. These are fetched from VNDB when a game is added and stored with it; games added earlier fetch them the first time their page is opened.
- Favourite and completed are icon buttons next to the launch button on the game page.
- Games can be added by dropping a game folder or an .exe anywhere on the window, from the dashed tile at the end of the cover wall, or with File → 添加游戏… (⌘N). The toolbar no longer has an add button.
- Adding a game opens the file picker straight away, then a redesigned sheet for matching it against VNDB.
- Ren'Py, RPG Maker, and Unity games now run through Wine in the `common` profile. Native launch only worked when a `.app` sat next to the selected exe and otherwise left the game unlaunchable. Existing entries on those engines go back to "配置环境".
- The two Artemis D3D11 profiles no longer copy DXMT's DLLs into the prefix or install a native `d3dcompiler_47`: neither had any effect, and the copy replaced the native `quartz` and `amstream` the profile had just installed. A profile now only needs `"wine": "dxmt"`. Prefixes configured by earlier versions stay valid.
- Launches from the app now keep Wine's error lines in the log (`WINEDEBUG=fixme-all` instead of `-all`), so the first failed launch already has something to show. `gala-cli launch` still records more.
- The README now states what is verified to run and how to get other games going; the list of verified games is generated into `docs/compatibility.md` from the profile files. Issue templates ask for the help text.
- `Gala.xcodeproj` is no longer committed; generate it with `xcodegen generate`.
- The bundle build number now equals the version number.

### Fixed
- Games written for Japanese Windows that pick their text font by name (BGI, for one) can switch between Song and Hei typefaces again: 穢翼のユースティア's 宋体/黑体 option used to change nothing. They are drawn in SimSong and STHeiti, which fit the size those games ask for. Both are Apple fonts that macOS downloads on request; Gala asks for them while creating a runtime environment and uses STSong and Arial Unicode MS if that fails. Settings → 运行环境 has a 可选字体 row that shows whether they are installed, downloads them, and applies them to environments that already exist, including ones configured by 1.x.
- VNDB matches now fill in the game description; the search request never asked for it.
- `宋体` and `黑体` font substitutes are registered under their real names instead of literal `\u` escape text.

### Removed
- The manual update check that only opened the latest DMG; Sparkle replaces it.
- Unused game tags, VNDB detail request, and `BottleConfig` `windowsVersion` / `winetricksComponents` fields. Libraries saved by this version cannot be opened by 1.2.1 or earlier.
- Homebrew winetricks fallback; Gala only uses its managed copy.
- Unused `rpg-maker` and `unity` runtime profiles and their untested presets.
- `docs/plans/`. The findings that still hold moved to `docs/runtime-lessons.md`.
- `CLAUDE.md`; `AGENTS.md` is the only agent guide.

## [1.2.1] - 2026-06-05

### Added
- `artemis-mf-d3d11` runtime profile for Artemis/iarsys D3D11 games that use Media Foundation WMV playback, such as 甜蜜女友3 / アマカノ3.
- Gala-owned `deps-v3` Media Foundation runtime dependency for `artemis-mf-d3d11`.
- Per-game Media Foundation movie overlays that keep original game files untouched while preparing compatible WMV audio tracks.

### Changed
- App version metadata is synchronized to `1.2.1` / build `6`.
- Gala now shows a lightweight startup loading view and loads the library, runtime migrations, and runtime status asynchronously after the window appears.
- Runtime-profile migrations now mark each game with the migration rules version and selected executable path so already-current entries skip future engine scans until the rules or executable change.
- Adding a game now runs local engine detection in the background instead of blocking the file-selection flow.
- `artemis-d3d11` runtime profile version is now `4` so existing configured prefixes can be flagged for one-time reconfiguration.
- `artemis-mf-d3d11` runtime profile version is now `2` so existing configured prefixes can install the Media Foundation runtime and registry changes.
- Artemis/iarsys D3D11 detection now splits DirectShow-style games from Media Foundation-style games by scanning local executable imports instead of putting all iarsys/D3D11 games in one bottle.
- Existing Media Foundation Artemis D3D11 library entries migrate from `artemis-d3d11` to `artemis-mf-d3d11` and require runtime reconfiguration.
- Runtime configuration now uses profile markers to skip repeated preset installation for new games sharing an already-current prefix.

### Fixed
- DirectShow-style Artemis/iarsys D3D11 WMV clips and OP movies now use the DirectShow/LAV video chain, including `.dat` files that contain ASF/WMV video, while keeping DXMT rendering isolated from `d3d11`/`dxgi` overrides.
- Wine 11.6 DirectShow no longer gets stuck on `File Source (Async.)` for ASF/WMV clips disguised as `.dat`; Gala now removes the bad `.dat` extension mapping and routes ASF content signatures to LAV Splitter Source.
- Media Foundation Artemis D3D11 games such as 甜蜜女友3 / アマカノ3 no longer share the DirectShow-focused `artemis-d3d11` bottle used by Hamidashi-style games.
- 甜蜜女友3 / アマカノ3 Media Foundation WMV playback now uses a Gala media compatibility layer: Wine MF is routed through the FFmpeg backend, GStreamer/FFmpeg runtime paths are injected only for this profile, and WMA audio inside `movie/*.wmv` is converted to PCM in a cached overlay.

## [1.2.0] - 2026-06-05

### Added
- Manual update checks backed by GitHub Releases, with release notes and links to the latest DMG or release page.
- Versioned `library.json` document format while keeping compatibility with the legacy top-level array format.
- Migration-safe library saves that create a backup before runtime profile migrations overwrite `library.json`.
- Runtime profile markers for configured Wine prefixes so future versions can detect outdated profile configurations without deleting bottles.
- Library load failure UI that prevents Gala from silently treating a broken library as an empty library.

### Changed
- App version metadata is synchronized to `1.2.0` / build `5` so update comparisons can use the bundle version reliably.
- Runtime profile migrations now write through the migration-safe save path.

### Fixed
- Manual update checks now ignore Gala dependency-bundle releases such as `deps-v2` and select the latest App version release instead.

## [1.1.2] - 2026-06-05

### Added
- `artemis-d3d11` runtime profile for modern Artemis/iarsys D3D11 games such as 甜蜜女友3 / アマカノ3.
- Gala-managed DXMT v0.80 builtin dependency, downloaded from Gala release assets only when the `artemis-d3d11` profile is configured.
- Local engine detection scoring for mixed file sets, so iarsys/PFS/D3D11 signatures can override XP3 patch archives.

### Changed
- Artemis/iarsys D3D11 games now launch with a DXMT Wine variant instead of the default Wine runtime.
- Existing misdetected Artemis D3D11 library entries in KiriKiri/Artemis/unknown profiles migrate to `artemis-d3d11` and require runtime reconfiguration.

### Fixed
- Black screen with audio in 甜蜜女友3 / アマカノ3 under the common/KiriKiri Wine profiles.

## [1.1.1] - 2026-05-06

### Added
- Runtime-profile selection policy that prefers local engine signatures, then falls back to VNDB release engine metadata.
- VNDB release filtering for engine fallback so non-Windows releases and patch releases do not affect Wine profile selection.
- Ikura GDL / Family Project detection and a separate `do-kizunar` runtime profile for 家族計画 追憶.
- Migration for existing 家族計画 entries that had previously been configured in `common`.

### Changed
- Treat `common` as the shared default Wine profile for unknown and DirectShow-based engines instead of maintaining a separate base/legacy split.
- Keep special VNDB engine aliases guarded by local signatures: `Ikura GDL` only selects the Family Project profile when local Family Project files are present, and `AQUAPLUS Engine` only selects Leaf when local Leaf/WHITE ALBUM2 files are present.
- Add the validated LAV Audio WMA switches (`wma`, `wmapro`, `wmalossless`) to the common DirectShow preset.
- Keep 家族計画's builtin `quartz` and `G:\` registry path requirements isolated from BGI/AUGUST games.

### Fixed
- 家族計画 追憶 now starts and plays its OP through its own Wine profile without contaminating `common`.
- BGI games such as 穢翼のユースティア and 大図書館の羊飼い stay on the native/builtin DirectShow chain in `common`.
- WHITE ALBUM2 keeps its Leaf-specific LAV RGB/WMA configuration in the `leaf` profile instead of sharing those stricter overrides with other games.

## [1.1.0] - 2026-05-05

### Added
- Explicit runtime configuration flow: newly added Wine games now show "配置环境" before they can be launched.
- Separate "移除运行环境" and "从库中移除" actions so play records can be preserved independently from Wine configuration.
- Runtime environment page with dependency checks, one-click repair, Wine configuration cleanup, and full local data cleanup.
- Download and setup progress for Wine, fonts, helper tools, Wine extraction, and per-engine preset components.
- Post-reset recovery screen that lets the user reinstall the runtime environment or quit after clearing all local data.
- App-owned winetricks cache under `~/Library/Application Support/Gala/Cache/winetricks`.

### Changed
- Reuse Wine prefixes by runtime profile instead of creating a separate bottle for every game.
- Delete a Wine prefix by default only when the removed game is its last configured user.
- Download Gala-managed Wine, font, cabextract, and winetricks assets from the Gala release dependency bundle.
- Route winetricks through Gala-managed helper tools and cache paths instead of relying on user-level Homebrew or global caches.

### Fixed
- Wine launcher sessions no longer flip back to idle as soon as a small game launcher spawns the real child process.
- Clearing Wine configuration now marks affected games as needing runtime configuration again.
- Clearing all local data no longer leaves the running app with missing library/cache directories.
- Missing or failed helper-tool downloads can be repaired from the runtime environment page.

## [1.0] - 2026-05-05

### Added
- Project design document
- README and project scaffolding
- Leaf/AQUAPLUS engine detection and preset support for WHITE ALBUM2.
- Legacy DirectShow video preset for Artemis, NScripter, YU-RIS, and RealLive engines.
- Wine launch diagnostics that keep meaningful crash output while suppressing harmless graphics capability noise.

### Changed
- Install Source Han Sans SC Regular into every Wine bottle and map common CJK / legacy Windows UI fonts to it.
- Configure Wine window metric fonts and font smoothing for CJK system dialogs, menus, and message boxes.
- Share the `quartz` / `amstream` / `lavfilters` video component preset across engines that use legacy DirectShow playback.
- Use a stricter Leaf/AQUAPLUS video preset with builtin DirectShow routing and RGB-only LAV output.
- Update README compatibility notes for the verified BGI, Leaf/AQUAPLUS, and KiriKiri test games.

### Fixed
- CJK text rendering as square boxes in Wine-hosted Win32 dialogs and UI chrome.
- WHITE ALBUM2 OP/video playback failures and long black-screen waits during movie startup.
- 秽翼のユースティア OP playback and startup delay caused by an incomplete DirectShow / LAV path.
- False "game quickly exited" errors when Wine emitted harmless MoltenVK / Vulkan warnings such as `EXT_texture_array' is not supported`.
