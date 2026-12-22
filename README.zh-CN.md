# wsfx

把工作区摆成一张地图。wsfx 把 macOS 上 [Rift](https://github.com/acsandmann/rift) 窗口管理器的虚拟工作区看作二维网格，给你在上面的移动配上动画：切换效果、总览小地图和视差壁纸。它和 Rift 并行运行，不替换它，也不需要关闭 SIP。

[English](README.md)

![切换工作区：窗口滑动，总览小地图跟随，壁纸平移](docs/demo.gif)

滚动布局中，Peek 只显示当前屏幕可见的部分。格子底部的强调色短条表示可见区域在整排窗口中的位置和占比，所有列都可见时自动隐藏。

## 提供什么

**在网格里走**：默认 5×5，上下左右四个方向。每种效果都知道你往哪边走。

**六种切换效果**，各自记时长和曲线：

| 效果 | 样子 |
|---|---|
| `slide` 平移 | 镜头在网格上移动，工作区之间露出一段壁纸 |
| `dissolve` 叠化 | 一个工作区淡成另一个 |
| `blinds` 百叶窗 | 叶片打开露出新画面，横竖跟随切换方向 |
| `cover` 覆盖 | 新的盖上来，旧的向后退 |
| `circle` 圆形扩散 | 新画面从一个圆里长出来，圆心在前进方向一侧或正中 |
| `cube` 立方体 | 两个工作区像立方体相邻两面那样转过去 |

**带着窗口走**：聚焦的窗口留在屏幕上，背后换工作区，然后它平滑地移到新位置和大小，那边的窗口同时让出位置。

**连按跟得上**：途中再按，动画转向新目标 (`slide` 平滑拐弯，`dissolve` 接着叠，其他效果从上一个目标重新开始)。同一时间只叫 Rift 切换一次，来不及处理的按键只改变目的地，不排队。

**总览小地图**：每次切换弹出整张网格和窗口缩略图，撞到边界时晃一下。

**壁纸视差**：放大的壁纸随你在网格里的位置平移，用哪种效果都一样。壁纸也可以是视频：静音循环，切换时照常播放。

**粒子**：气泡、雪或萤火虫飘在壁纸上。它们比图片离你近一点，视差时移动得更多。

**调参面板**：置顶的半透明浮窗，选效果和调参数、拖曲线、换壁纸、查看最近几次切换的时间图。各部分都能单独关掉。界面是英文的。

![调参面板浮在上面，这一段关掉了小地图](docs/panel.gif)

## 先说清楚

- 效果是用窗口的**静态截图**画的 (ScreenCaptureKit)，播放期间视频和动画是停住的。
- 只有交给 `wsfx-switch` 的相邻方向快捷键 (带不带窗口都行) 有效果。数字键直跳、点状态栏切换只更新小地图和壁纸。
- **视频壁纸和粒子**动着的时候一直耗电，因为每动一次，桌面和上面的半透明窗口都要重画。粒子的开销主要看帧率，不看数量。锁屏、息屏、低电量模式、桌面被全屏窗口完全挡住时会暂停，也可以设成用电池时暂停。视频每秒 30 帧、不超过屏幕分辨率就够了，小地图里显示的是第一帧。
- 只处理**主显示器**，多显示器没有测过。
- JankyBorders 画的窗口边框会和窗口一起截下来。其他程序的边框不在截图里；带窗口移动时，移动和缩放中的窗口也没有边框。这些都在效果结束时才出现。
- 带走的窗口改变大小时，先按原大小显示旧截图，新截图到了再换上。
- Rift 0.8.7 及以前：带着窗口走之后，留下的窗口要等你回到那个工作区才改尺寸。上游已修复 ([rift#726](https://github.com/acsandmann/rift/pull/726))，之后的版本才包含。
- 用到了 **SkyLight 和 Core Animation 的私有接口** (读取窗口位置、面板模糊、让两个窗口显示同一份壁纸)，macOS 更新后可能失效。
- 只在一台机器上开发和测试过：Apple Silicon、macOS 15.7、Rift 0.8.5 的一个分支。只用到 `rift-cli query workspaces`、`execute workspace switch`、`execute workspace move-window` 和 `subscribe`。

## 安装

需要 macOS 14 以上、Swift 5.9 以上（装 Xcode Command Line Tools 即可），以及通过 Homebrew 或 cargo 安装的 Rift 和 `rift-cli`。

```sh
git clone https://github.com/0bkoi/wsfx && cd wsfx
./build-app.sh                                  # 编译全部程序，并给 wsfx-peek.app 签名
ln -s "$PWD/wsfx" ~/.local/bin/wsfx             # 可选，放到任何在 PATH 里的目录
./wsfx wallpaper ~/Pictures/你的壁纸.jpg
./wsfx restart
```

首次启动后，在「系统设置 → 隐私与安全性」里给 wsfx-peek 开启**屏幕录制**权限，然后再执行一次 `./wsfx restart`。`build-app.sh` 用你的第一个 "Apple Development" 证书签名；没有证书时用临时签名，每次重新编译后系统可能要求重新授权。

然后修改 `~/.config/rift/config.toml`（把 `/path/to/wsfx` 换成实际路径）：

```toml
[settings]
# Rift 每次启动时重新拉起 wsfx
run_on_start = ["/path/to/wsfx/wsfx restart"]

[virtual_workspaces]
default_workspace_count = 25   # 列数 × 行数

[keys]
"Meta + Ctrl + H" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "left"] }
"Meta + Ctrl + L" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "right"] }
"Meta + Ctrl + K" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "up"] }
"Meta + Ctrl + J" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "down"] }
# 加上 "move" 就带着聚焦的窗口走
"Meta + Ctrl + Shift + H" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "left"] }
"Meta + Ctrl + Shift + L" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "right"] }
"Meta + Ctrl + Shift + K" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "up"] }
"Meta + Ctrl + Shift + J" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "down"] }
```

wsfx-peek 没有运行时，`wsfx-switch` 照样切换，只是没有效果。

## 命令

| 命令 | 作用 |
|---|---|
| `wsfx start` / `stop` / `restart` | 壁纸、滑动和小地图 |
| `wsfx status` | 是否在运行，读的是哪些文件 |
| `wsfx wallpaper [文件]` | 换壁纸，图片或视频 (`.mp4`、`.mov`)；不带文件时显示当前这张 |
| `wsfx toggle-peek` | 固定或收起工作区概览，原有切换键始终可用。关闭自动预览后仍可手动打开。 |
| `wsfx panel` | 打开调参面板 |
| `wsfx log` | 列出运行记录里最近的异常 |
| `wsfx mark [说明]` | 看到闪烁时在记录里打个记号 |

## 设置

`~/.config/wsfx/peek.json`，标准 JSON，按部分分组。[config/peek.json](config/peek.json) 列出了所有设置和默认值，要改哪项抄哪项。面板改的也是这个文件，改动立即或在下次切换时生效；手工修改在下次切换时生效。网格大小要 `wsfx restart`。`colors.background`（`"#RRGGBB"`，默认不设）是概览图和面板的底色，设成浅色时文字和描边会变深；面板在打开时读取颜色。旧版本写的、所有键都在最外层的文件仍然能读，下次保存时会自动归组。

| 设置 | 默认 | 含义 |
|---|---|---|
| `grid.columns`、`grid.rows` | 5、5 | 网格大小，Rift 的工作区按行排列 |
| `slide.enabled`、`overview.enabled`、`wallpaper.parallax` | 1 | 填 0 分别关掉三个效果 |
| `overview.wallpaper` | 1 | 0：小地图的格子用纯色底，不垫壁纸 |
| `wallpaper.enabled` | 1 | 0：wsfx 不设壁纸 (也就没有视差)，保留 macOS 自己的；滑动画面用它的截图做底 |
| `slide.effect` | `slide` | `slide`、`dissolve`、`blinds`、`cover`、`circle` 或 `cube` |
| `slide.durationMs` | 260 | `slide` 的时长，80–800。填 0 则所有效果换成整个桌面的短淡出 |
| `slide.curve` | `[0.45, 0, 0.25, 1]` | `slide` 的曲线：三次贝塞尔控制点，写法同 CSS 和 Hyprland |
| `slide.gapPoints` | 96 | `slide` 中工作区之间露出的壁纸宽度，0–800 |
| `<效果名>.durationMs`、`<效果名>.curve` | | 其他效果各记各的时长和曲线，放在以效果命名的分组里 |
| `blinds.slats`、`blinds.direction` | 12、`follow` | 叶片数 4–30；`follow` (跟随切换方向)、`horizontal` 或 `vertical` |
| `circle.origin` | `edge` | `edge` (切换方向那一侧) 或 `center` |
| `slide.switchLeadMs` | 60 | 画面先动多久再让 Rift 切换，0–250 |
| `slide.startFromOldCapture` | 0 | 1：不等新截图。停顿后再切会快一些（测试机上约 0.1 秒），但新图到达时内容可能跳一下 |
| `slide.transitionMs`、`slide.transitionDistance` | 160、96 | `durationMs` 为 0 时的淡出效果；`transitionMs` 填 0 两种过渡都关 |
| `wallpaper.image` | | 图片或视频的路径，`wsfx wallpaper` 和面板会写它 |
| `wallpaper.zoomPercent` | 112 | 图片放大比例，100–130。多出来的边就是视差能移动的范围 |
| `wallpaper.particles` | `off` | `off`、`bubbles` 气泡、`snow` 雪、`fireflies` 萤火虫 |
| `wallpaper.particleAmount`、`wallpaper.particleRate` | 100、20 | 数量，20–300 (百分比)；每秒动多少次，10–60 |
| `wallpaper.pauseOnBattery` | 0 | 1：用电池时视频和粒子停住 |
| `overview.highlightSpeed`、`overview.highlightDamping` | 1.45、0.78 | 小地图高亮框的弹簧 |
| `overview.edgeBumpPoints`、`overview.edgeBumpMs`、`overview.edgePeak` | 10、220、0.35 | 撞到网格边缘时的晃动 |
| `panel.opacity`、`panel.blur` | 55、12 | 面板自己的外观 |
| `debug.recordWindowMoves` | 0 | 1：记录每次切换时真实窗口的移动，用来查闪烁 |

## 结构

| 程序 | 职责 |
|---|---|
| `wsfx-switch` | 快捷键运行的小程序，把方向交给 wsfx-peek |
| `wsfx-peek` | 唯一的常驻程序：画壁纸、决定目标、播放滑动、显示小地图、叫 Rift 切换 |
| `wsfx-panel` | 调参面板 |

一次切换的过程：wsfx-peek 向 Rift 查当前位置，用当前工作区的画面盖住状态栏以下的屏幕并开始播放效果，再让 Rift 在下面切换，等真实窗口到位后撤掉画面。

每个工作区画成一张"页"。`WindowSlide` 负责往页里放窗口、处理截图和 Rift；`SwitchEffect` 只管摆放和移动这些页。所以加一种新效果就是写一个小类，再在 `SwitchStyle` 里登记一项，面板上显示哪些参数也在那里声明。不依赖屏幕的判断逻辑在 `Sources/WSCore`，`swift test` 覆盖的是这部分。浮窗外壳 `Sources/FloatKit` 不依赖其他部分。

运行记录在 `~/Library/Logs/wsfx.log`。

## 许可证

[MIT](LICENSE)
