# 20260417_171053_stage5_validation_and_asset_pipeline_hardening

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 5：验证、回归与边界复核”实施后，本轮工作区里实际保留下来的代码改动与验证结论。
- 文件名前缀时间戳 `20260417_171053` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码、实际构建日志与运行日志，但没有直接粘贴原始 `git diff`。
- 本记录生成前，阶段 5 最终只保留了 2 个代码文件改动：`Tools/AssetPipeline/generate_runtime_mesh_assets.sh` 与 `Tools/AssetPipeline/ObjMeshImporter.swift`。阶段 5 中间验证时一度被改脏的 `GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json`、`GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json`，已经在本轮内通过 importer 去噪逻辑恢复为“内容不变就不再写回”的稳定状态，因此没有继续留在最终 changes 里。
- 本阶段除了运行时验证，还额外修复了两个在验证中暴露的根因问题：
  1. asset importer 在 iOS 构建环境下仍可能被宿主 toolchain / `SDKROOT` 污染；
  2. importer 每次 build 都刷新 `generatedAt`，导致生成资源无语义变化也被反复改脏。

## 当前改动概览

```bash
# 文件路径: 阶段 5 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short -- "Tools/AssetPipeline/ObjMeshImporter.swift" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh" "GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json" "GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json"
# 功能说明: 下面是生成本记录前，与阶段 5 直接相关的最终 changes；生成资源文件已经不再被本轮构建改脏。
 M Tools/AssetPipeline/ObjMeshImporter.swift
 M Tools/AssetPipeline/generate_runtime_mesh_assets.sh
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 5 最终相关路径）
# 函数/命令: git diff --stat -- "Tools/AssetPipeline/ObjMeshImporter.swift" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh" "GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json" "GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json"
# 功能说明: 下面是本轮阶段 5 最终保留下来的文件级增量统计。
 Tools/AssetPipeline/ObjMeshImporter.swift          | 56 ++++++++++++++++++++--
 .../AssetPipeline/generate_runtime_mesh_assets.sh  |  9 ++--
 2 files changed, 56 insertions(+), 9 deletions(-)
```

## 1. `generate_runtime_mesh_assets.sh`：把 importer 的宿主编译器和 `SDKROOT` 固定到 macOS

阶段 5 的 iOS 构建回归中，虽然构建可以通过，但仍出现过 `using sysroot for 'iPhoneOS' but targeting 'MacOSX'` 的 warning。根因不是 mesh 内容本身，而是 asset importer 这个“宿主上运行的 Swift CLI 工具”仍然会部分继承当前构建上下文里的 toolchain / `SDKROOT`。这意味着脚本虽然显式传了 `-sdk "$HOST_SDKROOT"`，但 `swiftc` 的来源和外层 `SDKROOT` 仍不够稳定。

修改前：

```sh
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/作用域: 顶层脚本入口 / swiftc 调用段
# 修改前功能: 只显式指定 `-sdk "$HOST_SDKROOT"`，但 `swiftc` 仍优先受当前构建环境里的 toolchain 与 `SDKROOT` 影响。
PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
SWIFTC_BIN="${TOOLCHAIN_DIR:-}/usr/bin/swiftc"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

cleanup() {
    rm -f "$IMPORTER_BIN"
}

trap cleanup EXIT

if [ ! -x "$SWIFTC_BIN" ]; then
    SWIFTC_BIN="$(xcrun --find swiftc)"
fi

"$SWIFTC_BIN" \
    -sdk "$HOST_SDKROOT" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift" \
    -o "$IMPORTER_BIN"
```

修改后：

```sh
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/作用域: 顶层脚本入口 / swiftc 调用段
# 修改后功能: 通过 `xcrun --sdk macosx --find swiftc` 与 `SDKROOT="$HOST_SDKROOT"` 双重固定宿主编译环境，确保 importer 始终按 macOS host tool 编译。
PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
HOST_SWIFTC_BIN="$(xcrun --sdk macosx --find swiftc)"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

cleanup() {
    rm -f "$IMPORTER_BIN"
}

trap cleanup EXIT

SDKROOT="$HOST_SDKROOT" \
"$HOST_SWIFTC_BIN" \
    -sdk "$HOST_SDKROOT" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift" \
    -o "$IMPORTER_BIN"
```

这一步不是“压 warning”，而是把根因收掉：无论当前是 macOS build 还是 iOS build，生成 mesh 资源的 CLI 都明确使用 macOS host 编译器和 macOS host SDK，不再借道当前 target 的环境变量。

## 2. `ObjMeshImporter.swift`：把“每次 build 都改脏资源”改成“仅语义变化才写回”

阶段 5 验证时，构建完成后 `low_poly_car_1.meshasset.json` 和 `mesh_manifest.json` 会因为 `generatedAt` 更新时间而进入 dirty 状态，即使 mesh 顶点、索引、bounds、manifest entry 完全没变。这会直接污染工作区，也会让后续阶段的记录与提交噪音变大。

### 2.1 `run(options:)` 输出入口：从直接写 asset 改成先稳定化 `generatedAt`

