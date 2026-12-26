# WallPaper

一个 macOS 原生壁纸程序：在线浏览 Wallhaven、下载到自定义目录、一键设为桌面壁纸。
界面为 SwiftUI，**数据源可插拔**，后续接入其他壁纸网站只需新增一个文件。

![网格浏览](docs/screenshot.jpg)

![详情面板](docs/detail.jpg)

## 功能

- **在线浏览**：瀑布网格，滚动到底自动加载下一页
- **搜索与筛选**：关键词、分类（通用/动漫/人物）、纯净度、比例、最低分辨率、排序（热门/最新/随机/浏览/收藏）
  - 有关键词时排序自动切到"相关度"，不会被"热门榜"二次收窄（实测 nature 由 592 条回到 106,005 条）
- **下载**：保存到自定义目录，文件名形如 `wallhaven-<id>.jpg`，重名自动递增（`-1`、`-2`），下载后校验确实是有效图片
- **设为桌面壁纸**：直接调用系统 API 生效，支持填充/适应/拉伸/居中，支持多屏
- **详情面板**：大图预览、分辨率、体积、格式、分类、纯净度、主色板
- **全窗口预览**：占满整个应用窗口看图，`←` `→` 连续切换，`Esc` 返回
- **设置**：下载路径（原生目录选择器）、缩放方式、多屏行为、默认筛选、API Key
- **可靠性**：断网、超时、401、429、502、HTML 错误页、字段类型不一致均有处理和明确提示

## 环境要求

- macOS 14.0 或更高（已在 macOS 26.5 / Apple Silicon 验证）
- Xcode 命令行工具（Swift 6.2.3 已验证）

## 构建与运行

```bash
make build    # 调试构建
make test     # 运行单元测试（131 个）
make app      # 生成 dist/WallPaper.app
make package  # 生成可分发的 dist/WallPaper-1.0.dmg
make run      # 构建并启动
```

### 分发

`make package` 产出 `dist/WallPaper-1.0.dmg`（约 2.4 MB），内含应用本体、`Applications` 快捷方式
和使用说明。拖入 Applications 即可安装。

- 仅支持 **Apple Silicon（arm64）**，需要 macOS 14 或更高
- 使用本地 ad-hoc 签名（未做 Apple 公证），首次打开需右键 → 打开

也可以直接用 SwiftPM：

```bash
swift run            # 直接运行（窗口会以普通 App 激活）
swift build -c release
./scripts/build-app.sh release
```

生成的 `dist/WallPaper.app` 使用 ad-hoc 签名，可直接双击运行。应用未做 App Store 沙盒，
因为设置壁纸和任意路径写入都需要沙盒外的权限。

## 使用说明

1. 左侧选择来源与快捷浏览（热门榜 / 最新上传 / 随机漫游 / 竖版 / 4K）
2. 顶部筛选栏调整分类、纯净度、排序、比例、分辨率
3. 悬停卡片可看到「下载」与「设为壁纸」按钮；点击卡片打开右侧详情
4. `⌘R` 刷新、`⌘⇧S` 设为壁纸、`⌘D` 下载所选、`⇧⌘Y` 全窗口预览、`⌘,` 打开设置

![全窗口预览](docs/preview.jpg)

### 全窗口预览

预览会**占满整个应用窗口**（隐藏侧边栏、网格、工具栏与详情栏），显示的是**原图**
（不是缩略图），按显示尺寸解码后再按比例完整呈现：

| 操作 | 效果 |
|---|---|
| 详情栏「全窗口预览」按钮 / 预览图 / 右键菜单 / `⇧⌘Y` | 打开预览 |
| `←` `→` 或底部箭头 | 上一张 / 下一张 |
| `Esc` 或右上角 `✕` | 返回浏览 |

- 到底/到顶时箭头自动禁用，不会越界
- 已加载完当前页时会自动加载下一页，可一路切换
- 鼠标静止时控制条淡出，方便判断壁纸本身效果

![设置窗口](docs/settings.jpg)

### 关闭设置窗口

设置窗口有四个关闭入口，任选其一：右下角 **完成** 按钮、标题栏红色关闭按钮、
`⌘W`、回车（`完成` 为默认按钮）。关闭设置**不会**退出应用。

### 下载位置

默认 `~/Pictures/WallPaper`（首次运行自动创建，可写性会校验）。
在「设置 → 下载」中可改用任意目录；若目录不可写会立即提示并回滚。

### 关于 API Key

Wallhaven 的成人内容需要账号 API Key：

- Key 保存在**配置文件** `~/Library/Application Support/WallPaper/config.json`（权限 `0600`），
  不使用钥匙串，因此启动时不会弹权限框
