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

A free macOS cursor manager that allows you to easily replace Mac system pointers.
<br/>
**Compatible with macOS 27, featuring a fully liquid glass design. Supports one-click conversion from Windows cursor.**
<br/>
English | [中文](README_zh.md)
</div>

---

## Interface Display

<div align="center" style="display: flex; gap: 20px; justify-content: center; align-items: flex-start;">
  <img src="Screenshot/Home_lg.png#gh-light-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Edit_lg.png#gh-light-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Home_dk.png#gh-dark-mode-only" width="48%" style="height: auto;" />
  <img src="Screenshot/Edit_dk.png#gh-dark-mode-only" width="48%" style="height: auto;" />
</div>

> The cursor theme "Kiriko" shown in the screenshots is created by [ArakiCC](https://space.bilibili.com/14913641), available in the example files.

## Features

- Customize Mac system cursors, supporting both static and animated cursors
- **Full-frame animations** — Store up to 512 frames per cursor and play every saved frame on supported Macs
- **High-resolution cursors** — Mousecape generates multiple sizes from the original image to preserve detail at larger pointer sizes
- **MacBook Neo support** — Compatibility mode is on by default on MacBook Neo to help prevent custom cursors from reverting to the system pointer
- **Automatic appearance switching** — Choose separate themes for Light and Dark Mode and switch automatically with macOS
- **Menu bar switching** — Change cursor themes from the menu bar without opening the main app
- **Cursor shadows** — Add a shadow to make custom cursors easier to see against different backgrounds
- One-click conversion of Windows cursor formats (.cur / .ani), mapping 85% of macOS cursor types
- Intuitive hotspot editing — drag the hotspot directly in the preview, or fine-tune with sliders and one-click centering
- Animated/static cursor toggle — switch each theme between animated and static cursors, applied system-wide
- Preview Windows cursor files (.cur / .ani) with Quick Look in Finder
- Left-hand mode: mirror cursors horizontally for left-handed users
- Multi-language support: English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French

## Download & Installation
### System Requirements

- macOS Sonoma (14) or later
- Support Architectures: runs on both Intel and Apple Silicon Macs (Universal Binary)

Download the latest version from the [Releases](https://github.com/sdmj76/Mousecape-swiftUI/releases) section of this GitHub page.

If you encounter any problems, we recommend that you first check the [Troubleshooting](#troubleshooting) section.

## Example Cursors

Example cursors are located in the [Example](Example/) directory, including the following:

**Kiriko.cape**: Created by [ArakiCC](https://space.bilibili.com/14913641), licensed under CC BY-NC-ND 4.0 (Attribution-NonCommercial-NoDerivs 4.0)

**Default_macOS 15.cape**: Default cursors extracted from macOS 15 system

**Default_macOS 26.cape**: Default cursors extracted from macOS 26 system

[Windows](Example/Windows/): Windows version that stores sample cursors

## Getting Started

<details>
<summary>Set Up Launch at Login</summary>

1. Open the Mousecape app
2. Go to **Settings > General** and enable **Apply at Login**

When enabled, MousecapeHelper starts at login. With **Show Menu Bar Tool** turned on, you can use the menu bar icon to:
- Open the Mousecape app
- Reset to default system cursor

> **Note:** Turning off **Show Menu Bar Tool** hides the icon. MousecapeHelper continues monitoring your session in the background.

</details>
<br>
<details>
<summary>Create Custom Cursor Sets/ Import cursor from Windows format</summary>

- Import cursor from Windows format
  Mousecape supports one-click conversion of Windows cursor themes:

  1. Extract the downloaded Windows cursor package
  2. Choose **File > Import from Windows...**
  3. Select the folder containing the cursor files and a valid `.inf` file

  Folder imports require a valid `[Scheme.Reg]` section in an `.inf` file in the selected folder to match files to cursor types. Without one, drag individual `.cur` or `.ani` files into the editor.

- Create Custom Cursor Sets
  1. Click the "+" button to add a new cursor set
  2. Click the "+" button to add pointers to customize
  3. Drag and drop image or cursor files into the edit window
  4. Drag the hotspot in the preview or fine-tune it with sliders, and adjust other parameters
  5. Save and apply your theme

> **High-resolution cursors**
>
> Mousecape generates multiple cursor sizes from the original image during import. For sharper results at larger pointer sizes, use high-resolution images or Windows cursor files. To get higher resolutions for cursors imported with an older version, reimport the original files.

**Modern / Classic Mode**

Mousecape offers two `display / editing` modes, switchable via Settings > Appearance > Display Mode:

- **Modern Mode**: Displays cursors in 15 Windows cursor groups. Editing one cursor automatically applies changes to all related macOS cursor types in the same group.
- **Classic Mode**: Edit each of the 52 macOS cursor types individually for full control.

</details>
<br>
<details>
<summary>Full-Frame Animations</summary>

Each cursor can store up to **512 frames**. Full playback of animations longer than 24 frames is currently supported on **Apple silicon (ARM) Macs** running **macOS 15 or later** that pass the compatibility check. Intel Macs have not been tested.

Mousecape checks compatibility automatically. View the result under **Settings > Advanced > High Frame Rate Cursor Support**.

If full playback is unavailable, Mousecape plays a temporary 24-frame copy with the same loop duration. The theme file keeps all saved frames.

> If an older version reduced an animation to 24 frames, reimport the original animation file to restore the missing frames.

</details>
<br>
<details>
<summary>Import/Export .cape Format Cursors (For sharing)</summary>

- Choose **File > Import Cape...** and select a **.cape** file
- Or drag **.cape** files onto the Mousecape home screen to import them
- Or double-click a **.cape** file in Finder to import it
- Select a theme, choose **File > Export Cape...**, then choose where to save it

> **.cape** is Mousecape's proprietary cursor format, containing a complete set of cursors in one file
>
> **Note:** Mousecape saves cursor images in HEIF format when possible. If HEIC encoding fails or the encoded image cannot be read back, Mousecape uses PNG. Older versions of Mousecape may not open themes containing HEIF images.

</details>
<br>
<details>
<summary>Reset System Cursor</summary>

If you want to revert to the default macOS cursor, you can:

- Click **macOS menu bar > File > Reset System Cursor**

</details>
<br>
<details>
<summary>Extract Current Cursor</summary>

If you want to extract the cursors currently in use, you can:

- Choose **File > Dump Current Cursors** or press **⌘R**

</details>

### Supported Image Formats

- **Standard image formats**: PNG, JPEG, TIFF, GIF
- **Windows cursor formats**: .cur (static), .ani (animated)

## Troubleshooting

If you encounter issues, please check the common solutions below first. For more help, please [submit an Issue](https://github.com/sdmj76/Mousecape-swiftUI/issues).

> **Mousecape image size and animation frame limits**
>
> *Image Size Limit*
>
> - Maximum import size: **1024×1024 pixels** (larger images will be rejected)
> - Mousecape uses the longest side of each frame to choose image sizes. Up to 64 pixels, it creates 1x and 2x images. From 65 to 160 pixels, it adds 5x. Above 160 pixels, it also adds 10x. These sizes correspond to square canvases of 32, 64, 160 and 320 pixels.
> - Images larger than the target size are scaled down automatically
> - If the imported image is smaller, it will be scaled up (may result in lower quality)
>
> *Animation Frame Limit*
>
> - A cape stores up to **512 frames** per cursor. Mousecape samples longer imports evenly and preserves the loop duration.
> - Full playback of animations longer than 24 frames depends on your Mac and macOS version. See “Animations look choppy or have only 24 frames” below.
> - When a system cursor cannot be backed up at full length in WindowServer, Mousecape saves its complete image sheets for the current login. A restore that only plays 24 frames keeps the full backup for another attempt.
>
> Reimport the original animation to recover frames discarded by older versions.

<br>
<details>
<summary>Animations look choppy or have only 24 frames</summary>

1. Check that your Mac uses Apple silicon and runs macOS 15 or later. Intel Macs have not been tested.
2. Open **Settings > Advanced > High Frame Rate Cursor Support**. If the feature is unavailable, click **Recheck**.
3. If the feature is supported, check the frame count in the cursor editor. If the original animation had more than 24 frames but the older theme only has 24, reimport the original animation file.

Learn more about [full-frame animation support](docs/full-frame-animations.md).

</details>
<br>
<details>
<summary>Cursors look blurry when enlarged</summary>

The original image may have a low resolution, or an older theme may lack higher-resolution images. Reimport the original high-resolution image or Windows cursor file using the latest version of Mousecape. Saving an old `.cape` file again cannot restore lost detail.

</details>
<br>
<details>
<summary>Custom Cursor Only Applied in Mousecape App / Dock Area</summary>

**Symptoms:** The custom cursor only applied in Mousecape app or Dock area, moving out will revert cursor to system default.

**Cause:** macOS system settings for custom pointer colors can prevent Mousecape from successfully applying cursors globally.

**Solution:** Reset the system pointer color to the default setting:

1. Open **System Settings** > **Accessibility** > **Display**
2. Find the **Pointer** section
3. Click the **Reset Color** button
4. Re-apply your cursor theme in Mousecape

The pointer must use the default color scheme (white outline, black fill) for Mousecape to work properly.

</details>
<br>
<details>
<summary>Cursor Not Apply in Some Other Apps</summary>

**Symptoms:** Cursor does not take effect inside certain app windows, such as Terminal or Excel.

**Cause:** Some apps configure their own custom cursors, which override the system cursor settings.

**Solution:** There is currently no safe workaround. This issue only occurs in certain apps and has limited impact.

</details>
<br>

**MacBook Neo specific**

If a custom cursor reverts to the system pointer, check that **MacBook Neo Compatibility Mode** is enabled under **Settings > General > Cursor**. Mousecape enables this option by default on MacBook Neo. [Related discussion](https://www.reddit.com/r/macbook/comments/1rvde0d/strange_laggy_cursor_issue_with_neo/)

## Donate

If you like my UI remake, you can support me on [Ko-fi](https://ko-fi.com/sdmj76) :)



## Acknowledgments

- Original project created by [Alex Zielenski](https://github.com/alexzielenski)
- Demo and example cursor "Kiriko" created by [ArakiCC](https://space.bilibili.com/14913641)
- UI guidance by [Winter喵](https://space.bilibili.com/15016945)
- SwiftUI interface redesign and Liquid Glass adaptation by [sdmj76](https://space.bilibili.com/224661756)
- SwiftUI code programming and localization assisted by [Claude Code](https://claude.ai/code)

## Feedback & Issues

If you have questions or suggestions, please submit them on [GitHub Issues](https://github.com/sdmj76/Mousecape-swiftUI/issues).

## A Note from the Author

This is just a tool, and I've polished its UI. But what matters most is your cursor content :)

> *English version translated from Chinese by [Claude Code](https://claude.ai/code)*

---

> **License Notice:** This project uses a dual-section license. Alex Zielenski's original code (ObjC model layer, private API layer) remains under its original BSD-like terms. All SwiftUI interface, CLI rewrite, Windows cursor conversion, and documentation by sdmj76 are covered by the Mousecape Non-Commercial License, which prohibits redistribution and requires attribution. Because the compiled application includes both, redistributing the Software as a whole requires compliance with the stricter terms. See [LICENSE](LICENSE) for full details.
