# 20260420_131634_stage1_build_time_generated_oval_track_asset

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 1：落地方案B，新增构建期赛道生成器并接入 mesh 资源链”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_131634` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff --stat -- ...`、逐文件 `git diff --no-index --stat /dev/null ...`、当前源码、生成后的 `mesh_manifest.json` / `stadium_oval_track.meshasset.json`、以及本轮 `xcodebuild` 构建输出，但没有直接粘贴原始 `git diff`。
- 本阶段完成的是“在没有外部赛道 authoring 资源的前提下，于构建期参数化生成田径场赛道 OBJ，再继续走现有 importer 产出静态 runtime mesh 资源”，不是运行时 procedural mesh，也不是比赛玩法逻辑本身。
- 本阶段没有切换 `iOSViewController` 到 `RacingGameEngine`，没有实现 `VehicleDynamicsSystem`、HUD、lap timing；当前正式装配路径仍是 preview 链路。

## 当前改动概览

```bash
# 文件路径: 阶段 1 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short -- "GameEngine_Ver_2.xcodeproj/project.pbxproj" "GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json" "GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json" "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift" "Tools/AssetPipeline/ObjMeshImporter.swift" "Tools/AssetPipeline/OvalTrackOBJGenerator.swift" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh"
# 功能说明: 下面是生成本记录前，与阶段 1 直接相关的当前 changes。
 M GameEngine_Ver_2.xcodeproj/project.pbxproj
 M GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
 M GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
 M GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
 M Tools/AssetPipeline/ObjMeshImporter.swift
 M Tools/AssetPipeline/generate_runtime_mesh_assets.sh
?? GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json
?? Tools/AssetPipeline/OvalTrackOBJGenerator.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 1 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2.xcodeproj/project.pbxproj" "GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json" "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift" "Tools/AssetPipeline/ObjMeshImporter.swift" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh"
# 功能说明: 下面是阶段 1 已跟踪文件的增量统计。
 GameEngine_Ver_2.xcodeproj/project.pbxproj         |  3 +
 .../Assets/RuntimeMeshes/mesh_manifest.json        | 25 ++++++-
 GameEngine_Ver_2/Engine/Racing/RaceWorld.swift     |  2 +-
 .../Runtime/Rendering/RenderFrameSnapshot.swift    |  1 +
 .../Shared/Racing/OvalTrackSpecification.swift     | 16 ++++
 Tools/AssetPipeline/ObjMeshImporter.swift          | 35 ++++++++-
 .../AssetPipeline/generate_runtime_mesh_assets.sh  | 87 ++++++++++++++++++----
 7 files changed, 148 insertions(+), 21 deletions(-)
```

```bash
# 文件路径: 阶段 1 新增文件差异统计（逐文件收集 `git diff --no-index --stat /dev/null ...` 输出后整理）
# 函数/命令: git diff --no-index --stat /dev/null "Tools/AssetPipeline/OvalTrackOBJGenerator.swift" ; git diff --no-index --stat /dev/null "GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json"
# 功能说明: 下面是本轮阶段 1 新增文件的文件级增量统计。
 Tools/AssetPipeline/OvalTrackOBJGenerator.swift                |   359 +++++++++++++++++++++
 GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json | 21164 +++++++++++++++++++
 2 files changed, 21523 insertions(+)
```

## 1. `OvalTrackSpecification.swift` + `RaceWorld.swift`：把赛道规格从“可描述”补到“可被生成器和运行时共同消费”

阶段 0 已经把 `OvalTrackSpecification` 与 `RaceTrackConfiguration` 的类型边界立了出来，但还不够支撑阶段 1 的构建期赛道生成器。生成器至少需要“半条直道长度”“半赛道宽度”“内外圈半径”这些派生量，同时运行时 `RaceTrackConfiguration` 也需要切到正式的赛道 asset ID 常量，而不是临时手写字符串。

### 1.1 `OvalTrackSpecification.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
// 函数/作用域: struct OvalTrackSpecification / static let stadiumOval / var lapLength
// 修改前功能: 只提供原始田径场参数和 `lapLength`，还不够支撑构建期网格生成器直接消费。
import Foundation

