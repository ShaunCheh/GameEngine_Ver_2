# 20260420_162157_stage7_ios_racing_assembly_switch_and_validation

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 7：iOS 装配切换、回归验证与边界复核”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_162157` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild`、`xcrun simctl` 运行结果，以及实际 iOS 模拟器前台画面与控制台日志，但没有直接粘贴原始 `git diff`。
- 本阶段实际代码改动只有 `1` 个文件：`GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`。
- 本阶段**没有**修改 `macOS` 首发装配；`macOS` 仍保持 preview 路径，只要求 compile-clean。
- 本阶段**没有**提交代码；当前工作树中仍保持未提交状态。

## 当前改动概览

```bash
# 文件路径: 阶段 7 生成本记录前的工作区状态
# 函数/命令: git status --short
# 功能说明: 当前未提交改动只有一个已跟踪文件修改，说明阶段 7 的代码落点集中在 iOS 装配层。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
```

```bash
# 文件路径: 阶段 7 已跟踪文件差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"
# 功能说明: 统计本阶段唯一代码文件的增量规模。
 .../Platform/iOS/iOSViewController.swift           | 55 ++++++++++++++++++----
 1 file changed, 46 insertions(+), 9 deletions(-)
```

从当前 changes 看，阶段 7 没有继续扩散到底层 engine / runtime / shader，而是把“已经在阶段 4/5/6 完成的赛车链”正式接入 iOS 首发装配层；也就是说，这一阶段的核心是**平台入口切换与装配收口**，不是再新增比赛规则。

## 1. 顶部属性区：从 preview 单资源检查切到 racing 双资源检查

阶段 6 结束时，`iOSViewController` 虽然已经把 `RaceHUDInputSystem`、`RaceHUDMetalRenderer` 和 `SceneMetalRenderer` 挂进了 iOS 组合链，但它的首发入口仍然是 preview 路径：

- `meshAssetCatalogResult` 只校验 `low_poly_car_1`
- `engineCore` 仍由 `CarPreviewEngine` 提供

这意味着即便底层赛车链已经可编译、可运行，iOS 首发时仍然不会要求赛道资源必须存在，也不会自然进入 `RacingGameEngine`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: class iOSViewController / 顶部属性定义区
// 修改前功能: iOS 首发入口仍绑定 preview 资源校验与 preview engine 装配。
final class iOSViewController: UIViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1

    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makePreviewAssetCatalogResult()
    private lazy var engineCore = makeEngineCore()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: class iOSViewController / 顶部属性定义区
// 修改后功能: iOS 首发入口显式要求赛车链的车辆与赛道资源都能从 runtime mesh catalog 加载，并把 engineCore 提升到 EngineCore 抽象。
final class iOSViewController: UIViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1
    private static let racingAssetIDs: [RenderMeshAssetID] = [
        .lowPolyCar1,
        .stadiumOvalTrack
    ]

    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makeRacingAssetCatalogResult()
    private lazy var engineCore: any EngineCore = makeEngineCore()
```

这里的关键变化有两点：

1. iOS 首发不再只看车模资源，而是把 `stadium_oval_track` 也纳入启动前的 asset catalog 校验范围。
2. `engineCore` 的静态类型从原来隐含的 `CarPreviewEngine`，提升为 `any EngineCore`，为“默认返回赛车引擎、但保留 preview helper”提供了装配空间。

## 2. `makeEngineCore()`：默认首发 engine 从 `CarPreviewEngine` 切到 `RacingGameEngine`

阶段 6 结束时，即使下层赛车系统都已经就绪，`makeEngineCore()` 仍然直接返回 `CarPreviewEngine`。这会让 iOS 首发永远停留在 preview 路径，无法进入：

- 田径场式赛道
- 玩家单车
- 5 圈计时
- HUD / restart overlay

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: makeEngineCore()
// 修改前功能: 默认首发 engine 固定为 CarPreviewEngine，iOS 仍是模型预览路径。
private func makeEngineCore() -> CarPreviewEngine {
    CarPreviewEngine(assetCatalog: resolvedMeshAssetCatalog())
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: makeEngineCore() / makeRacingEngineCore() / makePreviewEngineCore()
// 修改后功能: 默认首发 engine 切到 RacingGameEngine，同时保留 preview helper，避免后续 garage/preview 路径被删除。
private func makeEngineCore() -> any EngineCore {
    makeRacingEngineCore()
}

private func makeRacingEngineCore() -> RacingGameEngine {
    RacingGameEngine(
        sceneAssembler: RacingSceneAssembler(
            assetCatalog: resolvedMeshAssetCatalog()
        )
    )
}

private func makePreviewEngineCore() -> CarPreviewEngine {
    CarPreviewEngine(assetCatalog: resolvedMeshAssetCatalog())
}
```

