<div align="center">

<div style="width: 160px;">
  <!-- Light mode -->
  <img src="../Screenshot/Icon-Light.png#gh-light-mode-only" width="160">
  <!-- Dark mode -->
  <img src="../Screenshot/Icon-Dark.png#gh-dark-mode-only" width="160">
</div>

# Mousecape-swiftUI

<p>
  <!-- GitHub Downloads -->
  <a href="https://github.com/sdmj76/Mousecape-swiftUI/releases">
    <img src="https://img.shields.io/github/downloads/sdmj76/Mousecape-swiftUI/total" alt="GitHub all releases">
  </a>
  <!-- GitHub Release Version -->
  <a href="https://github.com/sdmj76/Mousecape-swiftUI/releases">
    <img src="https://img.shields.io/github/v/release/sdmj76/Mousecape-swiftUI" alt="GitHub release (with filter)">
  </a>
  <!-- GitHub Issues -->
  <a href="https://github.com/sdmj76/Mousecape-swiftUI/issues">
    <img src="https://img.shields.io/github/issues/sdmj76/Mousecape-swiftUI" alt="GitHub issues">
  </a>
  <!-- GitHub Stars -->
  <a href="https://github.com/sdmj76/Mousecape-swiftUI/stargazers">
    <img src="https://img.shields.io/github/stars/sdmj76/Mousecape-swiftUI" alt="GitHub Repo stars">
  </a>
</p>

一款免费的 macOS 光标管理器，采用液态玻璃设计，支持一键转换 Windows 光标。