struct OvalTrackSpecification: Equatable {
    var straightLength: Float
    var turnRadius: Float
    var trackWidth: Float
    var surfaceThickness: Float
    var curbWidth: Float
    var wallPadding: Float
    var spawnProgress: Float
    var spawnLaneOffset: Float

    static let stadiumOval = OvalTrackSpecification(
        straightLength: 28,
        turnRadius: 18,
        trackWidth: 8,
        surfaceThickness: 0.25,
        curbWidth: 0.4,
        wallPadding: 1.5,
        spawnProgress: 0.02,
        spawnLaneOffset: 0
    )

    var lapLength: Float {
        (straightLength * 2) + (2 * Float.pi * turnRadius)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
// 函数/作用域: struct OvalTrackSpecification / var halfStraightLength / var halfTrackWidth / var innerTurnRadius / var outerTurnRadius
// 修改后功能: 在共享赛道规格上新增构建期/运行时共用的派生几何量，让赛道生成器和赛道规则系统使用同一组数学定义。
import Foundation

struct OvalTrackSpecification: Equatable {
    var straightLength: Float
    var turnRadius: Float
    var trackWidth: Float
    var surfaceThickness: Float
    var curbWidth: Float
    var wallPadding: Float
    var spawnProgress: Float
    var spawnLaneOffset: Float

    static let stadiumOval = OvalTrackSpecification(
        straightLength: 28,
        turnRadius: 18,
        trackWidth: 8,
        surfaceThickness: 0.25,
        curbWidth: 0.4,
        wallPadding: 1.5,
        spawnProgress: 0.02,
        spawnLaneOffset: 0
    )

    var lapLength: Float {
        (straightLength * 2) + (2 * Float.pi * turnRadius)
    }

    var halfStraightLength: Float {
        straightLength * 0.5
    }

    var halfTrackWidth: Float {
        trackWidth * 0.5
    }

    var innerTurnRadius: Float {
        max(turnRadius - halfTrackWidth, 0.1)
    }

    var outerTurnRadius: Float {
        turnRadius + halfTrackWidth
    }
}
```

### 1.2 `RaceWorld.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: struct RaceTrackConfiguration
// 修改前功能: 赛道 asset ID 仍然是直接写死的 `RenderMeshAssetID(rawValue: "stadium_oval_track")`，还没接到正式 runtime asset ID 常量。
struct RaceTrackConfiguration: Equatable {
    var renderAssetID: RenderMeshAssetID = RenderMeshAssetID(rawValue: "stadium_oval_track")
    var specification: OvalTrackSpecification = .stadiumOval
    var worldTransform: RenderTransform3D = .identity
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: struct RaceTrackConfiguration
// 修改后功能: 赛道配置改为使用正式 `RenderMeshAssetID.stadiumOvalTrack`，把运行时比赛世界和 build-time 资产 ID 对齐。
struct RaceTrackConfiguration: Equatable {
    var renderAssetID: RenderMeshAssetID = .stadiumOvalTrack
    var specification: OvalTrackSpecification = .stadiumOval
    var worldTransform: RenderTransform3D = .identity
}
```

## 2. `OvalTrackOBJGenerator.swift`：新增构建期田径场赛道 OBJ 生成器

阶段 1 的核心不是“多导入一个静态文件”，而是在**没有外部赛道 authoring 资源**的前提下，用共享规格在构建期生成一个临时 `OBJ`，再复用 importer 走正式资源链。

修改前：

```swift
// 文件路径: Tools/AssetPipeline/OvalTrackOBJGenerator.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 1 之前没有构建期赛道生成器，asset pipeline 只能消费仓库里已有的 OBJ 文件。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: Tools/AssetPipeline/OvalTrackOBJGenerator.swift
// 函数/作用域: GeneratorOptions / OvalTrackOBJGenerator.run(options:) / buildOBJ(specification:objectName:) / stadiumSamples(for:) / OvalTrackOBJGeneratorMain
// 修改后功能: 新增一个构建期 Swift CLI，读取 `OvalTrackSpecification.stadiumOval`，生成田径场式赛道的中间 OBJ，并通过 `@main` 入口供 build script 调用。
import Foundation

private struct GeneratorOptions {
    var outputURL: URL
    var objectName: String
    var preset: String
    // ... 解析 --output / --object-name / --preset ...
}

private enum OvalTrackOBJGenerator {
    static func run(options: GeneratorOptions) throws {
        let specification = try resolveSpecification(preset: options.preset)
        let objectName = sanitizedObjectName(options.objectName)
        let objContents = buildOBJ(
            specification: specification,
            objectName: objectName
        )

        let outputDirectory = options.outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        try objContents.write(to: options.outputURL, atomically: true, encoding: .utf8)
    }

    private static func buildOBJ(
        specification: OvalTrackSpecification,
        objectName: String
    ) -> String {
        let samples = stadiumSamples(for: specification)
        let topY: Float = 0
        let bottomY = -max(specification.surfaceThickness, 0.05)

        // ... 根据中心线采样推导外沿/内沿、上下表面和法线 ...
        // ... 生成 track_surface / track_underside / track_outer_wall / track_inner_wall 四类面 ...
        return lines.joined(separator: "\n")
    }

    private static func stadiumSamples(for specification: OvalTrackSpecification) -> [TrackSample] {
        let targetEdgeLength = min(max(specification.trackWidth * 0.16, 0.75), 1.25)
        let straightSegments = max(Int(ceil(specification.straightLength / targetEdgeLength)), 12)
        let arcSegments = max(Int(ceil((Float.pi * specification.turnRadius) / targetEdgeLength)), 24)

        // ... 下直道、右弯、上直道、左弯四段拼出完整田径场中心线采样 ...
        return samples
    }
}

@main
private struct OvalTrackOBJGeneratorMain {
    static func main() {
        do {
            let options = try GeneratorOptions(arguments: CommandLine.arguments)
            try OvalTrackOBJGenerator.run(options: options)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
}
```

变更说明：

- 这个生成器只在构建期运行，运行时完全看不到它。
- 当前输出的是单 object 的赛道几何，已经足够接入当前 importer 和 mesh renderer 主链。
- 当前没有引入额外材质文件，靠 `usemtl` 名称让 importer 生成默认材质槽位。

## 3. `generate_runtime_mesh_assets.sh` + `project.pbxproj`：从“只导车”升级成“先生成赛道，再统一导入多资产”

阶段 1 之前，构建脚本只编译一个 importer，然后直接导入 `LowPolyCar1.obj`。这对方案B不够，因为赛道 OBJ 并不预存在仓库里，而是需要先临时生成。

### 3.1 `generate_runtime_mesh_assets.sh`

修改前：

```sh
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/作用域: 顶层脚本入口
# 修改前功能: 只编译 `ObjMeshImporter.swift`，然后直接导入 `LowPolyCar1.obj` 一个资源。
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

"$IMPORTER_BIN" \
    --source-root "$PROJECT_ROOT" \
    --input "$PROJECT_ROOT/GameEngine_Ver_2/Assets/LowPolyCar1.obj" \
    --output-dir "$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes" \
    --manifest "$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json" \
    --asset-id low_poly_car_1 \
    --display-name "Low Poly Car 1" \
    --bundle-subdirectory "Assets/RuntimeMeshes"
```

修改后：

```sh
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/作用域: compile_host_tool() / import_mesh_asset() / 顶层脚本入口
# 修改后功能: 先编译赛道生成器和 importer，再在临时目录生成 `stadium_oval_track.obj`，最后统一导入车和赛道两个 runtime mesh 资源。
PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
HOST_SWIFTC_BIN="$(xcrun --sdk macosx --find swiftc)"
GENERATED_ASSET_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/runtime-mesh-assets.XXXXXX")"
IMPORTER_BIN="$GENERATED_ASSET_WORK_DIR/obj-mesh-importer"
TRACK_GENERATOR_BIN="$GENERATED_ASSET_WORK_DIR/oval-track-obj-generator"
GENERATED_TRACK_OBJ="$GENERATED_ASSET_WORK_DIR/stadium_oval_track.obj"
RUNTIME_MESH_OUTPUT_DIR="$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes"
MESH_MANIFEST_PATH="$RUNTIME_MESH_OUTPUT_DIR/mesh_manifest.json"

cleanup() {
    rm -rf "$GENERATED_ASSET_WORK_DIR"
}

trap cleanup EXIT

compile_host_tool() {
    output_bin="$1"
    shift
    SDKROOT="$HOST_SDKROOT" \
    "$HOST_SWIFTC_BIN" \
        -sdk "$HOST_SDKROOT" \
        "$@" \
        -o "$output_bin"
}

import_mesh_asset() {
    input_obj="$1"
    asset_id="$2"
    display_name="$3"
    source_relative_path_override="${4:-}"
    # ... 统一封装 importer 调用，赛道路径可带 source-relative-path override ...
}

compile_host_tool \
    "$TRACK_GENERATOR_BIN" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/OvalTrackOBJGenerator.swift"

compile_host_tool \
    "$IMPORTER_BIN" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift"

"$TRACK_GENERATOR_BIN" \
    --output "$GENERATED_TRACK_OBJ" \
    --preset "stadium_oval" \
    --object-name "stadium_oval_track"

import_mesh_asset \
    "$PROJECT_ROOT/GameEngine_Ver_2/Assets/LowPolyCar1.obj" \
    "low_poly_car_1" \
    "Low Poly Car 1"

import_mesh_asset \
    "$GENERATED_TRACK_OBJ" \
    "stadium_oval_track" \
    "Stadium Oval Track" \
    "Tools/AssetPipeline/generated/stadium_oval_track.obj"
```

### 3.2 `project.pbxproj`

修改前：

```objc
/* 文件路径: GameEngine_Ver_2.xcodeproj/project.pbxproj */
/* 函数/作用域: PBXShellScriptBuildPhase "Generate Runtime Mesh Assets" */
/* 修改前功能: build phase 只依赖车模 OBJ、importer 和 manifest types，也只声明 car mesh 与 manifest 两个输出。 */
inputPaths = (
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/LowPolyCar1.obj",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift",
    "$(PROJECT_DIR)/Tools/AssetPipeline/ObjMeshImporter.swift",
    "$(PROJECT_DIR)/Tools/AssetPipeline/generate_runtime_mesh_assets.sh",
);
outputPaths = (
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json",
);
```

修改后：

```objc
/* 文件路径: GameEngine_Ver_2.xcodeproj/project.pbxproj */
/* 函数/作用域: PBXShellScriptBuildPhase "Generate Runtime Mesh Assets" */
/* 修改后功能: build phase 额外追踪共享赛道规格与赛道生成器源码，并声明赛道 runtime mesh 作为新增输出，让 Xcode 的增量构建感知整条方案B资源链。 */
inputPaths = (
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/LowPolyCar1.obj",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift",
    "$(PROJECT_DIR)/Tools/AssetPipeline/ObjMeshImporter.swift",
    "$(PROJECT_DIR)/Tools/AssetPipeline/OvalTrackOBJGenerator.swift",
    "$(PROJECT_DIR)/Tools/AssetPipeline/generate_runtime_mesh_assets.sh",
);
outputPaths = (
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json",
    "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json",
);
```

## 4. `ObjMeshImporter.swift`：补上临时赛道 OBJ 的稳定 `sourceRelativePath` 覆盖

阶段 1 的实际根因问题不只是“多导入一个文件”，而是方案B生成的赛道 OBJ 落在临时目录里，原 importer 会强制把输入 OBJ 映射成 `source-root` 相对路径。这样一来，临时赛道 OBJ 会直接在 `relativePath(from:sourceRoot,to:inputURL)` 处失败，或者在 manifest 里留下不稳定来源信息。

修改前：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: struct ImportOptions / static func run(options:) / private static func importOBJ(...)
// 修改前功能: importer 只接受真实 source-root 内的 OBJ 路径，不支持为临时生成的 OBJ 显式指定稳定的 sourceRelativePath。
private struct ImportOptions {
    var sourceRoot: URL
    var inputOBJ: URL
    var outputDirectory: URL
    var manifestURL: URL
    var assetID: String
    var displayName: String
    var bundleSubdirectory: String?
}

private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName
        )
        // ...
    }

    private static func importOBJ(
        from inputURL: URL,
        sourceRoot: URL,
        preferredBundleSubdirectory: String?,
        assetID: String,
        displayName: String
    ) throws -> ImportResult {
        // ...
        let sourceRelativePath = try relativePath(from: sourceRoot, to: inputURL)
        // ...
    }
}
```

修改后：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: struct ImportOptions / private static func validatedSourceRelativePathOverride(_:) / static func run(options:) / private static func importOBJ(...)
// 修改后功能: importer 新增 `--source-relative-path` 覆盖入口，让构建期临时生成的赛道 OBJ 仍能在 manifest 和 meshasset 里留下稳定、仓库内语义化的来源路径。
private struct ImportOptions {
    var sourceRoot: URL
    var inputOBJ: URL
    var outputDirectory: URL
    var manifestURL: URL
    var assetID: String
    var displayName: String
    var bundleSubdirectory: String?
    var sourceRelativePathOverride: String?

    init(arguments: [String]) throws {
        var sourceRelativePathOverride: String?
        // ... 解析 --source-relative-path ...
        self.sourceRelativePathOverride = try Self.validatedSourceRelativePathOverride(sourceRelativePathOverride)
    }

    private static func validatedSourceRelativePathOverride(_ rawValue: String?) throws -> String? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ObjMeshImporterError.invalidValue("Source-relative path override must not be empty.")
        }
        guard !trimmed.hasPrefix("/") else {
            throw ObjMeshImporterError.invalidValue("Source-relative path override must remain relative to the source root.")
        }
        return trimmed
    }
}

private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName,
            sourceRelativePathOverride: options.sourceRelativePathOverride
        )
        // ...
    }