这段修改解决的不是“怎么让 iOS 编过”，而是**为什么 iOS 一直进不到赛车链**这个根因：

- 默认装配入口变成 `RacingGameEngine`
- `RacingSceneAssembler` 显式拿到 `assetCatalog`
- preview 构造函数仍然保留，没有被粗暴删除

因此，阶段 7 之后的 iOS 首发路径才真正变成“赛车引擎优先，preview 作为保留分支”。

## 3. `makePreviewAssetCatalogResult()`：从单点硬编码校验改成统一的 `validateAssetCatalog(...)`

阶段 6 结束时，`makePreviewAssetCatalogResult()` 自己负责：

- 创建 `MeshAssetCatalog`
- 加载 `previewAssetID`
- 打印失败日志

这套写法能满足 preview 场景，但对阶段 7 的 racing 装配不够用，因为赛车首发需要验证多个资源，而不是只验证一个 `previewAssetID`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: makePreviewAssetCatalogResult()
// 修改前功能: 只对 preview 资源做单点加载检查，失败日志也只携带一个 assetID。
private func makePreviewAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
    do {
        let assetCatalog = try MeshAssetCatalog()
        _ = try assetCatalog.loadAsset(id: Self.previewAssetID.rawValue)
        return .success(assetCatalog)
    } catch {
        NSLog(
            "[iOSViewController] kind=previewAssetCatalogFailed assetID=%@ bundle=%@ error=%@",
            Self.previewAssetID.rawValue,
            Bundle.main.bundleURL.path,
            String(describing: error)
        )
        return .failure(error)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: makeRacingAssetCatalogResult() / makePreviewAssetCatalogResult() / validateAssetCatalog(requiredAssetIDs:failureLogKind:)
// 修改后功能: 把 preview 与 racing 的资源可用性检查统一收口，让首发装配可以按资源集合验证而不是写死单个 assetID。
private func makeRacingAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
    validateAssetCatalog(
        requiredAssetIDs: Self.racingAssetIDs,
        failureLogKind: "racingAssetCatalogFailed"
    )
}

private func makePreviewAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
    validateAssetCatalog(
        requiredAssetIDs: [Self.previewAssetID],
        failureLogKind: "previewAssetCatalogFailed"
    )
}

private func validateAssetCatalog(
    requiredAssetIDs: [RenderMeshAssetID],
    failureLogKind: String
) -> Result<MeshAssetCatalog, Error> {
    do {
        let assetCatalog = try MeshAssetCatalog()
        for assetID in requiredAssetIDs {
            _ = try assetCatalog.loadAsset(id: assetID.rawValue)
        }
        return .success(assetCatalog)
    } catch {
        let assetIDSummary = requiredAssetIDs.map(\.rawValue).joined(separator: ",")
        NSLog(
            "[iOSViewController] kind=%@ assetIDs=%@ bundle=%@ error=%@",
            failureLogKind,
            assetIDSummary,
            Bundle.main.bundleURL.path,
            String(describing: error)
        )
        return .failure(error)
    }
}
```

这一步的意义不只是“少写几行重复代码”，而是把首发装配的资源依赖从“一个隐式固定资源”升级为“一个可声明的资源集合”。对阶段 7 来说，这保证了：

- `low_poly_car_1` 缺失时，iOS 首发失败
- `stadium_oval_track` 缺失时，iOS 首发也会在装配层被发现
- preview 与 racing 共用一套 catalog 校验入口，但保留各自的依赖集合

## 4. 阶段 7 的边界复核：改了什么，没改什么

本阶段只改了 `iOS` 平台装配层，没有继续去动：

- `RacingGameEngine`
- `RaceWorld`
- `RaceHUDInputSystem`
- `RaceHUDMetalRenderer`
- `VirtualControlsSystem`
- `macOSViewController`

也就是说，阶段 7 的目标是把阶段 4/5/6 已经搭好的赛车链**真正挂到 iOS 首发路径上**，而不是再去扩写一遍玩法系统。

从当前源码与 diff 看，完成后的 iOS 组合关系仍然是：

- `SceneMetalRenderer`
- `VirtualControlsMetalRenderer`
- `RaceHUDMetalRenderer`
- `CombinedMetalFrameDrawer`

这部分装配链在阶段 6 已接好，本阶段没有重写 renderer 组合，而是把默认 `engine` 和 asset 校验前置条件切到了赛车路径。

## 5. 验证结果

### 5.1 静态验证

```bash
# 文件路径: 阶段 7 静态验证摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面保留的是本轮实际验证过的关键结果摘要，不是伪造的示例输出。
ReadLints(GameEngine_Ver_2/Platform/iOS/iOSViewController.swift)
=> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮 `xcodebuild` 中仍能看到已有的旧 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在阶段 7 之前已经存在，不是本次 `iOSViewController.swift` 修改引入的新问题。

