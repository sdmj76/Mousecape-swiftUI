<div align="center">

<div style="width: 160px;">
  <!-- Light mode -->
  <img src="Screenshot/Icon-Light.png#gh-light-mode-only" width="160">
  <!-- Dark mode -->
  <img src="Screenshot/Icon-Dark.png#gh-dark-mode-only" width="160">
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

一款免费的 macOS 光标管理器，让你轻松替换 Mac 系统指针。
<br/>
**适配 macOS 27，全面采用液态玻璃设计。支持一键转换Windows光标**
<br/>
[English](README.md) | 中文
</div>

---

## 界面展示

<div align="center" style="display: flex; gap: 20px; justify-content: center; align-items: flex-start;">
  <img src="Screenshot/Home_lg.png#gh-light-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Edit_lg.png#gh-light-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Home_dk.png#gh-dark-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Edit_dk.png#gh-dark-mode-only" width="48%" style="height: auto;" />
</div>

> 截图中展示的光标主题 "Kiriko" 由 [ArakiCC](https://space.bilibili.com/14913641) 制作，在示例文件中提供。

## 功能特性

- 自定义 Mac 系统光标，支持静态和动画光标
- **完整动画支持** — 每个光标最多保存 512 帧，在支持的 Mac 上完整播放长动画
- **高清光标** — 根据原图生成多种分辨率，放大光标时保留更多细节
- **MacBook Neo 支持** — 默认开启兼容模式，减少自定义光标自动变回系统指针的情况
- **跟随系统外观** — 分别设置浅色和深色模式的光标主题，随系统外观自动切换
- **菜单栏快速切换** — 无需打开主应用，即可在菜单栏切换光标主题
- **光标阴影** — 为自定义光标添加阴影，让光标在不同背景下更容易看清
- 一键转换 Windows 格式指针（.cur / .ani），覆盖 85% 的 macOS 光标类型
- 直观的热点编辑 — 在预览中直接拖拽热点，或使用滑块精确定位、一键居中
- 光标动静态切换 — 每个光标主题可独立切换动画/静态显示，应用后同样生效
- 在访达中使用「快速查看」预览 Windows 光标文件（.cur / .ani）
- 左手模式：水平翻转光标，适合左手用户
- 多语言支持：简体中文、繁体中文、英语、日语、韩语、德语、法语

## 下载安装
### 系统要求

- macOS Sonoma (14) 或更高版本
- 支持架构：同时支持 Intel 和 Apple Silicon Mac（通用二进制）

在本 GitHub 页面的 [Releases](https://github.com/sdmj76/Mousecape-swiftUI/releases) 部分下载最新版本。

如果遇到问题，建议优先查看[故障排除](#故障排除)章节。

## 示例光标

本仓库的示例光标位于 [Example](Example/) 目录下，包含以下光标

**Kiriko.cape**： 由 [ArakiCC](https://space.bilibili.com/14913641) 制作，使用 CC BY-NC-ND 4.0（署名-非商业性-禁止演绎 4.0）许可证

**Default_macOS 15.cape**： 由 macOS 15系统提取的默认光标

**Default_macOS 26.cape**： 由 macOS 26系统提取的默认光标

[Windows](Example/Windows/)： 存放部分示例光标的 Windows版本

## 快速开始

<details>
<summary>设置开机启动</summary>

1. 打开 Mousecape 应用
2. 进入 **设置 > 通用**，开启 **开机自动应用**

开启后，Mousecape 的后台助手会在登录时启动。打开「显示菜单栏工具」后，你可以通过菜单栏图标：
- 打开 Mousecape 应用
- 重置为系统默认光标

> **注意：** 关闭「显示菜单栏工具」只会隐藏图标，后台助手仍会继续监控会话。

</details>
<br>
<details>
<summary>创建自定义光标/ 导入 Windows 格式光标</summary>

- 导入 Windows 格式光标
  Mousecape 支持一键转换 Windows 光标类型：

  1. 下载的 Windows 光标包解压
  2. 在菜单栏选择 **文件 > 从 Windows 导入...**
  3. 选择包含光标文件和有效 `.inf` 配置文件的文件夹

  整包导入需要读取所选文件夹中 `.inf` 文件的 `[Scheme.Reg]` 部分来匹配光标类型。如果没有有效的配置文件，可以在编辑器中逐个拖入 `.cur` 或 `.ani` 文件。

- 创建自定义光标
  1. 点击 "+" 按钮添加新光标套装
  2. 点击 "+" 按钮添加要自定义的指针
  3. 将图片或光标文件拖放到编辑窗口中
  4. 在预览中拖拽热点或使用滑块精确定位，并调整其他参数
  5. 保存并应用你的主题

> **高清光标**
>
> 导入时，Mousecape 会根据原图生成多种分辨率的光标。为了让放大后的光标更清晰，请尽量使用高分辨率的原始图片或 Windows 光标文件。旧版导入的光标需要从原始文件重新导入，才能获得更高分辨率。

**现代 / 传统 模式**

Mousecape 提供两种 `显示 / 编辑` 模式，可通过 设置 > 外观 > 显示模式 切换：

- **现代模式**：以 15 个 Windows 光标分组展示。编辑一个光标后自动同步到同组内所有相关的 macOS 光标类型。
- **传统模式**：逐个编辑 52 个 macOS 光标类型，保留完整控制。
</details>
<br>
<details>
<summary>完整动画支持</summary>

每个光标最多可保存 **512 帧**。目前，超过 24 帧的动画可在运行 **macOS 15 或更高版本**、通过支持检测的 **Apple Silicon（ARM）Mac** 上完整播放。Intel Mac 暂未测试。

Mousecape 会自动检测，无需手动设置。你可以在 **设置 > 高级 > 高帧率光标支持** 查看结果。

如果无法完整播放，Mousecape 会临时使用 24 帧，保持动画循环时长不变。主题文件仍保留已保存的全部帧。

> 如果旧版已将动画缩减到 24 帧，请重新导入原始动画文件以恢复完整动画。

</details>
<br>
<details>
<summary>导入/导出 .cape 格式光标（分享用）</summary>

- 选择 **文件 > 导入 Cape...**，然后选择要导入的 **.cape** 文件
- 或将 **.cape** 文件拖到 Mousecape 主页面导入
- 或在访达中双击 **.cape** 文件导入
- 选中主题，选择 **文件 > 导出 Cape...**，然后选择保存位置

> **.cape** 为 Mousecape 专用光标格式，文件内包含了一整套光标的内容
>
> **注意：** Mousecape 保存主题时优先使用 HEIF 格式存储图像。如果无法使用 HEIC 编码或编码后的图像无法读取，则改用 PNG。旧版 Mousecape 可能无法打开含 HEIF 图像的主题。

</details>
<br>
<details>
<summary>重置系统光标</summary>

如果你想恢复为 macOS 默认光标，可以：

- 在菜单栏选择 **文件 > 恢复系统默认光标**

</details>
<br>
<details>
<summary>提取当前光标</summary>

如果你想提取当前正在使用的光标，可以：

- 在菜单栏选择 **文件 > 提取当前光标**，或按 **⌘R**

</details>

### 支持的图片格式

- **常规图片格式**：PNG、JPEG、TIFF、GIF
- **Windows 光标格式**：.cur（静态）、.ani（动画）

## 故障排除

如果遇到问题，请先查看以下常见解决方案。更多帮助请[提交 Issue](https://github.com/sdmj76/Mousecape-swiftUI/issues)。

> **Mousecape 的图像尺寸和动画帧数限制**
>
> *图像尺寸限制*
>
> - 最大导入尺寸：**1024×1024 像素**（超过此尺寸的图像将被拒绝）
> - 按单帧最长边生成不同分辨率的图像。64 像素及以下生成 1x 和 2x，65–160 像素增加 5x，超过 160 像素再增加 10x。各档画布边长分别为 32、64、160 和 320 像素。
> - 如果原图大于目标尺寸，会自动缩小
> - 如果导入的图像小于目标尺寸，会自动放大（可能导致质量下降）
>
> *动画帧数限制*
>
> - 每个光标最多保存 **512 帧**。导入更长的动画时，Mousecape 会均匀采样并保持循环时长。
> - 超过 24 帧的动画能否完整播放取决于设备和系统版本，详见下方「动画不够流畅或只有 24 帧」。
> - 如果 WindowServer 无法完整备份系统光标，Mousecape 会为当前登录会话保存完整精灵图。恢复时若只能播放 24 帧，仍会保留完整备份以供重试。
>
> 旧版本已丢弃的帧需要从原始动画重新导入。

<br>
<details>
<summary>动画不够流畅或只有 24 帧</summary>

1. 确认 Mac 使用 Apple Silicon 芯片，并运行 macOS 15 或更高版本。Intel Mac 暂未测试。
2. 打开 **设置 > 高级 > 高帧率光标支持**。如果显示不支持，点击 **重新检测**。
3. 如果显示支持，请在编辑器中查看光标的帧数。如果原始动画超过 24 帧，但旧版主题只保留了 24 帧，请重新导入原始动画文件。

更多信息请参阅[完整动画支持说明](docs/full-frame-animations.md)。

</details>
<br>
<details>
<summary>光标放大后仍然模糊</summary>

原图分辨率较低，或旧版主题没有保留高清图像时，放大光标可能会变模糊。请用新版 Mousecape 重新导入高分辨率的原始图片或 Windows 光标文件。仅重新保存旧版 `.cape` 文件无法恢复已丢失的细节。

</details>
<br>
<details>
<summary>光标修改仅在 Mousecape 应用内 / Dock 区域生效</summary>

**症状**：光标修改在 Mousecape 应用内 / Dock 区域时才生效，移动到其他地方会恢复为系统默认光标。

**原因**：macOS 系统设置中的自定义指针颜色会阻止 Mousecape 成功应用全局光标。

**解决方案**：将系统指针颜色重置为默认设置：

1. 打开 **系统设置** > **辅助功能** > **显示**
2. 找到 **指针** 部分
3. 点击 **重设颜色** 按钮
4. 重新在 Mousecape 中应用光标主题

光标必须使用默认颜色方案（白色轮廓、黑色填充），Mousecape 才能正常工作。

</details>
<br>
<details>
<summary>光标在部分软件不生效</summary>

**症状**：光标在软件窗口内不生效，如终端、Excel

**原因**：部分软件会配置自定义光标，覆盖系统光标配置

**解决方案**：暂无安全解决方案，此问题只会在部分软件出现，影响范围不大。

</details>
<br>

**MacBook Neo 特定**

如果自定义光标自动变回系统指针，请在 **设置 > 通用 > 光标** 中确认「MacBook Neo 兼容模式」已开启。
Mousecape 在 MacBook Neo 上默认开启此选项。[相关讨论](https://www.reddit.com/r/macbook/comments/1rvde0d/strange_laggy_cursor_issue_with_neo/)

## 捐赠

如果你觉得我的UI重制做的不错，可以支持我一下 :)

<div align="center">
<img src="Screenshot/Donate.png" width="640">
</div>

## 致谢

- 原始项目由 [Alex Zielenski](https://github.com/alexzielenski) 创建
- 演示以及示例光标 "Kiriko" 由 [ArakiCC](https://space.bilibili.com/14913641) 制作
- UI指导由 [Winter喵](https://space.bilibili.com/15016945) 帮助
- SwiftUI 界面重构及液态玻璃适配由 [sdmj76](https://space.bilibili.com/224661756) 完成
- SwiftUI 代码编程及本地化由 [Claude Code](https://claude.ai/code) 辅助编写

## 反馈与问题

如有问题或建议，欢迎在 [GitHub Issues](https://github.com/sdmj76/Mousecape-swiftUI/issues) 提出。

## 作者的话

这只是一个工具，我美化了它的UI。但最重要的还是你的光标内容 :)

---

> **许可证声明：** 本项目采用双段式许可证。Alex Zielenski 的原始代码（ObjC 模型层、私有 API 层）保留其原始 BSD 类条款。sdmj76 的所有 SwiftUI 界面、CLI 重写、Windows 光标转换及文档受 Mousecape 非商业许可证约束，禁止再分发且必须保留署名。由于编译后的应用同时包含两部分代码，再分发整体软件需遵守更严格的条款。详见 [LICENSE](LICENSE)。