    private static func importOBJ(
        from inputURL: URL,
        sourceRoot: URL,
        preferredBundleSubdirectory: String?,
        assetID: String,
        displayName: String,
        sourceRelativePathOverride: String?
    ) throws -> ImportResult {
        // ...
        let sourceRelativePath: String
        if let sourceRelativePathOverride {
            sourceRelativePath = sourceRelativePathOverride
        } else {
            sourceRelativePath = try relativePath(from: sourceRoot, to: inputURL)
        }
        // ...
    }
}
```

变更说明：

- 这一步不是功能顺手补丁，而是方案B真正可落地的关键修复。
- 第一次跑脚本时，正是这里因为 `sourceRelativePathOverride ?? try relativePath(...)` 的写法触发了 Swift `rethrows` 规则报错，最终版本已经显式改成分支写法并通过验证。

## 5. `RenderFrameSnapshot.swift`：补正式赛道 asset ID

运行时资源链已经有了新的赛道资源，如果 renderer-facing ID 常量不补上，后续 `RaceWorld` 和 assembler 还得继续写裸字符串。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderMeshAssetID
// 修改前功能: 只有 `lowPolyCar1` 这个正式 runtime mesh asset ID。
struct RenderMeshAssetID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let lowPolyCar1 = RenderMeshAssetID(rawValue: "low_poly_car_1")
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderMeshAssetID
// 修改后功能: 正式加入 `stadiumOvalTrack` 赛道 asset ID，供 `RaceWorld` 和后续 `RacingSceneAssembler` 使用。
struct RenderMeshAssetID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let lowPolyCar1 = RenderMeshAssetID(rawValue: "low_poly_car_1")
    static let stadiumOvalTrack = RenderMeshAssetID(rawValue: "stadium_oval_track")
}
```

