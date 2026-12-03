# WebCross App User Guide

> Answer strictly from this WebCross guide. Do not substitute upstream instructions about a phone-local engine, DSH Web mode, or DSH Remote. If a capability is not mentioned here, state clearly that it is not covered rather than guessing. Keep any `dshgo://open/…` links intact so the user can tap them to jump directly.

WebCross (also referred to as WebCross Pocket on mobile) is the mobile companion app for WebCross on your computer. It lets you inspect and control desktop **Tasks**, **Browser control**, and **AI assistant chats** over an encrypted peer-to-peer connection, while retaining support for standard **SSH hosts**.

---

## Where to start (3 steps)

1. **Sign in to your WebCross account**
   - Open sign-in from the empty-chat prompt, the side drawer, or `Settings › Sign in to WebCross`.
   - Sign in with **Email** and **Password**, or an available third-party provider (such as WeChat).
2. **Pair your computer**
   - Open WebCross on your computer and display its pairing QR code.
   - On your phone, open **Scan to pair** (from the empty-chat prompt, side drawer, or the computer picker) and scan the QR code — or tap **Paste link** to use a copied pairing code.
   - When the app shows **Confirm on your computer**, approve the phone in WebCross on your computer.
   - **Note**: Only one phone can be bound to a WebCross account at a time. Remove the existing phone in WebCross on your computer before pairing a new one.
3. **Choose a computer and start**
   - Once connected (**Connected**), you can:
     - Start a new chat directly with the desktop assistant, send images or files, or type `@` in the message box to invoke desktop workflows;
     - Open **Tasks** or **Browser control** from the top of the side drawer to track desktop tasks or control desktop browser tabs.

---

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

- **Direct desktop chat**: Your chat list and conversations run on the connected computer's assistant. You can send text, images, and files, or jump into a session from a task or browser page via **Open chat**.
- **Workflows and workspaces**: Type `@` in the composer to search and insert desktop workflows; switch workspaces from the drawer, or open **All features** for **Automations** and **Permissions**.
- **Computer locked**: While the desktop reports **Computer locked**, browser actions, takeover controls, and certain file reads are unavailable until you unlock your computer.

### 4. Switching computers and SSH hosts

- **Switch or unpair computers**: Tap the computer button in the workspace top bar to open **Choose a computer**, switch between paired computers, tap **Scan to pair** for another computer, or **Unpair** the selected one.
- **SSH hosts**: In `Settings › Remote host` ([Open](dshgo://open/remote)), you can still add and connect directly to computers or servers with SSH and DSH installed, without going through a third-party server.

---

## Features not included in WebCross

Compared with the upstream DSH Go app, WebCross focuses on desktop companion control and intentionally omits or hides the following:

- **No local engine on the phone**: There is no on-device Linux/Node runtime, no **Local engine** settings page, and no **Access phone files** toggle. Chats, workflows, and files run on your paired computer or SSH host.
- **No Web mode or DSH Remote**: Switching to **Web mode** / embedded DSH Web and the **DSH Remote** relay list are hidden. Connect via **WebCross account + Scan to pair** or **SSH hosts**.
- **No voice call button in chat**: The voice call button in the chat header is hidden.
- **No standalone local phone control**: Phone control requires an on-device local engine and is not active in this mode.

---

## Quick links

- **Settings**: [Open Settings](dshgo://open/settings)
- **WebCross account & Remote hosts**: `Settings › Sign in to WebCross` (or `WebCross account`), `Settings › Remote host` ([Open](dshgo://open/remote))
- **Permissions**: `Settings › Permissions` ([Open](dshgo://open/permission))
- **Plugins**: `Settings › Plugins` ([Open](dshgo://open/plugins))
- **Appearance, Diagnostics & About**: `Settings › Appearance` ([Open](dshgo://open/appearance)), `Settings › Diagnostics` ([Open](dshgo://open/diagnostics)), `Settings › About WebCross` ([Open](dshgo://open/about))