- 未填 Key 时，Wallhaven 服务端会静默过滤掉 NSFW 结果（不报错），界面会明确提示
- Key 可在 wallhaven.cc 账号设置页生成

配置文件格式（设置页可直接填写，也可手动编辑）：

```json
{
  "apiKeys" : {
    "wallhaven" : "你的-API-Key"
  }
}
```

### 关于网络

程序**不内置任何代理**，只使用 `URLSession`，因此会自动遵循 macOS 系统的代理设置。
网络不可用时会给出提示与重试按钮，不会静默失败。

## 架构

```
Sources/WallPaperKit/            所有逻辑与水 UI（可被测试导入）
├── App/             WallPaperMain（@main、菜单命令、AppDelegate）
├── Core/
│   ├── Models/      Wallpaper、SearchRequest、WallpaperPage、FlexibleInt
│   ├── Sources/     WallpaperSource 协议、SourceRegistry、
│   │                Wallhaven/{WallhavenSource, WallhavenDTOs, WallhavenQueryBuilder}
│   └── Services/    HTTPClient、ThumbnailLoader、WallpaperManager、
│                    DesktopApplier、SettingsStore、KeychainStore
├── Features/        Browse（网格/卡片/筛选/ViewModel）、Detail、Sidebar、Settings
└── DesignSystem/    Theme、Components
Sources/WallPaper/                仅 2 行：调用 WallPaperMain.main()
Tests/WallPaperKitTests/          131 个测试 + 真实 API 响应 fixture
```

设计上的几个关键点：

- **源无关的领域模型**：UI 只认 `Wallpaper`，各来源负责把自己的响应映射过来，所以新增站点不触碰 UI。
- **`SourceCapabilities`**：每个来源声明自己支持哪些筛选，界面据此只显示可用控件。
- **可测试**：GUI 放在 library 里，executable 只有两行，测试不需要启动窗口。
- **下载与设壁纸分离**：`WallpaperManager` 只管文件，`DesktopApplier`（`@MainActor`）只管屏幕，
  这样 `NSScreen` 这种非 `Sendable` 类型不会跨隔离域传递。

## 新增一个壁纸来源

1. 新建 `Sources/WallPaperKit/Core/Sources/YourSite/YourSiteSource.swift`：

```swift
import Foundation

struct YourSiteSource: WallpaperSource {
    let id = "yoursite"
    let displayName = "YourSite"
    let summary = "来源说明"
    // 只声明真正支持的筛选，界面会自动隐藏其余控件
    let capabilities: SourceCapabilities = [.keywords, .sorting]

    private let client = HTTPClient()

    func search(_ request: SearchRequest) async throws -> WallpaperPage {
        // 1) 组装你的 URL
        var components = URLComponents(string: "https://api.example.com/search")!
        components.queryItems = [.init(name: "q", value: request.keywords)]

        // 2) 取数据（HTTPClient 已统一处理 429/5xx/HTML 错误页与重试）
        let data = try await client.data(for: components.url!)

        // 3) 解码后映射成 Wallpaper
        let decoded = try JSONDecoder().decode(YourSiteResponse.self, from: data)
        let items = decoded.results.compactMap { item -> Wallpaper? in
            guard let thumb = URL(string: item.thumb),
                  let full = URL(string: item.url) else { return nil }
            return Wallpaper(
                id: item.id, sourceID: id,
                thumbnailURL: thumb, fullURL: full,
                width: item.width, height: item.height,
                fileSize: item.size, mimeType: nil,
                colors: [], category: nil, purity: nil,
                views: nil, favorites: nil,
                pageURL: URL(string: item.page), createdAt: nil
            )
        }
        return WallpaperPage(items: items, page: request.page,
                             lastPage: decoded.lastPage,
                             totalCount: decoded.total, nextCursor: nil)
    }
}
```

2. 在 `SourceRegistry.makeDefault()` 里注册一行：

```swift
SourceRegistry(sources: [
    WallhavenSource(),
    YourSiteSource(),   // ← 新增这一行
])
```

完成。侧边栏会自动出现该来源，下载、设壁纸、详情面板都直接复用。

如果来源需要 API Key，模式参考 `WallhavenSource`：

```swift
init(apiKeyProvider: @escaping @Sendable () -> String? = { KeychainStore.shared.apiKey(for: .wallhaven) })
```

并在 `KeychainStore.Key` 里加一个枚举值。

## 实现中处理过的真实问题

以下是开发过程中实测发现并已修复的问题，均留有回归测试：