### 5.2 iOS 模拟器运行验证

本轮实际把 `Debug-iphonesimulator` 产物安装并启动到了 `iPhone 17 Pro` 模拟器。验证过程中，第一次 `simctl` 链路曾因为前置 `terminate` 返回非零而短路，导致没有完成新包安装，短暂看到旧包画面；随后改成“先 `uninstall || true`，再 `install && launch`”后，确认当前构建产物已成功前台运行。

下面是最终成功启动后的关键日志摘录：

```bash
# 文件路径: 阶段 7 iOS 模拟器前台运行日志摘录
# 函数/命令: xcrun simctl launch --console-pty
# 功能说明: 日志表明当前前台运行的确实是新的赛车首发路径，而不是旧的 triangle demo。
2026-04-20 16:18:26.170 GameEngine_Ver_2[...] [GameRuntime] kind=lifecycle event=started state=running focus=focused pauseReason=none frame=0 acceptingInput=true ...
2026-04-20 16:18:26.183 GameEngine_Ver_2[...] [iOSAppDelegate] splitViewport gameplayHeightRatio=0.50 renderMode=metal
2026-04-20 16:18:26.203 GameEngine_Ver_2[...] [GameRuntime] kind=frame ... virtualControls={axes=[steering(active=false value=0.00),throttle(active=false value=0.00),brake(active=false value=0.00)] ...}
2026-04-20 16:18:26.209 GameEngine_Ver_2[...] [MeshAssetStore] kind=assetLoaded assetID=stadium_oval_track submeshCount=4 vertexBytes=35328 indexBytes=13248
2026-04-20 16:18:26.227 GameEngine_Ver_2[...] [MeshAssetStore] kind=assetLoaded assetID=low_poly_car_1 submeshCount=5 vertexBytes=136992 indexBytes=45576
2026-04-20 16:18:26.227 GameEngine_Ver_2[...] [CombinedMetalFrameDrawer] kind=cachedFrame frame=1 visible=true viewportCount=2 drawablePixelSize=(1206.0,2622.0)
```

这段日志可以直接说明三件事：

1. 虚拟控制输入语义已经是阶段 3 的 `steering / throttle / brake` 轴模型，而不是更早的 joystick 语义。
2. `stadium_oval_track` 与 `low_poly_car_1` 都在首帧附近成功进入 `MeshAssetStore`。
3. iOS 前台绘制仍走 `CombinedMetalFrameDrawer` 的双 viewport 组合链。

实际前台画面也已经确认不再是旧的 triangle preview，而是：

- 上方 `1/5` 圈数
- 上方 `00:00.00` 总用时
- 中央赛道与车辆
- 左下方向横向滑块
- 右下油门 / 刹车竖向滑块

这说明阶段 7 的首发切换目标已经达到：iOS 默认打开的就是赛车链，而不是模型预览链。

## 6. 结论

阶段 7 的实际结果可以概括为一句话：

> 阶段 4/5/6 已经搭好的“赛道 + 单车 + 计圈 + HUD + restart + 虚拟滑块”赛车链，本轮终于被正式接到 iOS 的默认首发装配里。

更具体地说：

- **已完成**
  - iOS 默认 `engine` 从 `CarPreviewEngine` 切到 `RacingGameEngine`
  - iOS 首发 asset 校验从单车模升级为“车模 + 赛道”双资源校验
  - preview helper 被保留，没有被删除
  - `macOS` 仍保持 preview 路径，但 compile-clean
  - iOS 模拟器前台运行已验证进入赛车链

- **本阶段没有做**
  - 没有继续修改 `macOSViewController`
  - 没有新增 engine/runtime/shader 类型
  - 没有处理旧有 actor-isolation warning
  - 没有提交 commit

到生成本记录为止，工作区里有 `1` 个阶段 7 代码改动，以及 `1` 个本记录文件新增：

```bash
# 文件路径: 阶段 7 记录生成完成后的当前 changes
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录后的真实工作区状态；阶段 7 的代码改动仍只集中在 iOSViewController.swift，本文件作为新增记录一并出现在 changes 中。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
?? commit_records/20260420_162157_stage7_ios_racing_assembly_switch_and_validation.md
```
