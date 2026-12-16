# Connect to a computer or remote host

Connect to a WebCross computer to view tasks, control browser tabs, chat with the desktop assistant or invoke workflows with `@`. Add an SSH host to chat or work with files on a server running DSH.

## Connect to a WebCross computer

1. Sign in to WebCross on your computer and turn on **Allow mobile access** in the mobile access settings.
2. On your phone, open **Settings › Sign in to WebCross**. Use the same email address and password.
3. Open **Tasks** or **Browser control** from the sidebar. Tap the computer icon at the top right, then select your computer under **Choose a computer**. Wait for **Connected**.

## Switch computers or take over a connection

To switch computers, open **Choose a computer** again. If your computer is missing, check the account on both devices and the access setting on your computer, then tap **Refresh computers**.

Each computer accepts one mobile connection at a time. If another device is connected, choose **Take over** and confirm to disconnect it. Tasks keep running on the computer.

If you reach the mobile device limit when signing in, choose a device to sign out. Confirming signs that device out and disconnects it from its computer.

## Troubleshooting

- **Computer disconnected**: Check that WebCross is running on your computer and both devices are online, then retry.
- **Could not verify computer identity**: Check the selected computer, account and mobile access setting before trying again.
- **The assistant on this computer is unavailable**: Check whether you can chat with the assistant on the computer and try again later.
- **Computer locked**: Unlock the computer before controlling a page or accessing files.

## Connect to an SSH host

1. Enable SSH and install DSH on the target computer or server.
2. On your phone, open **Settings › [Remote host](dshgo://open/remote)** and tap **Add SSH host**.
3. Enter the host address, port and username. Sign in with a password or paste the entire private key, including the header and footer.

After adding a host, you can adjust auto-connect on startup, compact history and SSH compression. Open **More** to back up or restore remote chats.