修改前：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: static func run(options:) / private static func writeJSON(_:to:)
// 修改前功能: `run` 直接把本轮生成的 asset JSON 落盘；`writeJSON` 每次都原子写回，即使内容与已有文件完全相同。
private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)

        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName
        )

        let assetFilename = "\(options.assetID).meshasset.json"
        let assetURL = options.outputDirectory.appendingPathComponent(assetFilename)
        try writeJSON(result.asset, to: assetURL)
        try updateManifest(
            at: options.manifestURL,
            with: result.manifestEntry
        )
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }
}
```

修改后：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: static func run(options:) / private static func writeAsset(_:to:) / private static func stabilizedAssetTimestamp(for:existingAssetURL:) / private static func writeJSON(_:to:)
// 修改后功能: 如果 asset 除 `generatedAt` 外没有任何语义变化，就复用旧时间戳；如果编码后的字节完全相同，则直接跳过写盘。
private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)

        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName
        )

        let assetFilename = "\(options.assetID).meshasset.json"
        let assetURL = options.outputDirectory.appendingPathComponent(assetFilename)
        try writeAsset(result.asset, to: assetURL)
        try updateManifest(
            at: options.manifestURL,
            with: result.manifestEntry
        )
    }

    private static func writeAsset(_ asset: MeshRuntimeAsset, to url: URL) throws {
        let stabilizedAsset = stabilizedAssetTimestamp(
            for: asset,
            existingAssetURL: url
        )
        try writeJSON(stabilizedAsset, to: url)
    }

    private static func stabilizedAssetTimestamp(
        for asset: MeshRuntimeAsset,
        existingAssetURL: URL
    ) -> MeshRuntimeAsset {
        guard let existingData = try? Data(contentsOf: existingAssetURL),
              let existingAsset = try? JSONDecoder().decode(MeshRuntimeAsset.self, from: existingData) else {
            return asset
        }

        var comparableAsset = asset
        comparableAsset.generatedAt = existingAsset.generatedAt
        guard comparableAsset == existingAsset else {
            return asset
        }

        var stabilizedAsset = asset
        stabilizedAsset.generatedAt = existingAsset.generatedAt
        return stabilizedAsset
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        if let existingData = try? Data(contentsOf: url), existingData == data {
            return
        }
        try data.write(to: url, options: .atomic)
    }
}
```

这条链路解决的是 asset 文件本身的稳定性：如果 `MeshRuntimeAsset` 真正内容没变，就不会仅因为“这次是新的生成时间”而制造一次假改动。

### 2.2 `updateManifest(at:with:)`：只在 manifest 语义变化时推进 `generatedAt`

修改前：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: private static func updateManifest(at:with:)
// 修改前功能: 只要执行 importer，就会刷新 manifest 的 `generatedAt` 并重新写回文件，因此即使 entry 不变也会把 `mesh_manifest.json` 改脏。
private static func updateManifest(
    at manifestURL: URL,
    with entry: MeshAssetManifestEntry
) throws {
    let generatedAt = ISO8601DateFormatter().string(from: Date())
    let manifest: MeshAssetManifest
    if FileManager.default.fileExists(atPath: manifestURL.path) {
        do {
            let data = try Data(contentsOf: manifestURL)
            var decoded = try JSONDecoder().decode(MeshAssetManifest.self, from: data)
            decoded.meshes.removeAll(where: { $0.assetID == entry.assetID })
            decoded.meshes.append(entry)
            decoded.meshes.sort(by: { $0.assetID < $1.assetID })
            decoded.generatedAt = generatedAt
            decoded.generatedBy = "Tools/AssetPipeline/ObjMeshImporter.swift"
            manifest = decoded
        } catch {
            throw ObjMeshImporterError.manifestDecodingFailed(manifestURL, error)
        }
    } else {
        manifest = MeshAssetManifest(
            generatedBy: "Tools/AssetPipeline/ObjMeshImporter.swift",
            generatedAt: generatedAt,
            meshes: [entry]
        )
    }

    let directory = manifestURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try writeJSON(manifest, to: manifestURL)
}
```

修改后：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: private static func updateManifest(at:with:) / private static func stabilizedManifestTimestamp(for:existingManifest:)
// 修改后功能: 只有 manifest 语义内容真的变化时才保留新的 `generatedAt`；如果唯一差异只是时间戳，则回收旧时间戳并保持文件不改脏。
private static func updateManifest(
    at manifestURL: URL,
    with entry: MeshAssetManifestEntry
) throws {
    let generatedAt = ISO8601DateFormatter().string(from: Date())
    let manifest: MeshAssetManifest
    if FileManager.default.fileExists(atPath: manifestURL.path) {
        do {
            let data = try Data(contentsOf: manifestURL)
            var decoded = try JSONDecoder().decode(MeshAssetManifest.self, from: data)
            let existingManifest = decoded
            decoded.meshes.removeAll(where: { $0.assetID == entry.assetID })
            decoded.meshes.append(entry)
            decoded.meshes.sort(by: { $0.assetID < $1.assetID })
            decoded.generatedBy = "Tools/AssetPipeline/ObjMeshImporter.swift"
            decoded.generatedAt = generatedAt
            manifest = stabilizedManifestTimestamp(
                for: decoded,
                existingManifest: existingManifest
            )
        } catch {
            throw ObjMeshImporterError.manifestDecodingFailed(manifestURL, error)
        }
    } else {
        manifest = MeshAssetManifest(
            generatedBy: "Tools/AssetPipeline/ObjMeshImporter.swift",
            generatedAt: generatedAt,
            meshes: [entry]
        )
    }

    let directory = manifestURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try writeJSON(manifest, to: manifestURL)
}

private static func stabilizedManifestTimestamp(
    for manifest: MeshAssetManifest,
    existingManifest: MeshAssetManifest
) -> MeshAssetManifest {
    var comparableManifest = manifest
    comparableManifest.generatedAt = existingManifest.generatedAt
    guard comparableManifest == existingManifest else {
        return manifest
    }

    var stabilizedManifest = manifest
    stabilizedManifest.generatedAt = existingManifest.generatedAt
    return stabilizedManifest
}
```

