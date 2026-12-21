<p align="center">
  <img src="Previews/icon.png" width="96" alt="QuickPaste app icon">
</p>
<h1 align="center">QuickPaste · 快捷粘贴</h1>
<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong> · <a href="https://github.com/Danchuna/QuickPaste/releases/latest"><strong>Download for Mac</strong></a></p>

QuickPaste brings the idea behind Windows clipboard history (Win + V) to macOS. Press **Option + V** to find something you copied earlier and paste it at the cursor. Press **Option + W** to save replies, addresses, or email signatures for later.

<p align="center">
  <img src="Previews/panel.png" width="47%" alt="QuickPaste clipboard history in light mode">
  <img src="Previews/panel-dark.png" width="47%" alt="QuickPaste clipboard history in dark mode">
</p>

## Install and enable direct paste

QuickPaste requires **macOS 13 or later**. The app interface is in Simplified Chinese. This guide includes the labels you will see on screen.

Open the [latest release](https://github.com/Danchuna/QuickPaste/releases/latest). Under **Assets**, download the file ending in `macOS-universal.zip` and unzip it. The same download works on Apple silicon and Intel Macs.

> The current build is ad hoc signed and has not been notarized by Apple. If macOS blocks it, verify the source and review [Apple’s guidance](https://support.apple.com/en-us/102445) or build from source below.

<details>
<summary>Optional · Build from source</summary>

Build the app on your Mac from source. You don't need a developer certificate. If you haven't installed the Xcode Command Line Tools, run `xcode-select --install` in Terminal and wait for installation to finish. Then run these commands.

```sh
git clone https://github.com/Danchuna/QuickPaste.git
cd QuickPaste
./build.sh --local
open -R "dist/local/快捷粘贴.app"
```

</details>

1. Move **快捷粘贴.app** to Applications and open it. If you're upgrading, quit the previous version with **Command + Q** first.
2. QuickPaste checks Accessibility access at launch. When you see the [permission prompt](Previews/permission.png), click **打开系统设置…** (Open System Settings). Under **System Settings → Privacy & Security → Accessibility**, turn on **快捷粘贴**.
3. Return to **设置** (Settings) and look for the green [已授权](Previews/settings-granted.png) (Authorized) indicator. If you choose **稍后** (Later), history and search still work. Selecting an item copies it. Press **Command + V** in the destination field to paste it.

## Try Option + V

Copy a web address, then copy a sentence. To send the earlier link to a friend, follow these steps.

1. Click in the message field, press **Option + V**, and release the keys. A frosted panel opens near the cursor. When the app can't locate the cursor, it uses the input field or mouse position.
2. Click the link, or type part of the domain and use **↑ ↓** and **Return** to paste it. The selected item stays on the system clipboard.
3. Press **Tab** to switch between **剪贴历史** (History) and **我的文本** (My Texts). **Esc** clears the search first, then closes the panel.

Closing the main window leaves QuickPaste running in the menu bar. Press **Option + W** to bring it back or **Command + Q** to quit.

## Save a reusable reply

Press **Command + N** in the [main window](Previews/home.png). Name the text “Receipt confirmation” and enter “Thanks, I received the files. I'll get back to you this afternoon.” Press **Command + S** to save. Next time you need it, press **Option + V** in a text field, switch to **我的文本**, and search for “Receipt confirmation”. Selecting the result pastes the body of the reply.

- **Keep a history item.** Open **剪贴历史**, click **…** beside a text or link, choose **保存为常用文本…**, give it a name, and save.
- **Export to the Desktop.** In the [editor](Previews/editor.png), click **另存为 .txt** or press **Shift + Command + S**. QuickPaste adds the extension and writes a UTF-8 file named `Receipt confirmation.txt`. If that name is taken, the next file becomes `Receipt confirmation (2).txt`. Allow Desktop access if macOS asks.
- **Edit a saved text.** Click an entry in [我的文本](Previews/library.png). Saving a text in the app and exporting a file are separate actions. Clearing history leaves both intact.

## Manage history

Press **Option + W** and open [剪贴历史](Previews/history.png). Search with **Command + F** or filter by text, link, image, or file. Clicking an entry here copies it. To paste directly, use **Option + V** in the destination app.

| Task | What to do |
| --- | --- |
| Set a limit | Press **Command + ,** for [设置](Previews/settings.png). Enter **1–1,000** under **历史记录上限** and click **应用** (Apply). The default is **50**. The oldest entries expire first |
| Pause or resume | Click the status at the bottom of the sidebar, or choose **暂停记录** or **继续记录** from the menu bar icon |
| Delete entries | Choose **… → 删除记录** beside one item or **清空历史** to clear the entire history |
| Adjust appearance | Under **设置 → 外观**, choose system, light, or dark. With Reduce Transparency enabled in macOS, the panel has a solid background |

## Troubleshooting

**Why does QuickPaste still say it needs access after I enabled it?**

Go to **设置 → 快捷粘贴** and click **重新检测** (Check Again). If you moved or rebuilt the app, click **在访达中显示当前应用** (Show Current App in Finder) and make sure the same copy is enabled in System Settings. If needed, click **重新申请…** (Request Again), confirm, and enable QuickPaste in Accessibility again. This resets only QuickPaste's Accessibility entry and keeps your history.

**Why did my selection only copy the item?**

If the [panel shows 复制](Previews/panel-fallback.png) (Copy), press **Command + V** in the destination field. This also helps if the focus changed or the target app limits automatic pasting. If the shortcut itself doesn't respond, check for another app using it, resolve the conflict, and restart QuickPaste.

**Can I recover something copied before launch?**

QuickPaste checks for clipboard changes about every 0.2 seconds while running and unpaused. Copying or cutting creates entries. Pasting the same item repeatedly doesn't. Items copied before launch, during a pause, or in rapid succession may be unavailable. Rich text is pasted as plain text. File entries store paths, so you may need to copy the originals again if they move.

## Privacy and storage

History, saved texts, and settings stay in `~/Library/Application Support/QingTie/Library.sqlite3`. The original directory name preserves compatibility with earlier versions. The database has no additional encryption. QuickPaste has no upload or cloud sync service.

QuickPaste skips items marked concealed, temporary, or automatically generated. Some apps don't mark sensitive text. Pause recording before copying passwords or access tokens. All screenshots in this guide use sample data.

<details>
<summary>Development and tests</summary>

QuickPaste uses SwiftUI, AppKit, and SQLite with no third-party dependencies. The build targets your Mac's current processor architecture.

| Command | Purpose |
| --- | --- |
| `./build.sh --local` | Build the full app with an ad hoc signature. Rebuilding may require granting access again |
| `./build.sh` | Sign with the only Apple Development identity on your Mac or the identity specified by `CODE_SIGN_IDENTITY`. Output goes to `dist/快捷粘贴.app` |
| `./build.sh --preview` | Use an isolated clipboard, temporary library, and temporary export directory |
| `./test.sh --board` | Check storage, exports, panel placement, and an isolated test clipboard |
| `./test-views.sh` | Check simulated permissions, search, and panel interactions. Render screenshots to `.build/` |
| `./test.sh --shortcuts` | Register and release both global shortcuts. Quit QuickPaste first |

</details>

## License

[MIT](LICENSE) · Copyright © 2026 Danchuna
