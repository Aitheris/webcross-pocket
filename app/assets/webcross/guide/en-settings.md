# WebCross Settings and Permissions

Tap the gear button at the bottom of the chat list to open **Settings** ([Open](dshgo://open/settings)), or press and hold the gear button to jump straight into **Search settings**.

---

## Account and host overview

1. Sign in to WebCross on your computer and turn on **Allow mobile access** in the mobile access settings.
2. On your phone, open **Settings › Sign in to WebCross**. Use the same email address and password.
3. Open **Tasks** or **Browser control** from the sidebar. Tap the computer icon at the top right, then select your computer under **Choose a computer**. Wait for **Connected**.

To switch computers, open **Choose a computer** again. If your computer is missing, check the account on both devices and the access setting on your computer, then tap **Refresh computers**.

Each computer accepts one mobile connection at a time. If another device is connected, choose **Take over** and confirm to disconnect it. Tasks keep running on the computer.

- **Active host card**: Shows your currently connected computer or SSH host and its connection status.
- **Hosts section**:
  - **Remote host** ([Open](dshgo://open/remote)): manage your **WebCross account** and **SSH hosts**.
  - **Engine parameters** ([Open](dshgo://open/engine-settings)): view subagent, agent loop, and command execution settings on the connected host. If the host allows writes, you can edit these settings or restore their inherited values. Hosts that support plugin management also show plugin settings.

---

## AI and permissions

- **Models**: Change WebCross model settings on your computer. For SSH hosts, available options depend on the host.
- **Permissions** ([Open](dshgo://open/permission)): Decide whether AI must ask before running commands or editing files:
  - **Current chat** (shown when a chat is open): overrides the preset for that conversation only.
  - **New chat default**: choose **Read-only**, **Workspace write**, or **Full access**. Selecting **Full access** triggers **Turn on Full access?** — once enabled, AI runs commands and edits files in new chats without asking each time.
  - Check the connected computer or SSH host before granting access. Commands and file changes apply to that device.
- **Personal preferences**: Set custom instructions for AI when supported by the connected host.

---

## Capabilities

- **Web search**: With a connected computer, ask the assistant to search in the browser and follow its progress in Browser Control. With an SSH host, the page shows that host's search settings.
- **Image & video**: Configure media generation providers and API keys on the active host.
- **Plugins** ([Open](dshgo://open/plugins)): View and toggle plugins on the active host (available actions depend on your connected computer or SSH host).

---

## Appearance and general

- **Appearance** ([Open](dshgo://open/appearance)): Configure light/dark theme, accent colors (including the default WebCross orange palette), app icon, launch screen, wallpaper, and pets, alongside **Chat text size** and **Collapse steps when done** on the Settings hub.
- **General**: Includes **Interface**, **Language** (Follow system / 简体中文 / English), **Notifications**, **Voice**, **Performance**, **Background** keep-alive guidance, **System permissions** ([Open](dshgo://open/system-permissions)), and **Privacy**.

---

## Help and about

- **Help**: After connecting to a computer or SSH host, tap here to start a chat and ask a question.
- **Diagnostics** ([Open](dshgo://open/diagnostics)): Inspect environment details or export diagnostic logs.
- **About WebCross** ([Open](dshgo://open/about)): View the installed version, official website and open-source licenses.
