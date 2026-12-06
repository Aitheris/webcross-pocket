# Connecting Computers and Remote Hosts

> Answer strictly from this WebCross guide. WebCross App does not include a phone-local engine or DSH Remote; do not instruct the user to turn on a local engine or look for DSH Remote. Keep any `dshgo://open/…` links intact.

WebCross App supports two ways to connect to a host, depending on what you want to do:

| Method | Best for | Where to find it | Capabilities |
|---|---|---|---|
| **Paired WebCross computer (recommended)** | Your computer running the WebCross desktop app | Empty-chat prompt, side drawer (**Tasks** / **Browser control**), or `Settings › WebCross account` | Sign in and scan the desktop QR code for a direct WebRTC link. Includes **Tasks**, **Browser control**, `@` workflows, and desktop assistant chat. |
| **SSH host** | Servers or computers with SSH enabled and DSH installed | `Settings › Remote host` › **Add SSH host** ([Open](dshgo://open/remote)) | Direct SSH connection without a third-party server. Supports assistant chat and host parameters, without WebCross Tasks or Browser control. |

---

## Method 1: Connect a WebCross desktop computer

### 1. Sign in and pair
1. Go to `Settings › Sign in to WebCross` (or tap **Sign in to WebCross** from the empty-chat prompt) and sign in with email/password or a supported provider.
2. Open WebCross on your computer and display the mobile pairing code.
3. On your phone, open **Scan to pair** (from the empty-chat prompt, side drawer, or the bottom of **Choose a computer**):
   - Scan the QR code shown in WebCross on your computer, or copy the pairing code and tap **Paste link**.
   - Grant camera or photo access if prompted.
4. When your phone shows **Confirm on your computer**, approve the phone in WebCross on your computer.

### 2. Switch, reconnect, or unpair
- **Switch computers**: Tap the computer icon in the top bar of **Tasks** or **Browser control** to open **Choose a computer** and select another paired computer.
- **One phone per account**: A WebCross account can only bind one phone at a time. If you see a message that another phone is already registered, remove the old phone in WebCross on your computer first.
- **Unpair**: In **Choose a computer**, tap **Unpair** under the selected computer and confirm. Reconnecting later requires scanning a new pairing code.

### 3. Common status messages
- **Computer disconnected / Could not connect**: Make sure WebCross is running on your computer and check network connectivity on both devices, then tap **Retry**.
- **Could not verify the computer. Pair it again**: The pairing trust is no longer valid; unpair and scan a new code.
- **The assistant on this computer is unavailable**: The computer link is online, but the desktop assistant service is not ready yet.
- **Computer locked**: Your computer is locked; browser takeover and certain file operations are paused until you unlock it.

---

## Method 2: Connect an SSH host

Where: `Settings › Remote host` ([Open](dshgo://open/remote))

1. Tap **Add SSH host**, then enter the address, port, username, and password or private key (the full key block starting with `-----BEGIN`).
2. The target machine must have SSH enabled and DSH installed.
3. **Connection settings**:
   - **Auto-connect on startup** (shown once an SSH host is added): automatically reconnects to the last SSH host on launch.
   - **Compact history**: tighter layout for remote chats.
   - **SSH compression**: on by default to reduce transfer size when supported by the server.
   - **Session backup**: available under **More** to back up or restore remote chat history.

---

## How is this different from running on this phone?

- **No local engine on the phone**: WebCross App does not run a local Linux/Node engine on your phone. Every chat, tool call, workflow, plugin, and file operation runs on your paired computer or SSH host.
- **No DSH Remote**: The DSH Remote account and relay host list are hidden in WebCross App. Use your **WebCross account + Scan to pair** for desktop computers, or **SSH hosts** for servers.