这一步解决的是 manifest 文件的稳定性：在 `mesh_manifest.json` 只存在“本轮生成时间不同”而没有“资产条目内容变化”的情况下，不再无意义推进 `generatedAt`。

## 3. 阶段 5 运行、构建与边界验证

本阶段不是只改工具链脚本，还实际完成了 plan 里要求的运行态验证与边界复核。下面记录与本轮改动直接相关的关键证据。

```bash
# 文件路径: 阶段 5 构建验证（GameEngine_Ver_2.xcodeproj）
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination ...
# 功能说明: 下面是本轮阶段 5 修正后的关键构建回归结果。
xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 结果: BUILD SUCCEEDED

xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 结果: BUILD SUCCEEDED
# 结果说明: iOS 构建日志中不再出现 `using sysroot for 'iPhoneOS' but targeting 'MacOSX'`。
```

```bash
# 文件路径: macOS 运行时验证（GameEngine_Ver_2.app）
# 函数/命令: open -n ".../GameEngine_Ver_2.app" / screencapture / log show --last "1m" --predicate "process == 'GameEngine_Ver_2'"
# 功能说明: 下面摘录的是阶段 5 手动运行验证的关键日志，覆盖资源加载、present、resize 与 focus 生命周期。
2026-04-17 16:47:34.337 ... [MeshAssetStore] kind=assetLoaded assetID=low_poly_car_1 submeshCount=5 vertexBytes=136992 indexBytes=45576
2026-04-17 16:49:40.403 ... [GameRuntime] kind=lifecycle event=focusLost state=paused focus=unfocused pauseReason=focusLost frame=3339 ...
2026-04-17 16:49:48.471 ... [GameRuntime] kind=lifecycle event=focusGained state=running focus=focused pauseReason=none frame=3339 presentation={logicalSize=(900.0,592.0) surfacePixelSize=(1800.0,1184.0) drawablePixelSize=(1800.0,1184.0) ...}
2026-04-17 16:49:48.806 ... [CombinedMetalFrameDrawer] kind=presentedFrame frame=3360 viewportCount=1 drawablePixelSize=(1800.0,1184.0)
```

补充说明：

- 阶段 5 中实际抓取了多张 macOS 屏幕截图，确认窗口内已经可见 `LowPolyCar1`，并且相隔数秒后相机轨道会导致车体朝向变化，不是静态贴图或停滞帧。
- `focusLost` 与 `focusGained` 两条日志的 frame 都是 `3339`，说明失焦期间没有继续推进运行帧；恢复焦点后才继续 present，符合“不要提交陈旧帧”的边界要求。
- `focusGained` 时 `presentation.logicalSize` 与 `drawablePixelSize` 已更新到 `900 x 592 / 1800 x 1184`，说明 resize 后新的 surface / drawable 尺寸已经进入正式渲染链。

## 4. 本轮没有发生的改动

- 本轮没有改 `GameEngine_Ver_2/Runtime/GameRuntime.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift`、`GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift` 等正式运行时链路。
- 本轮没有引入运行时 OBJ 解析，也没有把大块 mesh 数据塞回 snapshot。
- 本轮最终没有保留任何 `GameEngine_Ver_2/Assets/RuntimeMeshes/*.json` 的语义改动；阶段 5 结束时，这两份生成资源已经恢复为“内容不变则不改脏”的状态。
- 本轮没有提交 git commit。

## 验证结论

- 阶段 5 的运行态验证目标已完成：macOS 实际显示车模，轨道相机正常，resize / focus lost / focus gained 后没有出现生命周期异常或陈旧帧继续推进。
- 阶段 5 的构建验证目标已完成：macOS / iOS 构建都通过，asset importer 的 host toolchain / `SDKROOT` 污染问题已从脚本根部收敛。
- 阶段 5 额外修掉了生成资源反复改脏的根因：现在只有 `Tools/AssetPipeline/ObjMeshImporter.swift` 与 `Tools/AssetPipeline/generate_runtime_mesh_assets.sh` 保留在最终 changes 里，生成出的 mesh 资产文件不会再因为纯时间戳变化而污染工作区。