| 问题 | 处理 |
|---|---|
| `meta.per_page` 有时是字符串 `"24"` 而非数字，导致整页解码失败 | `FlexibleInt` 宽松解码；用真实响应做回归 fixture |
| 限流/过载时返回 **HTML** 错误页（有时还带 2xx 状态码） | 校验 Content-Type 并嗅探 body，识别后重试或明确报错 |
| 偶发 502 与截断 JSON | 有界重试（最多 3 次，带退避），解码再兜底重试一次 |
| `page=0` 会触发 HTTP 500 | `clampedPage` 限制到 1...1000 |
| 非法 `sorting` 被服务端忽略、界面标签却显示已生效 | 客户端白名单校验；`relevance` 无关键词时自动降级 |
| 缩略图并发无上限，挤占连接导致 API 响应截断 | `ThumbnailLoader` 并发闸门 + 限制每主机连接数 |
| 网格末列被裁切、末卡尺寸与其他不一致 | 显式计算列数与卡片宽度，逐行固定布局 |
| 详情面板内容被放大裁切 | 预览图按 pane 宽度显式计算尺寸 |
| 刷新菜单发布通知但无人监听，`⌘R` 无效 | 在 `BrowseView` 订阅通知 |
| 传输层英文原文与数字错误码暴露给用户 | 统一映射为中文可操作提示，新增 `network` 分支 |
| 设置用 `.sheet` 呈现，macOS 上**没有可见的关闭按钮** | 改为原生 Settings 窗口，并提供「完成」按钮 |
| 菜单里的 `showSettingsWindow:` 在 macOS 14+ 已失效，设置打不开 | 改用 `SettingsLink` |
| 关闭设置的兜底逻辑误关了**主窗口** | 用窗口标识符精确识别，标题仅作兜底，删除危险分支 |
| 启动即读钥匙串，弹出权限框**阻塞启动、主窗口不出现** | 改为惰性读取，界面用 `hasStoredAPIKey` 标志判断 |
| 详情栏竖版图显示不全（用的是 16:9 裁剪缩略图） | 新增 `previewURL` 使用保持比例的 `thumbs.original`，改用 `.fit` |
| 单击卡片偶发不选中（`count:1`/`count:2` 手势互斥导致等待超时） | 单击改用 `highPriorityGesture` 保证选中，预览走显式入口 |
| 预览“经常卡在正在加载”（并发闸门在取消时泄漏等待者，槽位耗尽即永久挂起） | 用 `withTaskCancellationHandler` 管理等待者，取消时归还槽位 |
| 预览可能无限等待原图 | 加 25 秒超时并回退到保持比例的预览图，绝不空转 |
| 失败的加载任务残留在 `inFlight`，重试会等待已失败的任务 | 失败时清除条目，重试重新发起 |
| **搜索条件不生效**：`q` + `sorting=toplist` 被服务端 AND 成"热门榜里含该词"，"nature" 只剩 592 条 | 有关键词时排序自动切到 relevance（实测回到 106,005 条），并同步工具栏标签 |
| 筛选变更后仍在翻旧查询的页，结果混入不相关页 | 翻页只使用当前已展示结果的查询快照，不再读可变 `request` |
| 并发闸门取消时泄漏槽位（预览卡在加载的根因） | 抽出 `AsyncGate`，可精确单测，取消必归还 |
| 「保存」空内容会静默删除已存的 Key | 空格不可保存，删除只走独立的「清除」按钮 |
| **筛选显示与实际请求不一致**：菜单里的 `Toggle` 可能已勾选却不触发绑定；`reload()` 又对共享 `request` 取快照，导致"敏感+成人"实发"仅成人"（856 而非 900） | 改用显式按钮 + 勾选标记；`onApply` 直接传递刚配置的查询，消除时序窗口 |
| **Key 存钥匙串导致状态失真**：缓存标志称"已配置"但实际无 Key，NSFW 被服务端静默丢弃 | 改为配置文件存储（唯一事实来源，无权限框）；实测 `cupless bra` 由 44 条回到 **900** 条 |

## 已知限制

- 仅支持 macOS；Windows 未实现（架构上未耦合平台相关逻辑，`WallpaperManager`/`DesktopApplier` 是唯一平台层）
- 未做收藏夹、账号登录、本地壁纸库管理
- 界面文案目前固定中文
- 不做 NSFW 内容过滤之外的家长控制；是否显示成人内容完全取决于用户是否填写 Key
- Wallhaven 若调整接口字段，只需改 `WallhavenDTOs` 与 `WallhavenSource`

## 许可

仅供个人学习与自用。壁纸版权归原作者所有，请遵守 Wallhaven 的服务条款。