## 6. 生成产物：manifest 新增赛道条目，赛道 meshasset 正式落盘

### 6.1 `mesh_manifest.json`

修改前：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
// 函数/作用域: 顶层 manifest / meshes 数组
// 修改前功能: manifest 中只有 `low_poly_car_1` 一个 runtime mesh 资产条目。
{
  "meshes": [
    {
      "assetID": "low_poly_car_1",
      "displayName": "Low Poly Car 1",
      "sourceRelativePath": "GameEngine_Ver_2/Assets/LowPolyCar1.obj"
    }
  ]
}
```

修改后：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
// 函数/作用域: 顶层 manifest / meshes 数组
// 修改后功能: manifest 现在同时声明车和赛道两个 runtime mesh 资产；赛道来源路径使用稳定的 override，而不是临时目录路径。
{
  "meshes": [
    {
      "assetID": "low_poly_car_1",
      "displayName": "Low Poly Car 1",
      "sourceRelativePath": "GameEngine_Ver_2/Assets/LowPolyCar1.obj"
    },
    {
      "assetID": "stadium_oval_track",
      "displayName": "Stadium Oval Track",
      "objectIDs": [
        "stadium_oval_track"
      ],
      "preferredSubdirectory": "Assets/RuntimeMeshes",
      "resourceBasename": "stadium_oval_track.meshasset",
      "resourceExtension": "json",
      "sourceRelativePath": "Tools/AssetPipeline/generated/stadium_oval_track.obj"
    }
  ]
}
```

