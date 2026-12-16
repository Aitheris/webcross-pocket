# WebCross App User Guide

## Connect your computer

1. Sign in to WebCross on your computer and turn on **Allow mobile access** in the mobile access settings.
2. On your phone, open **Settings › Sign in to WebCross**. Use the same email address and password.
3. Open **Tasks** or **Browser control** from the sidebar. Tap the computer icon at the top right, then select your computer under **Choose a computer**. Wait for **Connected**.

## Core features

### 1. Tasks (desktop activity and outputs)

Open **Tasks** from the top of the side drawer (or the navigation rail on wide screens). Filter by **All / Needs attention / In progress / Finished**:

- **Needs attention**: Any paused browser page or pending assistant action on your computer appears at the top under **Needs attention**. Tap an item to jump straight to that page or chat.
- **Task details**: View task status (**Queued**, **Running**, **Paused**, **Completed**, **Failed**, **Cancelled**, etc.), objective, **Execution history**, **Result** summary, and **Files** (artifacts).
- **Linked navigation**: When a task is linked to a browser page or chat, the detail screen offers **Open page** and **Open chat**. Task files can be previewed or downloaded on your phone (files that are missing or too large show a clear notice).

### 2. Browser control (live view and takeover)

Open **Browser control** from the top of the side drawer. The header shows the selected computer name and connection state (**Connected**, **Connecting**, **Computer disconnected**, or **Computer locked**):

- **Browsers and tabs**: Use **Search browsers or tabs** or filter by **All / Open / Stopped**. Expand a browser to browse its tabs, or **Start browser** / **Close browser** when allowed (closing interrupts current browser activity).
- **Preview and tab switching**: Open a tab to see its screen (**Live**, **Low frame rate**, or **Snapshot** depending on link quality), switch to **Fullscreen**, or jump between **Previous tab** and **Next tab**.
- **Take control**: Tap **Take control** to interact directly with the desktop browser page. In fullscreen control mode, expand the control handle for **Keyboard**, **Select text**, **Paste**, and copying selected text; tap **Release control** when finished.
- **Manual pause handling**: When a page shows **This page needs your attention** (for example, manual login or verification), complete the step and tap **Mark as handled** so WebCross on your computer can continue.

### 3. Desktop assistant chat and handoff

- **Desktop chat**: Your chat list and conversations run on the connected computer's assistant. You can send text, images, and files, or jump into a session from a task or browser page via **Open chat**.
- **Workflows and workspaces**: Type `@` in the composer to search and insert desktop workflows; switch workspaces from the drawer, or open **All features** for **Automations** and **Permissions**.
- **Computer locked**: While the desktop reports **Computer locked**, browser actions, takeover controls, and certain file reads are unavailable until you unlock your computer.

### 4. Switch computers or connect to an SSH host

To switch computers, open **Choose a computer** again. If your computer is missing, check the account on both devices and the access setting on your computer, then tap **Refresh computers**.

Each computer accepts one mobile connection at a time. If another device is connected, choose **Take over** and confirm to disconnect it. Tasks keep running on the computer.

1. Enable SSH and install DSH on the target computer or server.
2. On your phone, open **Settings › [Remote host](dshgo://open/remote)** and tap **Add SSH host**.
3. Enter the host address, port and username. Sign in with a password or paste the entire private key, including the header and footer.

## Quick links

- **Settings**: [Open Settings](dshgo://open/settings)
- **WebCross account & Remote hosts**: `Settings › Sign in to WebCross` (or `WebCross account`), `Settings › Remote host` ([Open](dshgo://open/remote))
- **Permissions**: `Settings › Permissions` ([Open](dshgo://open/permission))
- **Plugins**: `Settings › Plugins` ([Open](dshgo://open/plugins))
- **Appearance, Diagnostics & About**: `Settings › Appearance` ([Open](dshgo://open/appearance)), `Settings › Diagnostics` ([Open](dshgo://open/diagnostics)), `Settings › About WebCross` ([Open](dshgo://open/about))
