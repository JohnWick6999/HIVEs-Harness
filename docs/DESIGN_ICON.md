# 图标与品牌素材（Beta 1）— The Hive Gate / 蜂巢之门

![HIVE's Harness 图标与品牌预览](../design/icon/icon-preview.png)

> **一句话**：深石墨圆角底座上，一枚暖琥珀蜂巢格刻出一扇 H 形门洞——远看是金色六边形，近看是 HIVE 的首字母与入口。

| 项目 | 内容 |
|---|---|
| 概念 | The Hive Gate · 蜂巢之门 |
| 画布 | 1024 × 1024；824 × 824 内容区；100 px 透明留白 |
| 主色 | 暖琥珀 `#F29E26`（`HiveTheme.amber`）+ 深石墨 `#34363C → #111214` |
| 状态 | Beta 1（2026-12-26）；仅新增 `design/icon/` 与本文档，未改 `Info.plist` / 打包脚本 / README，未提交。README 顶部引用的 `docs/assets/icon-256.png` 是 lead 从 `design/icon/app-icon-256.png` 复制的镜像（SHA-256 相同） |
| 源文件 | [`design/icon/app-icon.svg`](../design/icon/app-icon.svg)（可编辑矢量）、[`design/icon/brand-mark.svg`](../design/icon/brand-mark.svg) |

## 1. 设计概念

### 从 HiveMark 长出来

现有应用内 `HiveMark`（[HiveTheme.swift:110](../Sources/HiveHarness/Views/HiveTheme.swift#L110)）是「SF Symbol 六边形 + 白色 H + honey→amber→amberDeep 渐变」。图标保留这套语汇，但做了一次角色反转：

- **六边形 = 蜂巢**：只留一枚点顶六边形蜂巢格，不再叠加多余装饰。
- **H = HIVE / Harness**：不再是压在六边形上的字，而是从蜂巢格中**刻出来的负形门洞**。H 端头 45° 倒角、中部横梁的六边形收口，都来自蜂巢的折角几何；深石墨从门洞中透出。
- **门洞 = 入口**：一扇通往 HIVE's Harness 的门。H 同时是「Hive」的首字母、蜂巢的一个 cell、Harness 的入口，三层意思共用一个形状。
- **深石墨 = 工作台**：`#34363C → #222429 → #111214` 的竖向石墨渐变，让琥珀像一块被内部照亮的面板；安静、专业，不喧宾夺主。

### 克制原则

- 无文字、无 Apple 标志、无插画、无贴纸描边；**唯一的语义形状是「六边形 + H」**。
- 渐变只做材质受光：琥珀主体是同一暖色系的四段渐变（`#FFDE86 → #F8AE39 → #F29E26 → #D37915`），不是彩虹渐变；石墨底只有竖向明暗 + 很弱的暖色环境光。
- 高光/阴影低对比、低饱和：顶光约 30% 白、3 px 轮廓光、门洞内 5 px 倒角光；不做外发光 logo、不做多余描边。
- 没有可失去的细节：删到只剩六边形、H 负形、石墨底，仍然成立。

### 为什么不是「渐变字母图标」

渐变字母的套路是：圆角方块 + 渐变底 + 白色字母 + 光晕。这里反过来：底色是低饱和石墨，主体是实心琥珀六边形，H 是**挖空**出来的（读者先看到金色六边形，再读到 H），并且 H 的倒角、六边形横梁与蜂巢几何同构。即使去掉颜色只留剪影，也仍然是一枚「带 H 门洞的蜂巢格」。

### 设计推演（简述）

同一石墨底座上比较过 7 个方向：闭合 H 门洞、倒角 H、紧凑 H、平顶六边形、三格蜂巢聚合、拱门蜂巢、纯 H。取舍依据：

- **三格蜂巢**最有「蜂巢」直感，但在 16–32 px 会明显糊成一团，且不指向 HIVE。
- **拱门蜂巢**在 16 px 下更像锁/房子，缺少 H 的品牌绑定。
- **纯 H** 最像通用字母图标，缺少蜂巢记忆点。
- 最终选 **点顶六边形 + 倒角 H 负形**；并把 H 从 276×338 收到 268×320，让 H 四角到六边形斜边的最小琥珀墙从约 50 px 增到 **60 px**，16 px 下更稳。

## 2. 色彩

色彩直接来自 `HiveTheme`（[HiveTheme.swift](../Sources/HiveHarness/Views/HiveTheme.swift#L7)），并补充图标的受光阶：

| 角色 | Hex | 来源 / 用在哪 |
|---|---|---|
| Honey light | `#FFDE86` | 图标琥珀渐变 0%（左上受光） |
| Mark mid | `#F8AE39` | 图标琥珀渐变 42% |
| **Amber** | **`#F29E26`** | `HiveTheme.amber` = RGB(0.95, 0.62, 0.15)；琥珀渐变 78%；**brand-mark 单色填充** |
| Mark foot | `#D37915` | 图标琥珀渐变 100%（右下背光） |
| Honey | `#FFCC5C` | `HiveTheme.honey` = RGB(1.0, 0.80, 0.36)；品牌辅助色，深底提亮可用 |
| Amber deep | `#C76B14` | `HiveTheme.amberDeep` = RGB(0.78, 0.42, 0.08)；品牌辅助色 |
| Graphite top | `#34363C` | 磁贴顶部（+ 10% 白色顶光罩层） |
| Graphite mid | `#222429` | 磁贴中段 |
| Graphite base | `#111214` | 磁贴底部 |
| Doorway | `#08090B → #111216 → #1C1D22` | H 门洞内的深炭（顶暗底略亮） |
| Tile edge light | `#FFFFFF` 30% → 3.5% → 8% | 磁贴 3 px 连续轮廓光 |
| Shadows | `#000000` 42% / 46% | 磁贴与琥珀主体的静态投影（很克制） |

> 琥珀渐变只用于图标与 `icon-preview.png`；`brand-mark.svg` 是**单色 `#F29E26`**，需要时整体换色即可。

## 3. 网格与安全边距

### 磁贴（1024 画布）

| 项目 | 数值 |
|---|---|
| 画布 | 1024 × 1024，RGBA，sRGB 色值（未嵌 ICC，macOS/浏览器按 sRGB 解释） |
| 内容区 | 824 × 824，居中；x = 100..924，y = 100..924 |
| 透明留白 | 四边各 100 px（画布 9.77%） |
| 圆角 | r = 185.4 px 的**连续圆角**（不是四段圆弧）；路径取自 SwiftUI `RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in:)` |
| 磁贴投影 | 烘焙进 100 px 留白内（向下 14、模糊 15、黑 42%）；画布四边 alpha 全为 0 |

`app-icon.svg` 的 `#tile-clip` 与 `#tile-shadow` 使用同一条 824 连续圆角路径，可用任意矢量工具改色/改形（mask 与 filter 均为标准 SVG 特性；若工具不支持 filter，忽略阴影/高光层即可，核心形状仍是普通 path）。

### 琥珀六边形

| 项目 | 数值 |
|---|---|
| 形式 | 点顶（pointy-top）正六边形，居中 (512, 512) |
| 外接圆半径 R | 290 px |
| 尺寸 | 宽 502.30 px × 高 580 px（占磁贴宽 61.0%、高 70.4%） |
| 顶点 | (512,222) (763.15,367) (763.15,657) (512,802) (260.85,657) (260.85,367) |
| 到磁贴边 | 左右 160.85 px；上下 122 px |

### H 门洞（负形）

| 项目 | 数值 |
|---|---|
| 外接框 | x 378..646，y 352..672 → **268 × 320 px** |
| 竖笔 | 88 px |
| 中间净宽 | 92 px |
| 横梁高 | 86 px（位于 y 469..555） |
| 倒角 | 29 px（竖笔端头与横梁根部） |
| 最小琥珀墙 | H 四角到六边形斜边约 **60.1 px**（垂直距离）；H 最外侧到六边形左右边 117.15 px |
| 上/下琥珀余量 | 六边形顶点到 H 顶/底 130 px |
| 居中 | 六边形与 H 的几何中心都在 (512, 512) |

**安全区**：门洞完全落在六边形内部；H 外接框到六边形边界至少留 60 px 琥珀（约画布的 5.9%），H 到磁贴边更远（≥ 122 px）。外圈 100 px 留白里不放置语义内容，只允许烘焙投影。

### 品牌标识（brand-mark）

| 项目 | 数值 |
|---|---|
| 画布 | 1024 × 1024，透明底 |
| 六边形 | R = 384，居中；宽 665.1 × 高 768；上下留 128 px，左右留 179.45 px |
| H 门洞 | 与图标同比例放大（约 1.324×）：356 × 424，竖笔 117，倒角 38；H 为透明镂空（`fill-rule="evenodd"`） |
| 建议最小显示尺寸 | 24 px（文档/README 内建议 ≥ 32 px） |
| 建议安全空间 | 标志外保留 ≥ 0.25 × 标记高度；文件自带 12.5% 透明呼吸区 |
| 颜色 | 单色 `#F29E26`（`HiveTheme.amber`）；深底可改用 `#FFCC5C`（honey） |

品牌标识只保留「六边形 + 镂空 H」，不含磁贴、渐变、高光或文字；H 镂空会透出所在底色（浅底上即白色 H）。

## 4. 尺寸与可辨识性

### 交付尺寸

| 尺寸 | 来源 | 主要场景 |
|---|---|---|
| 16 × 16 | `icon_16x16.png` | 列表、边栏、菜单等最小位图位 |
| 32 × 32 | `icon_16x16@2x.png`、`icon_32x32.png` | 列表 @2x / 标准 32 |
| 64 × 64 | `icon_32x32@2x.png` | 小 Dock、列表 @2x |
| 128 × 128 | `icon_128x128.png` | Finder 图标视图 |
| 256 × 256 | `icon_128x128@2x.png`、`icon_256x256.png`、`app-icon-256.png` | Retina、README 小图 |
| 512 × 512 | `icon_256x256@2x.png`、`icon_512x512.png` | 大图标视图 |
| 1024 × 1024 | `icon_512x512@2x.png`、`app-icon-1024.png` | 母版、Retina 大图 |

所有档位由**同一张 1024 母版**经预乘 alpha 的 LANCZOS 降采样得到（不是逐尺寸重画）；`AppIcon.icns` 由 `iconutil` 打包全部 10 个 iconset 条目。

### 可辨识性结论（Beta 1 实测）

- **16 px**：轮廓读法 = 石墨圆角小方块 + 金色六边形 + 两条深色竖笔；H 横梁约 1.34 px、净宽约 1.44 px、竖笔约 1.38 px，靠强对比仍能读成 H；倒角、渐变细节此时自然消失，**不会糊成噪点**。最小琥珀墙约 0.94 px。
- **32 px**：H 的横梁、倒角与六边形轮廓全部可辨；这是图标首次「完整成立」的尺寸（竖笔 2.75 px、净宽 2.88 px、最小墙 1.88 px）。
- **64 px**：琥珀渐变、门洞内倒角光、边缘轮廓光开始可见，接近 Dock 观感。
- **128 px 及以上**：内倒角、顶部轮廓光、磁贴边缘、投影层次全部呈现；512/1024 可看清 H 横梁的六边形收口与门洞内 5 px 倒角光。

细小的受光特征（如 `#FFDE86` 高光、`#08090B` 门洞顶部）只在 ≥ 128 px 明显，不承担小尺寸识别。**建议避免在 16 px 以下使用**；16 px 已是本母版的最小可用档。

校验方式：`icon-preview.png` 里的 `ACTUAL SIZE`（128/64/32/16）与 `PIXEL CHECK`（32 ×5、16 ×8，最近邻放大）供肉眼复核；16/32 在浅底与深底上都能认出 H 与六边形轮廓。

> 后续可选：若要继续压榨 16 px，可单独做一档「手调 16 px」（比如横梁 +1 px、略去内倒角光）；当前 Beta 1 没有为小尺寸另画一套，保证 16→1024 视觉一致。

## 5. 文件清单

除本文档外，全部位于 `design/icon/`：

| 文件 | 规格 | 用途 |
|---|---|---|
| [`app-icon.svg`](../design/icon/app-icon.svg) | 1024 画布，可编辑矢量；分层：投影 / 石墨底 / 琥珀主体 / H 门洞 / 轮廓光 | 图标源文件（改色、改形从这里开始） |
| [`app-icon-1024.png`](../design/icon/app-icon-1024.png) | 1024 × 1024，RGBA，透明外角 | 图标母版；iconset 的 1024 档 |
| [`app-icon-256.png`](../design/icon/app-icon-256.png) | 256 × 256，RGBA | 256 档；**README 小图源**（README 实际用 `docs/assets/icon-256.png` 镜像，见 §6） |
| [`AppIcon.iconset/`](../design/icon/AppIcon.iconset) | 10 个规范 PNG（见下表） | iconutil 输入；Xcode/打包可复用 |
| [`AppIcon.icns`](../design/icon/AppIcon.icns) | 1,092,524 bytes；10 档 + info | 直接放进 `.app/Contents/Resources/` |
| [`brand-mark.svg`](../design/icon/brand-mark.svg) | 1024 画布，透明底，单色琥珀 `#F29E26`，H 镂空 | 品牌标识矢量源（README/文档/头图） |
| [`brand-mark-512.png`](../design/icon/brand-mark-512.png) | 512 × 512，RGBA，透明底 | 品牌标识位图（浅/深底通用） |
| [`icon-preview.png`](../design/icon/icon-preview.png) | 1600 × 1100，RGB | 设计校验板：深浅底、尺寸阶梯、32/16 放大、色板、几何 |
| [`build-icons.py`](../design/icon/build-icons.py) | 可重复执行的生成脚本 | 从 SVG 重建 PNG / iconset / icns 并自检（详见 §8） |

`AppIcon.iconset/` 命名（macOS 标准）：

| 文件 | 像素 | 文件 | 像素 |
|---|---|---|---|
| `icon_16x16.png` | 16 | `icon_16x16@2x.png` | 32 |
| `icon_32x32.png` | 32 | `icon_32x32@2x.png` | 64 |
| `icon_128x128.png` | 128 | `icon_128x128@2x.png` | 256 |
| `icon_256x256.png` | 256 | `icon_256x256@2x.png` | 512 |
| `icon_512x512.png` | 512 | `icon_512x512@2x.png` | 1024 |

生成时 SHA-256（2026-12-26）：

| 文件 | SHA-256 |
|---|---|
| `app-icon.svg` | `a6c6926b36dd03d7ee48b9e6193c5a13263a87cc0f25ceed36f6f5e4517d9916` |
| `app-icon-1024.png` | `aeb0e2d401dc31b66c3f35aea93393c52ac414076e58d7e8b34e84eab4a5b665` |
| `app-icon-256.png` | `1caebf0b622be9042ea60feba0f5f6d59001c7d31226c10cb2ee0716f7fcb43e` |
| `brand-mark.svg` | `d301203493f9ba24d6ae375a12c40867859050aa332c2b84d845f81c6bb80c92` |
| `brand-mark-512.png` | `44ed9a131ef7e59c54cb147be167e58cbf35abd6c3cf553d701fb5637e930a84` |
| `AppIcon.icns` | `6c411a9c6cddea41537f9482ceb59f2d959059a590ef1e857b9e08531802bd3d` |
| `icon-preview.png` | `baf90a2865445e0a7b801cc498961a64158fac2646d8d5a065f6e121a7b60097` |

## 6. 用法

### README

```html
<p align="center">
  <img src="docs/assets/icon-256.png" alt="HIVE's Harness 应用图标" width="112" height="112">
</p>
```

- `docs/assets/icon-256.png` 是 `design/icon/app-icon-256.png` 的逐字节镜像（SHA-256 `1caebf0b…` 相同，由 lead 复制）；**母版以 `design/icon/` 为准**。若镜像缺失，重新复制即可：

  ```bash
  mkdir -p docs/assets
  cp design/icon/app-icon-256.png docs/assets/icon-256.png
  ```

- 小图保持 1:1、不裁圆角、不加投影/描边（图标已自带 100 px 留白与投影）；建议显示 96–128 px（README 当前为 112）。
- 品牌标识（透明底、单色琥珀，适合放在深色/中性色底上）：

```html
<img src="design/icon/brand-mark.svg" alt="HIVE's Harness" width="96" height="96">
```

PNG 回退：`design/icon/brand-mark-512.png`（lead 已镜像为 `docs/assets/brand-mark-512.png`；`docs/assets/icon-1024.png` 同理是 1024 母版镜像）。在深色底上，把 `brand-mark.svg` 的 `fill` 从 `#F29E26` 改成 `#FFCC5C` 即可提亮（不要加描边、渐变或阴影）。

### 接入 `.app`（Beta 后续步骤，本次未改）

当前 `scripts/Info.plist` 没有 `CFBundleIconFile`，`scripts/make_app.sh` 也没有拷贝图标；**按要求本次仅写 `design/icon/` 与本文档**。接入时三步：

1. 拷贝图标到 bundle：

   ```bash
   cp design/icon/AppIcon.icns build/HiveHarness.app/Contents/Resources/AppIcon.icns
   ```

2. 在 [`scripts/Info.plist`](../scripts/Info.plist) 加入（`CFBundleIconFile` = 资源中的图标文件名）：

   ```xml
   <key>CFBundleIconFile</key>
   <string>AppIcon</string>
   ```

   （不带 `.icns` 后缀；macOS 会补全为 `AppIcon.icns`。若使用带后缀的写法，需与资源文件名一致。）

3. 若由 [`scripts/make_app.sh`](../scripts/make_app.sh) 组装，在 codesign 之前加：

   ```bash
   mkdir -p "$APP/Contents/Resources"
   cp design/icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
   ```

   然后重新签名；必要时 `touch build/HiveHarness.app` 并重启 Finder/Dock 以刷新缓存。

验证：`sips -g pixelWidth -g pixelHeight -g format build/HiveHarness.app/Contents/Resources/AppIcon.icns` 应显示 `1024 / 1024 / icns`；用 `plutil -p build/HiveHarness.app/Contents/Info.plist | grep CFBundleIconFile` 确认键存在。参考：[CFBundleIconFile（Apple Developer Documentation）](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleiconfile)。

> 说明：`CFBundleIconFile` 负责传统 `.icns` 路径；如之后改用 Xcode Asset Catalog / Icon Composer（`.icon`），应使用 `CFBundleIconName` / `ASSETCATALOG_COMPILER_APPICON_NAME` 与分层图标，而不是继续往 Info.plist 手写 `CFBundleIconFile`。

### 品牌标识使用规则

- **要**：保持 1:1；优先使用 SVG；留出足够呼吸区（≥ 0.25 × 标记高度）；浅底用 `#F29E26`，深底可用 `#FFCC5C`；单色使用（黑白/单色印刷）。
- **不要**：拉伸、旋转、加投影/外发光/描边、改 H 的比例或填死 H 孔、把标识压在低对比或复杂照片上、和系统 Apple 标志并排、把 `brand-mark` 当应用图标直接打成 `.icns`（应用图标请用 `AppIcon.icns`）。
- 应用内现有的 `HiveMark`（SF Symbol `hexagon.fill` + H）可继续用于小尺寸 UI 入口；如未来统一品牌，可把 `HiveMark` 的图形替换为 `brand-mark` 的路径（本次未改应用代码）。

## 7. Apple HIG 对照与参考

以下链接均在 **2026-12-26** 实际访问核对（HIG 页面以 `.md` 源核对正文）；不是凭记忆编写：

| 参考 | 核对到的要点 | 本图标的对应 |
|---|---|---|
| [Human Interface Guidelines · App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons) | 图标要 unique、memorable、可一眼认出；embrace simplicity、minimal number of shapes；背景简单；避免极细线；文字仅在必要时；macOS 图标 1024×1024、sRGB；可用非分层位图或 Icon Composer 分层文件 | 单一六边形 + H 负形；无文字；粗笔画；深石墨简单底；1024 母版 |
| [Say hello to the new look of app icons（WWDC25 · 220）](https://developer.apple.com/videos/play/wwdc2025/220/) | 1024 画布；统一网格、更圆的圆角；macOS 图标以画布形状为蒙版；Liquid Glass 分层/高光/折射；旧图标会被系统套用新模板 | 解释「为什么现在 HIG 与 824 预圆角模板有出入」及后续 Icon Composer 迁移方向（见下） |
| [Icon Composer（Apple Developer）](https://developer.apple.com/icon-composer/) | 将分层素材导入 Icon Composer，由系统应用 Liquid Glass；支持 Default/Dark/Mono；页面注明需要 macOS 26.4+ | 后续正式版的 Liquid Glass 路线 |
| [Apple Design Resources](https://developer.apple.com/design/resources/) | 官方设计模板与资源入口（macOS 区当前列出 UI Kit；本次仅核对页面，未下载模板） | 官方模板/资源入口；824 与 185.4 的数值另用论坛帖交叉核对 |
| [Apple Developer Forums · Specs for app icon for macOS app](https://developer.apple.com/forums/thread/670578) | 社区核对帖：1024 画布、824 × 824 图形、圆角 185.4；该帖可能触发人机验证 | 824/185.4 的交叉核对（非 HIG 正文） |
| [HIG · Icons](https://developer.apple.com/design/human-interface-guidelines/icons) | 界面图标要 single concept、highly simplified；自定义图标用矢量；避免 Apple 硬件复制品 | 品牌标识单色矢量、单一概念；不复制 Apple 元素 |
| [CFBundleIconFile](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleiconfile) | bundle 图标文件对应的 Info.plist 键 | 接入 `.icns` 时使用 |

**在 HIG 上的一个诚实说明**：截至本次核对，现行 HIG（2026-10-28 更新）建议「提供未遮罩的方形图层，由系统施加圆角」，并用 Icon Composer 做 Liquid Glass；`824 × 824 + 100 px 留白 + r = 185.4` 是 Big Sur 以来的经典 macOS 图标模板（也符合本次 Beta 的 `.icns` / `CFBundleIconFile` 路线与任务要求）。因此 Beta 1 交付的是**经典预圆角路线**；在较新的 macOS 上系统可能再套用新版模板/材质（本次未运行 app 构建，也未做真机外观验证）。若 Beta 后要上 Icon Composer：保留本 SVG 的六边形 + H 比例，导出**满版方形、透明背景的分层素材**（背景层 / 琥珀层 / 高光层），由系统负责遮罩与材质即可——不要把当前带投影的 824 磁贴直接当分层源。

## 8. 复现与校验记录

### 重新生成

```bash
python3 design/icon/build-icons.py
```

依赖：macOS（`iconutil`）、Google Chrome/Chromium（无头渲染 SVG；可用 `CHROME_BIN` 指定）、Python 3 + Pillow + numpy。脚本会重绘 `app-icon-1024.png`、`app-icon-256.png`、`brand-mark-512.png` 与 `AppIcon.iconset/`、`AppIcon.icns`，并用 `iconutil -c iconset` 回读校验 10 个档位与 alpha 是否一致。`icon-preview.png` 是设计校验板，不由此脚本生成。

> 本机默认 `python3` 没有 Pillow 时，请用带 Pillow 的 Python 运行；不要用 `sips -z` 代替（实测 sips 降采样的边缘/alpha 与预乘 LANCZOS 差异明显，16/32 px 会变糊）。

### 本次实际跑过的校验

```text
$ sips -g pixelWidth -g pixelHeight -g hasAlpha app-icon-1024.png app-icon-256.png brand-mark-512.png AppIcon.icns
  app-icon-1024.png  : 1024 × 1024, hasAlpha yes
  app-icon-256.png   : 256 × 256, hasAlpha yes
  brand-mark-512.png : 512 × 512, hasAlpha yes
  AppIcon.icns       : 1024 × 1024, hasAlpha yes, format icns

$ iconutil -c iconset AppIcon.icns -o /tmp/verify.iconset   # exit 0, 10 files
  -> 10/10 尺寸与 alpha 通道一致
  -> 8/10 档 RGBA 像素完全一致；仅 icon_16x16.png 与 icon_32x32.png 两个非 @2x
     小档在半透明像素的 RGB 上有差（iconutil 对这两个小档使用旧式 ARGB 编码，
     alpha 完全相同；合成后肉眼无差别，见预览图像素校验）

$ qlmanage -t -s 512 -o /tmp/qlcheck AppIcon.icns   # 成功生成 512×512 缩略图
$ xmllint --noout design/icon/app-icon.svg design/icon/brand-mark.svg   # 通过
$ iconutil -c icns design/icon/AppIcon.iconset -o design/icon/AppIcon.icns  # exit 0
```

- `app-icon-1024.png`：RGBA，画布四角与四边 alpha 均为 0；有内容的 alpha bbox 为 `(67, 81) – (957, 971)`（含烘焙投影，全部落在 1024 画布内）；磁贴顶/底采样约为 `#48484A`（含顶光）/ `#141415`。
- `brand-mark-512.png`：RGBA，四角 alpha 0，中心 H 镂空 alpha 0；alpha bbox 为 `(87, 62) – (425, 450)`。
- `AppIcon.icns`：1,092,524 bytes，内部包含 `ic04 ic05 ic07 ic08 ic09 ic10 ic11 ic12 ic13 ic14 info`。
- 目视校验：已用 `read_image` 查看 `app-icon-1024.png`、`icon-preview.png`（含 32×5 / 16×8 放大、深浅底）与 `qlmanage` 生成的 icns 缩略图。
- 重跑 `build-icons.py` 后，`app-icon-1024.png` / `app-icon-256.png` / `brand-mark-512.png` / `AppIcon.icns` 的 SHA-256 与上表一致（生成可复现）。
- 未运行 app 构建、未修改 `Info.plist` / 打包脚本 / README、未提交 git。

## 9. 后续可做

- **Icon Composer / Liquid Glass**：按现行 HIG 做满版方形分层源与 Default/Dark/Mono 变体（现有 SVG 可作为形状与配色参考）。
- **16 px 手调档**：如后续反馈 16 px 不够锐，可保留当前通用降采样，同时给 `icon_16x16.png` 一张手工像素对齐版（横梁略加粗、去掉内倒角光）。
- **品牌资产配套**：深色底专用的 `brand-mark-on-dark`（`#FFCC5C`）、README 暗色主题适配、社交预览图（1200×630）等，可沿用同一网格与色板。
- **接入**：按 §6 更新 `Info.plist` 与 `make_app.sh`，并在真实 Dock/Finder/通知中心里复验（尤其 macOS 26+ 的新模板行为）。

---

*Beta 1 · 2026-12-26 · 仅写入 `design/icon/` 与 `docs/DESIGN_ICON.md`。*