### 6.2 `stadium_oval_track.meshasset.json`

修改前：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 1 之前还没有赛道 runtime mesh 产物。
//
// （该文件在修改前不存在）
```

修改后：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/stadium_oval_track.meshasset.json
// 函数/作用域: 顶层 asset 元数据
// 修改后功能: build-time 赛道生成器与 importer 已成功产出正式赛道 runtime mesh，包含 assetID、bounds、顶点索引与 generatedAt/generatedBy 等元信息。
{
  "assetID": "stadium_oval_track",
  "bounds": {
    "max": {
      "x": 36,
      "y": 0,
      "z": 22
    },
    "min": {
      "x": -36,
      "y": -0.25,
      "z": -22
    }
  },
  "displayName": "Stadium Oval Track",
  "formatVersion": 1,
  "generatedAt": "2026-04-20T05:09:52Z",
  "generatedBy": "Tools/AssetPipeline/ObjMeshImporter.swift"
  // ... 下面还有 vertices / indices / materialSlots / submeshes / objects ...
}
```

变更说明：

- 赛道 runtime mesh 已经正式落在 `Assets/RuntimeMeshes`，说明方案B不再只是“计划上可行”。
- `bounds` 也已经可用于后续 `RacingSceneAssembler` 和赛道调试观察。

