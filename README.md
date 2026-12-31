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

A free cursor manager for macOS with a Liquid Glass interface and one-click Windows cursor conversion.

[Download](https://github.com/sdmj76/Mousecape-swiftUI/releases/latest) · [Quick start](#quick-start) · [Advanced features](#advanced-features) · [FAQ](#faq) · [Release notes](docs/RELEASE_NOTES.md)

English | [中文](docs/README_zh.md)
</div>

---

## Screenshots

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Screenshot/Home_en_dk.png">
    <img src="Screenshot/Home_en_lg.png" alt="Mousecape home screen" width="48%">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Screenshot/Edit_en_dk.png">
    <img src="Screenshot/Edit_en_lg.png" alt="Cursor editor" width="48%">
  </picture>
</div>

> The cursor theme "Kiriko" shown in the screenshots is created by [ArakiCC](https://space.bilibili.com/14913641), available in the example files.

## Features

- **Custom cursors** — Replace system pointers with still images or animations
- **Windows themes** — Import a whole cursor set or use individual `.cur` and `.ani` files
- **High-resolution cursors and full animations** — Keep more detail at larger sizes and store up to 512 frames per cursor
- **Theme sharing and Quick Look** — Export compact `.capez` themes and preview `.capez`, `.cur` and `.ani` files directly in Finder
- **Theme switching** — Follow Light and Dark Mode automatically or pick a theme from the menu bar
- **Visual editing** — Drag the hotspot in the preview and adjust animation speed
- **MacBook Neo support** — Compatibility mode is on by default to help prevent the system pointer from reappearing
- **Seven languages** — English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German and French

## Download and install

Mousecape runs on Intel and Apple silicon Macs with **macOS 14 or later**.

[Download the latest release](https://github.com/sdmj76/Mousecape-swiftUI/releases/latest), unzip it, drag Mousecape to Applications and open it. If macOS cannot verify the app, see the [FAQ](#installation-and-startup).

## Quick start

[Watch the Mousecape video tutorial on YouTube](https://youtu.be/HL0KT7XoKvg)

### Apply your first theme

1. Download [Kiriko.capez](Example/Kiriko.capez), [Splatoon3.capez](Example/Splatoon3.capez) or [SideOrder.capez](Example/SideOrder.capez). If GitHub shows a file page, click the download button at the top right.
2. Double-click the `.cape` or `.capez` file, drag it onto the Mousecape home screen or choose **File > Import Cape...** (⌘I).
3. Select the imported theme and click the checkmark (**Apply**) at the top right.
4. **Turn on Apply at Login in Settings > General** to keep your theme after a restart. Otherwise, you will need to reapply the theme manually after restarting your Mac.

To switch back, choose **File > Reset System Cursor** in Mousecape.

[ArakiCC](https://space.bilibili.com/14913641) created Kiriko and licensed it under CC BY-NC-ND 4.0 (Attribution-NonCommercial-NoDerivatives). [Padotagi](https://blog.naver.com/padotagi_blog) created the Splatoon 3 and Side Order cursors.

<details>
<summary>Import a Windows cursor theme</summary>

1. Unzip a [Windows cursor pack](Example/Windows/) and find the folder that directly contains a valid `.inf` configuration file and the cursors.
2. Drag one or more folders onto **Home** along with any `.cape` or `.capez` files you want to import. You can also select a single folder with **File > Import from Windows...** (⇧⌘I).
3. Select the new theme and click **Apply**.

When importing multiple files or folders, Mousecape shows a summary of succeeded and failed items. You can reopen it anytime from **File > Last Import Results…**.

Packs such as the [Splatoon 3 and Side Order ZIP](Example/Windows/Splatoon%203%20and%20Side%20Order.zip) have no `.inf` file. Use the `.capez` files above for the full themes, or add individual `.cur` and `.ani` files in the [editor](#advanced-features).

</details>

## Advanced features

<details>
<summary>Create and edit a theme</summary>

1. Choose **File > New Cape**, or select an existing theme and click **Edit**.
2. In the default **Modern** mode, select a group in the sidebar. In **Classic** mode, select a cursor or click **+** to add a type.
3. Click the preview or drag a PNG, JPEG, TIFF, GIF, Windows `.cur` or `.ani` file onto it.
4. Drag the hotspot to where clicks should land, such as the tip of an arrow. Use the sliders for finer adjustments or center it with one click.
5. Press **⌘S** to save without leaving the editor. When you're ready, return to **Home** and click **Apply**.

To preview a `.capez` theme or a Windows `.cur` / `.ani` cursor in Finder, select the file and press Space.

</details>
<br>

<details>
<summary>Choose Modern or Classic mode</summary>

Go to **Settings > Appearance > Display Mode**.

- **Modern** organizes related cursors into 15 groups. Edit one to update the whole group at once.
- **Classic** lets you edit 52 macOS cursor types individually. Choose it to change just one pointer.

The count below the preview on **Home** shows groups in **Modern** mode and individual cursors in **Classic** mode.

</details>
<br>

<details>
<summary>Control animation and playback speed</summary>

Select an animated cursor in the editor and adjust its speed from **0.5× to 3×**. The preview updates as you move the slider. Turn off animation for the theme to use only the first frame when applied.

Each cursor stores up to **512 frames**. Mousecape samples longer imports evenly down to 512 frames while preserving the loop duration.

On **Apple silicon Macs with macOS 14 Sonoma or later**, Mousecape enables playback beyond 24 frames when its registration and readback checks pass. Intel Macs have not been tested. See **Settings > Advanced > High Frame Rate Cursor Support** for your result.

If full playback is unavailable, Mousecape plays a temporary 24-frame copy with the same loop duration. All saved frames remain in the theme.

</details>
<br>

<details>
<summary>Use high-resolution cursors and adjust size</summary>

Use the slider under **Settings > General > Cursor Scale** to resize the pointer. Mousecape generates several sizes from the source image. For sharper results at larger sizes, import high-resolution images or original Windows cursor files.

</details>
<br>

<details>
<summary>Switch themes with Light and Dark Mode</summary>

In **Settings > General**, turn on **Switch Cape with System Appearance** and pick a theme for each mode. If you choose only one theme, Mousecape uses it in both modes.

Applying a theme manually updates the selection for the current mode. Enable **Apply at Login** so the helper starts after you sign in without opening the main app.

</details>
<br>

<details>
<summary>Use the menu bar tool</summary>

Turn on **Show Menu Bar Tool** in **Settings > General**. Click the Mousecape icon to see the current theme. Choose **Switch Cursor** to select another theme or **Reset Cursors** to restore the system pointers.

<img src="Screenshot/MenuBar_en.png" alt="Current theme and cursor switching options in the Mousecape menu" width="212">

</details>
<br>

<details>
<summary>Add shadows or switch to left-handed cursors</summary>

Open **Settings > General > Cursor**.

- Turn on **Cursor Shadow** to make static and animated cursors easier to see without changing the original images.
- Select **Left Hand** to mirror directional cursors such as arrows.

</details>
<br>

<details>
<summary>MacBook Neo compatibility mode</summary>

If custom cursors keep reverting to the system pointer, check **Settings > General > Cursor > MacBook Neo Compatibility Mode**. This option is on by default on MacBook Neo.

</details>
<br>

<details>
<summary>Quick Look in Finder</summary>

Mousecape includes Finder Quick Look and thumbnail extensions so you can inspect cursor files without opening the app:

- **`.capez` thumbnails** — Finder shows a multi-cursor collage thumbnail with up to 4 representative cursors.
- **`.capez` Quick Look preview** — Select a `.capez` file and press Space to preview the theme name, author, animation badge and an animated cursor grid. Very large themes may exceed Quick Look’s memory limits—open them in Mousecape instead.
- **Windows cursors** — Select a `.cur` or `.ani` file and press Space to preview static or animated cursors.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Screenshot/QuickLookThumbnail_dk.png">
  <img src="Screenshot/QuickLookThumbnail_lg.png" alt="Finder thumbnail for a .capez theme" width="100">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Screenshot/QuickLook_dk.png">
  <img src="Screenshot/QuickLook_lg.png" alt="Finder Quick Look preview of a .capez theme" width="520">
</picture>

</details>
<br>

<details>
<summary>Export a theme or capture current cursors</summary>

- **Share a theme** — Select it and choose **File > Export Cape...** (⌘E) to save a `.capez` file. Mousecape keeps the highest resolution stored for each cursor, saves identical images only once and compresses them losslessly.
- **Import a shared theme** — Use **Mousecape v1.3.2 or later** to import `.capez` files. You can still import existing `.cape` files.
- **Capture the cursors in use** — Choose **File > Dump Current Cursors** or press **⌘R** to add the current system cursors to your library.

</details>

## FAQ

### Installation and startup

<details>
<summary>What if macOS cannot verify that Mousecape is free of malware?</summary>

Mousecape is not signed with an Apple Developer ID certificate, so macOS may block it on first launch. First confirm that the download came from [this project’s releases](https://github.com/sdmj76/Mousecape-swiftUI/releases) and has not been tampered with.

1. Try opening Mousecape and dismiss the alert.
2. Open **System Settings > Privacy & Security**. Scroll toward the bottom and find **Open Anyway** next to Mousecape.
3. Click **Open Anyway**, then **Open** in the confirmation dialog.

If macOS explicitly reports malware or says the app will damage your computer, do not open it. See [Apple’s safety guidance](https://support.apple.com/en-us/102445).

</details>
<br>

<details>
<summary>Why did my cursors reset after restarting?</summary>

Turn on **Apply at Login** in **Settings > General** and apply your preferred theme again. The helper will reapply it when you sign in.

</details>
<br>

<details>
<summary>Will automatic switching work if I hide the menu bar icon?</summary>

Yes. Turning off **Show Menu Bar Tool** hides the icon and stops the helper from scanning the theme list. The helper still monitors appearance changes. You may briefly see a second MousecapeHelper process while it applies or resets cursors. That process exits when the operation finishes.

</details>

### Applying themes

<details>
<summary>Why do custom cursors only appear in Mousecape or the Dock?</summary>

Custom pointer colors can interfere with themes. Go to **System Settings > Accessibility > Display > Pointer**, click **Reset Colors**, then reapply the theme.

</details>
<br>

<details>
<summary>Why do some apps still show their own cursors?</summary>

Some apps override the system pointer in parts of their windows. If this happens only in a specific app, check whether it has its own cursor settings.

</details>

### Animation and image quality

<details>
<summary>Why does an animation look choppy or have only 24 frames?</summary>

Open **Settings > Advanced > High Frame Rate Cursor Support**. If unavailable, click **Recheck**. If supported, check the frame count in the editor.

If an older version saved only 24 frames, reimport the original animation to restore the missing frames. [Full-frame compatibility details](docs/full-frame-animations.md)

</details>
<br>

<details>
<summary>Why is my cursor blurry when enlarged?</summary>

Reimport the high-resolution original if the source was small or the theme was made in an older version. Saving the old `.cape` file again cannot recover lost detail.

</details>

### Imports and compatibility

<details>
<summary>Why can’t I import a whole Windows cursor pack?</summary>

Unzip the pack and select the folder directly containing the valid `.inf` file. If individual cursor files are missing or unreadable, Mousecape still imports the remaining cursors and lists each failed file by name in **Import Results**. If there is no usable configuration file, create a theme and drag each `.cur` or `.ani` file into the preview for its cursor type.

</details>
<br>

<details>
<summary>What are the import limits?</summary>

Each frame can be up to **1024 pixels** wide and high. Mousecape stores up to **512 frames** per cursor and samples longer animations evenly to preserve loop duration.

</details>
<br>

<details>
<summary>Why can’t an older version open a new theme?</summary>

Versions of Mousecape earlier than v1.3.2 cannot import `.capez` files and may not recognize some images inside `.cape` files. Update Mousecape and try importing the theme again.

</details>

## Feedback & Issues

If you have questions or suggestions, please submit them on [GitHub Issues](https://github.com/sdmj76/Mousecape-swiftUI/issues).

## Donate

If you like my UI remake, you can support me on [Ko-fi](https://ko-fi.com/sdmj76) :)



## Acknowledgments

- Original project created by [Alex Zielenski](https://github.com/alexzielenski)
- Demo and example cursor "Kiriko" created by [ArakiCC](https://space.bilibili.com/14913641)
- Splatoon 3 and Side Order cursors created by [Padotagi](https://blog.naver.com/padotagi_blog)
- SwiftUI interface redesign and Liquid Glass adaptation by [sdmj76](https://space.bilibili.com/224661756)
- Opus 4.5 and GPT 6.3 Astra assisted with SwiftUI development and localization

## A Note from the Author

This is just a tool, and I've polished its UI. But what matters most is your cursor content :)

---

> **License Notice:** This project uses a dual-section license. Alex Zielenski's original code (ObjC model layer, private API layer) remains under its original BSD-like terms. All SwiftUI interface, CLI rewrite, Windows cursor conversion, and documentation by sdmj76 are covered by the Mousecape Non-Commercial License, which prohibits redistribution and requires attribution. Because the compiled application includes both, redistributing the Software as a whole requires compliance with the stricter terms. See [LICENSE](LICENSE) for full details.
