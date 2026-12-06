# WebCross Settings and Permissions

> Answer strictly from this WebCross guide. Do not refer to hidden upstream items such as Local engine, Access phone files, Web mode, or DSH Go self-updater/APK export. Keep any `dshgo://open/…` links intact.

Tap the gear button at the bottom of the chat list to open **Settings** ([Open](dshgo://open/settings)), or press and hold the gear button to jump straight into **Search settings**.

---

## Account and host overview

- **WebCross account**: Near the top of Settings, tap **Sign in to WebCross** (or **WebCross account** when signed in) to sign in and manage your connection to WebCross on your computer.
- **Active host card**: Shows your currently connected computer or SSH host and its connection status.
- **Hosts section**:
  - **Remote host** ([Open](dshgo://open/remote)): manage your **WebCross account** and **SSH hosts**.
  - **Engine parameters** ([Open](dshgo://open/engine-settings)): view subagent, agent loop, and command execution settings on the connected host. If the host allows writes, you can edit these settings or restore their inherited values. Hosts that support plugin management also show plugin settings.

---

## AI and permissions

- **Models**: View and configure models and providers on the connected host.
- **Permissions** ([Open](dshgo://open/permission)): Decide whether AI must ask before running commands or editing files:
  - **Current chat** (shown when a chat is open): overrides the preset for that conversation only.
  - **New chat default**: choose **Read-only**, **Workspace write**, or **Full access**. Selecting **Full access** triggers **Turn on Full access?** — once enabled, AI runs commands and edits files in new chats without asking each time.
  - On a paired WebCross computer, permission presets are forwarded to the desktop session and run on your computer, not on your phone.
  - **Note**: **Access phone files** only applies to a phone-local engine and is not shown or used in WebCross App.
- **Personal preferences**: Set custom instructions for AI when supported by the connected host.

---

## Capabilities

- **Web search**: With a paired computer, ask the assistant to search in the browser and follow its progress in Browser Control. With an SSH host, the page shows that host's search settings.
- **Image & video**: Configure media generation providers and API keys on the active host.
- **Plugins** ([Open](dshgo://open/plugins)): View and toggle plugins on the active host (available actions depend on your paired computer or SSH host).
- **Phone control**: Because WebCross App disables the phone-local engine, local phone-control execution is not active in this mode.

---

## Appearance and general

- **Appearance** ([Open](dshgo://open/appearance)): Configure light/dark theme, accent colors (including the default WebCross orange palette), app icon, launch screen, wallpaper, and pets, alongside **Chat text size** and **Collapse steps when done** on the Settings hub.
- **General**: Includes **Interface** (Web mode switches are hidden), **Language** (Follow system / 简体中文 / English), **Notifications**, **Voice**, **Performance**, **Background** keep-alive guidance, **System permissions** ([Open](dshgo://open/system-permissions)), and **Privacy**.

---

## Help and about

- **Help**: Opens a new chat with your question and attaches this WebCross guide so AI can answer accurately.
- **Community** and **Diagnostics** ([Open](dshgo://open/diagnostics)): Inspect environment details or export diagnostic logs.
- **About WebCross** ([Open](dshgo://open/about)): Displays the installed **WebCross Pocket** version, official website, repository, upstream DSH Go open-source credits, and licenses (upstream DSH Go release update checks are hidden).