[下载最新版](https://github.com/sdmj76/Mousecape-swiftUI/releases/latest) · [快速开始](#快速开始) · [进阶功能](#进阶功能) · [常见问题](#常见问题) · [更新日志](RELEASE_NOTES_zh.md)

[English](../README.md) | 中文
</div>

---

## 界面展示

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../Screenshot/Home_zh_dk.png">
    <img src="../Screenshot/Home_zh_lg.png" alt="Mousecape 主界面" width="48%">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../Screenshot/Edit_zh_dk.png">
    <img src="../Screenshot/Edit_zh_lg.png" alt="光标编辑器" width="48%">
  </picture>
</div>

> 截图中展示的光标主题 "Kiriko" 由 [ArakiCC](https://space.bilibili.com/14913641) 制作，在示例文件中提供。

## 功能特性

- **自定义光标** — 用静态图片或动画替换 Mac 系统光标
- **Windows 光标转换** — 整包导入主题，或单独使用 `.cur` 和 `.ani` 文件
- **高清光标与完整动画** — 放大时保留更多细节，每个光标最多保存 512 帧
- **主题分享与快速查看** — 导出更小巧的 `.capez` 主题文件，并在访达中直接预览 `.capez`、`.cur` 和 `.ani` 文件
- **主题切换** — 跟随系统深浅色外观自动切换，或从菜单栏手动选择
- **可视化编辑** — 在预览中拖动热点、调整动画速度
- **MacBook Neo 支持** — 默认开启兼容模式，减少光标自动变回系统指针的情况
- **多语言界面** — 简体中文、繁体中文、英语、日语、韩语、德语、法语

## 下载安装

支持运行 **macOS 14 或更高版本**的 Intel 和 Apple Silicon Mac。

[下载最新版 Mousecape](https://github.com/sdmj76/Mousecape-swiftUI/releases/latest)，解压后将 Mousecape 拖入「应用程序」文件夹并打开。首次打开时如果提示无法验证，请查看[常见问题](#安装与启动)。

## 快速开始

[在哔哩哔哩观看 Mousecape 视频教程](https://bilibili.com/video/BV14wUEzeEcZ/)

### 应用第一个光标主题

1. 从 [Kiriko.capez](../Example/Kiriko.capez)、[Splatoon3.capez](../Example/Splatoon3.capez) 和 [SideOrder.capez](../Example/SideOrder.capez) 中任选一个主题下载。如果打开的是 GitHub 文件页，点击右上角的下载按钮。
2. 双击 `.cape` 或 `.capez` 文件，或将它拖到 Mousecape 主页。也可以选择 **文件 > 导入 Cape...**（⌘I）。
3. 选中导入的主题，点击右上角的对勾（**应用**）。
4. **务必在「设置 > 通用」中开启「开机自动应用」**。否则，重启 Mac 后需要手动重新应用主题。

想换回系统光标？在 Mousecape 的菜单栏选择 **文件 > 恢复系统默认光标**。

Kiriko 由 [ArakiCC](https://space.bilibili.com/14913641) 制作，采用 CC BY-NC-ND 4.0（署名-非商业性使用-禁止演绎）许可。Splatoon 3 和 Side Order 的光标由 [Padotagi](https://blog.naver.com/padotagi_blog) 制作。

<details>
<summary>导入 Windows 光标主题</summary>

1. 解压 [Windows 光标包](../Example/Windows/)，找到直接包含有效 `.inf` 配置文件和光标文件的文件夹。
2. 将一个或多个文件夹拖到 **主页**，可以同时拖入 `.cape` 或 `.capez` 文件。也可以通过 **文件 > 从 Windows 导入...**（⇧⌘I）选择单个文件夹。
3. 选中新主题，点击 **应用**。

批量导入多个文件或文件夹时，Mousecape 会汇总成功和失败的项目，并可随时通过 **文件 > 查看上次导入结果…** 重新查看。

有些光标包（如 [Splatoon 3 和 Side Order 的 Windows 压缩包](../Example/Windows/Splatoon%203%20and%20Side%20Order.zip)）不含 `.inf` 文件，可以在[编辑器](#进阶功能)中逐个添加 `.cur` 或 `.ani` 文件。要直接导入这两套主题，请使用上方的 `.capez` 文件。

</details>

## 进阶功能

<details>
<summary>创建与编辑光标主题</summary>

1. 选择 **文件 > 新建Cape**，或选中已有主题并点击 **编辑**。
2. 默认的 **现代** 模式下，直接在侧边栏选择光标分组。**传统** 模式下，选择已有光标，或点击 **+** 添加光标类型。
3. 点击预览区选择文件，或将文件拖入预览区。支持 PNG、JPEG、TIFF、GIF，以及 Windows 的 `.cur` 和 `.ani` 文件。
4. 在预览中拖动热点，指定点击实际生效的位置。例如，箭头光标的热点通常放在箭头尖端。也可以用滑块微调或一键居中。
5. 按 **⌘S** 保存后可以继续编辑。编辑完成后，回到 **主页** 点击 **应用**。

在访达中选中 `.capez` 主题或 Windows `.cur` / `.ani` 光标文件并按空格键，即可快速查看。

</details>
<br>

<details>
<summary>选择现代模式或传统模式</summary>

在 **设置 > 外观 > 显示模式** 中切换。

- **现代** 将相似的光标分成 15 组。编辑一个光标，同组的其他光标会一起更新，适合快速制作整套主题。
- **传统** 可分别编辑 52 种 macOS 光标，适合只更改某一种指针。

**主页** 预览区下方的数字在 **现代** 模式下表示分组数，在 **传统** 模式下表示单个光标的数量。

</details>
<br>

<details>
<summary>设置动画与播放速度</summary>

在编辑器中选中动画光标，将速度调到 **0.5× 至 3×**，预览会随之更新。关闭主题动画后，应用时只显示第一帧。

每个光标最多保存 **512 帧**。导入更长的动画时，Mousecape 会均匀选取 512 帧，保持循环时长。

在运行 **macOS 14 Sonoma 或更高版本**的 **Apple Silicon Mac** 上，Mousecape 通过注册和回读检测后即可播放超过 24 帧的动画。Intel Mac 暂未测试。可在 **设置 > 高级 > 高帧率光标支持** 查看自动检测结果。

如果无法完整播放，Mousecape 会临时使用 24 帧，保持循环时长和主题文件中的帧数不变。

</details>
<br>

<details>
<summary>高清光标与光标缩放</summary>

在 **设置 > 通用 > 光标缩放** 中拖动滑块，调整光标大小。Mousecape 会根据原图生成不同尺寸的光标。经常放大光标时，建议导入高分辨率的原始图片或 Windows 光标文件。

</details>
<br>

<details>
<summary>跟随系统外观切换主题</summary>

在 **设置 > 通用** 中开启 **随系统外观切换 Cape**，分别为浅色和深色模式选择主题。只选一个主题时，两种外观都会使用它。

手动应用其他主题会更新当前外观对应的选择。开启 **开机自动应用** 后，重新登录时后台助手会自动启动，无需打开主应用。

</details>
<br>

<details>
<summary>菜单栏工具</summary>

在 **设置 > 通用** 中开启 **显示菜单栏工具**。点击菜单栏中的 Mousecape 图标可查看当前主题，打开 **切换光标** 选择其他主题，或点击 **重置光标** 恢复系统默认指针。

<img src="../Screenshot/MenuBar_zh.png" alt="Mousecape 菜单栏中的当前主题和切换选项" width="180">

</details>
<br>

<details>
<summary>光标阴影与左手模式</summary>

打开 **设置 > 通用 > 光标**。

- 开启 **光标阴影**，让静态和动画光标在不同背景下更容易看清。原始图像不会改变。
- 选择 **左手**，水平翻转箭头等有方向的光标。

</details>
<br>

<details>
<summary>MacBook Neo 兼容模式</summary>

如果自定义光标经常变回系统指针，请在 **设置 > 通用 > 光标** 中确认 **MacBook Neo 兼容模式** 已开启。此选项在 MacBook Neo 上默认开启。

</details>
<br>

<details>
<summary>在访达中快速查看</summary>

Mousecape 内置访达快速查看与缩略图扩展，无需打开应用即可预览光标文件：

- **`.capez` 主题缩略图** — 在访达中直接显示最多 4 个代表光标的拼接缩略图。
- **`.capez` 主题快速查看** — 选中 `.capez` 文件并按空格键，可预览主题名称、作者、动静态标记及按分组排列的动画光标。超大主题可能超出快速查看的内存限制，届时请直接在 Mousecape 中打开。
- **Windows 光标** — 选中 `.cur` 或 `.ani` 文件并按空格键，即可快速查看静态或动画光标。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../Screenshot/QuickLookThumbnail_dk.png">
  <img src="../Screenshot/QuickLookThumbnail_lg.png" alt="访达中的 .capez 主题缩略图" width="100">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../Screenshot/QuickLook_dk.png">
  <img src="../Screenshot/QuickLook_lg.png" alt="访达中的 .capez 主题快速查看预览" width="520">
</picture>

</details>
<br>

<details>
<summary>导出主题与提取当前光标</summary>

- **分享主题** — 选中主题，选择 **文件 > 导出 Cape...**（⌘E），保存为 `.capez` 文件。Mousecape 只保留每个光标已保存的最高分辨率图像，相同图像只存一份，并进行无损压缩。
- **导入分享的主题** — 请使用 **Mousecape v1.3.2 或更高版本**导入 `.capez` 文件。已有的 `.cape` 文件仍可直接导入。
- **提取正在使用的光标** — 选择 **文件 > 提取当前光标** 或按 **⌘R**，将当前系统光标保存到主题库。

</details>

## 常见问题

### 安装与启动

<details>
<summary>首次打开时提示「无法验证是否为恶意软件」怎么办？</summary>

Mousecape 未使用 Apple 开发者 ID 证书签名，macOS 可能会阻止首次打开。请先确认安装包来自[本项目的发布页](https://github.com/sdmj76/Mousecape-swiftUI/releases)且未被篡改。

1. 尝试打开 Mousecape，关闭提示。
2. 前往 **系统设置 > 隐私与安全性**，向下滚动到页面底部附近，找到 Mousecape 旁的 **仍要打开**。
3. 点击 **仍要打开**，在确认窗口中点击 **打开**。

如果系统明确提示检测到恶意软件或应用会损坏电脑，请勿继续打开。参阅 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

</details>
<br>

<details>
<summary>为什么重启后光标变回默认样式？</summary>

在 **设置 > 通用** 中开启 **开机自动应用**，再应用一次想要使用的主题。重新登录后，后台助手会自动应用主题。

</details>
<br>

<details>
<summary>隐藏菜单栏图标后还能自动切换吗？</summary>

可以。关闭 **显示菜单栏工具** 后，助手会隐藏图标并停止扫描主题列表，仍会监听系统外观变化。应用或重置光标时，你可能会短暂看到第二个 MousecapeHelper 进程，操作完成后它会自动退出。

</details>

### 光标应用异常

<details>
<summary>为什么只有在 Mousecape 或 Dock 中能看到自定义光标？</summary>

自定义指针颜色可能影响主题显示。打开 **系统设置 > 辅助功能 > 显示 > 指针**，点击 **重设颜色**，然后重新应用主题。

</details>
<br>

<details>
<summary>为什么某些应用仍显示自己的光标？</summary>

部分应用会在特定区域使用自己的光标，覆盖系统指针。如果仅在个别应用中遇到这种情况，请查看该应用是否提供光标设置。

</details>

### 动画与清晰度

<details>
<summary>动画不流畅或只有 24 帧怎么办？</summary>

打开 **设置 > 高级 > 高帧率光标支持**。如果显示不支持，点击 **重新检测**。如果显示支持，请在编辑器中检查帧数。

旧版主题如果只保存了 24 帧，需要重新导入原始动画文件才能恢复丢失的帧。[了解完整动画的兼容范围](full-frame-animations.md)

</details>
<br>

<details>
<summary>为什么放大后仍然模糊？</summary>

如果原图较小或主题由旧版生成，请重新导入高分辨率原始文件。仅重新保存旧版 `.cape` 文件无法恢复丢失的细节。

</details>

### 文件导入与兼容性

<details>
<summary>为什么无法整包导入 Windows 光标？</summary>

请先解压，再选择直接包含有效 `.inf` 配置文件的文件夹。如果包内个别光标文件缺失或损坏，Mousecape 会继续导入其余有效光标，并在 **导入结果** 中按文件名列出失败原因。如果没有可用的配置文件，请新建主题，逐个将 `.cur` 或 `.ani` 文件拖入对应光标的预览区。

</details>
<br>

<details>
<summary>导入图片和动画有什么限制？</summary>

单帧的宽和高都不能超过 **1024 像素**。每个光标最多保存 **512 帧**，更长的动画会均匀采样，保持循环时长。

</details>
<br>

<details>
<summary>旧版 Mousecape 无法打开新主题怎么办？</summary>

v1.3.2 之前的旧版 Mousecape 无法导入 `.capez` 文件，也可能无法识别部分 `.cape` 文件中的图片格式。请更新至最新版 Mousecape 后重新导入。

</details>

## 反馈与问题

如有问题或建议，欢迎在 [GitHub Issues](https://github.com/sdmj76/Mousecape-swiftUI/issues) 提出。

## 捐赠

如果你觉得我的UI重制做的不错，可以支持我一下 :)

<div align="center">
<img src="../Screenshot/Donate.png" width="640">
</div>

## 致谢

- 原始项目由 [Alex Zielenski](https://github.com/alexzielenski) 创建
- 演示以及示例光标 "Kiriko" 由 [ArakiCC](https://space.bilibili.com/14913641) 制作
- Splatoon 3 和 Side Order 示例光标由 [Padotagi](https://blog.naver.com/padotagi_blog) 制作
- SwiftUI 界面重构及液态玻璃适配由 [sdmj76](https://space.bilibili.com/224661756) 完成
- Opus 4.5 和 GPT 6.3 Astra 协助完成了 SwiftUI 开发与本地化工作

## 作者的话

这只是一个工具，我美化了它的UI。但最重要的还是你的光标内容 :)

---

> **许可证声明：** 本项目采用双段式许可证。Alex Zielenski 的原始代码（ObjC 模型层、私有 API 层）保留其原始 BSD 类条款。sdmj76 的所有 SwiftUI 界面、CLI 重写、Windows 光标转换及文档受 Mousecape 非商业许可证约束，禁止再分发且必须保留署名。由于编译后的应用同时包含两部分代码，再分发整体软件需遵守更严格的条款。详见 [LICENSE](../LICENSE)。