## 验证结果

```bash
# 文件路径: 构建期资源生成链
# 函数/命令: sh "Tools/AssetPipeline/generate_runtime_mesh_assets.sh" "$PWD"
# 功能说明: 阶段 1 脚本已成功跑通，且重复执行后没有把 `low_poly_car_1.meshasset.json` 重新改脏。
（命令执行成功，无报错输出）
```

```bash
# 文件路径: macOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 阶段 1 新增赛道生成器、脚本和资源产物后，macOS 构建通过。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: iOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 阶段 1 新增赛道生成器、脚本和资源产物后，iOS 构建通过。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 构建 warning 摘要（macOS / iOS）
# 函数/命令: rg "warning:|error:|BUILD SUCCEEDED" ...
# 功能说明: 阶段 1 没有引入新的编译错误；构建里仍保留项目既有的 main actor isolation warning，不属于本轮新增问题。
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/CarPreviewEngine.swift:78:42: warning: main actor-isolated static property 'lowPolyCar1' can not be referenced from a nonisolated context
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:24:76: warning: main actor-isolated static property 'unitTriangle' can not be referenced from a nonisolated context
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:25:47: warning: main actor-isolated static property 'accent' can not be referenced from a nonisolated context
```

## 本轮结论

- 方案B的关键链路已经真正打通：**共享赛道规格 -> 构建期赛道 OBJ 生成器 -> importer -> runtime meshasset + manifest**。
- 本轮修掉了一个实现层根因：构建期临时 OBJ 无法稳定映射到 `sourceRelativePath`。现在赛道资源即使来自临时目录，也能在 manifest 里保留稳定来源语义。
- 当前 preview 装配链路没有被切换，但后续阶段 2 起已经可以正式依赖 `RenderMeshAssetID.stadiumOvalTrack` 和 `stadium_oval_track.meshasset.json`，不再缺赛道资源入口。
