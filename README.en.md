<div align="center">

<p><a href="README.md">简体中文</a> · <b>English</b></p>

<h1>WebCross Pocket</h1>

<p>
  Mobile companion client for WebCross — view and control desktop tasks, browsers, and sessions from anywhere.<br>
  Available for <b>Android · iOS · HarmonyOS</b>
</p>

<p>
  <a href="https://github.com/Aitheris/webcross-pocket/releases/latest"><img alt="Android 8+" src="https://img.shields.io/badge/Android-8%2B-FF6B35?style=flat-square&logo=android&logoColor=white&labelColor=17181D"></a>
  <a href="app/ios/README.md"><img alt="iOS 15+" src="https://img.shields.io/badge/iOS-15%2B-FF6B35?style=flat-square&logo=apple&logoColor=white&labelColor=17181D"></a>
  <a href="app/ohos/README.md"><img alt="HarmonyOS 7+" src="https://img.shields.io/badge/HarmonyOS-7%2B-FF6B35?style=flat-square&labelColor=17181D"></a>
  <a href="LICENSE"><img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-FF6B35?style=flat-square&labelColor=17181D"></a>
  <a href="https://webcrossai.cn"><img alt="Website webcrossai.cn" src="https://img.shields.io/badge/web-webcrossai.cn-FF6B35?style=flat-square&labelColor=17181D"></a>
</p>

<p>
  <a href="https://github.com/Aitheris/webcross-pocket/releases/latest"><img alt="Download from GitHub Releases" src="https://img.shields.io/badge/GitHub%20Releases-Download-FF6B35?style=for-the-badge&logo=github&logoColor=white&labelColor=17181D"></a>
  &nbsp;
  <a href="https://webcrossai.cn"><img alt="Visit webcrossai.cn" src="https://img.shields.io/badge/webcrossai.cn-Official%20Site-FF6B35?style=for-the-badge&labelColor=17181D"></a>
</p>

<p>
  <sub>Sign in to your WebCross account on desktop before pairing · <a href="#install">Install</a> · <a href="#faq">FAQ</a> · <a href="https://github.com/Aitheris/webcross-pocket/issues">Issues</a></sub>
</p>

</div>

---

## Features

Built on open-source [DSH Go](https://github.com/ccch1mneyyy/dsh-go), **WebCross Pocket** is the mobile companion for WebCross on your computer so you can follow and take over desktop work from your phone or tablet:

<table>
  <tr>
    <td width="50%" valign="top">
      <b>QR pairing &amp; multi-computer switching</b><br>
      Sign in to your WebCross account and scan the QR code on desktop (or enter a pairing link / direct address) to bind. Switch between multiple computers anytime, manage signed-in desktops, or replace your phone from settings.
    </td>
    <td width="50%" valign="top">
      <b>Live preview &amp; webpage takeover</b><br>
      List, start, and stop desktop browsers, manage tabs, and view browser activity. Direct connections stream live previews with fullscreen control (tap, type, copy, paste, shortcuts) and automatic snapshot fallback on weaker networks.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>Task tracking &amp; attention handling</b><br>
      Filter tasks by Needs attention, In progress, and Finished, inspect execution logs and output files, and resolve sign-ins, captchas, or confirmations on your phone so desktop runs can resume.
    </td>
    <td width="50%" valign="top">
      <b>Desktop assistant &amp; templates</b><br>
      Start chats from your phone, use voice dictation and speech playback, chime in mid-reply, or target a specific browser or tab. Includes official templates for research, price comparison, summaries, and data collection.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>Direct &amp; encrypted relay transport</b><br>
      Prefers a peer-to-peer or LAN direct tunnel for low-latency live previews and webpage interaction, with optional server relay fallback for chats, read-only file previews, and browser/tab management.
    </td>
    <td width="50%" valign="top">
      <b>Adaptive layouts &amp; bilingual UI</b><br>
      Landscape phones and tablets switch automatically to a persistent sidebar layout. Styled with WebCross's warm orange palette, system-following light and dark themes, English and Simplified Chinese UI, and compatible remote host support.
    </td>
  </tr>
</table>

<a id="install"></a>

## Install and pair

- **Android** (8.0 / API 26+): download the `arm64` APK from [GitHub Releases](https://github.com/ccch1mneyyy/dsh-go/releases/latest) or the [download page](https://go.chimneys.ai/download). Supports in-app updates (distributed via APK sideloading, not Google Play). The APK requires Android with `arm64-v8a` support. Devices running a 32-bit-only `armeabi-v7a` system cannot install it.
  - If the installer reports `PackageInfo is null`, check for Android 8.0 or later and `arm64-v8a` support. Compare the file size with the release APK and download it again if incomplete. If installation still fails, report the phone model, OS version, APK filename and an error screenshot. Keep the previous installation to preserve local data.
- **iOS** (15.0+): download `*-ios-unsigned.ipa` from [GitHub Releases](https://github.com/ccch1mneyyy/dsh-go/releases/latest) and sign it with your own team/certificate, or build on a Mac via [app/ios/README.md](app/ios/README.md).
- **HarmonyOS** (7.0 / API 26+): download `*-ohos-unsigned.hap` from [GitHub Releases](https://github.com/ccch1mneyyy/dsh-go/releases/latest) and sideload with a signing profile; see the [first-device guide](docs/design/harmonyos/first-device.md) and [app/ohos/README.md](app/ohos/README.md).

| Platform | Requirements | Where to get |
| --- | --- | --- |
| **Android** | Android 8.0 (API 26)+ | Download APK from [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) or [webcrossai.cn](https://webcrossai.cn) |
| **iOS** | iOS 15.0+ (iPhone / iPad) | Install from the App Store or [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) |
| **HarmonyOS** | HarmonyOS 7.0 (API 26)+ | Install from AppGallery or [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) |

### First-time pairing

1. Open and sign in to **WebCross** on your computer.
2. Open **WebCross Pocket** on your phone and sign in to the same WebCross account.
3. Tap **Scan to pair**, scan the desktop QR code, and approve on your computer.

<a id="faq"></a>

## FAQ

<details>
<summary><b>How does WebCross Pocket relate to WebCross on desktop? Is it free?</b></summary>
<br>

WebCross Pocket is the mobile companion client for WebCross on your computer, letting you monitor tasks, control browsers, and chat with your desktop assistant on the go. It **does not run local models or a browser runtime on your phone**. The app source code is open source and free; relay or cloud capabilities depend on your WebCross account plan.

</details>

<details>
<summary><b>Which mobile platforms are supported? How much storage does it need?</b></summary>
<br>

- **Android:** Android 8.0 (API 26) or later.
- **iOS:** iOS 15.0 or later (iPhone and iPad).
- **HarmonyOS:** HarmonyOS 7.0 (API 26) or later.

Because browsers and assistants run on your desktop computer, the mobile app does not need to download a large local runtime.

</details>

<details>
<summary><b>What is the difference between direct connection and server relay?</b></summary>
<br>

- **Direct connection (LAN / peer-to-peer):** establishes an encrypted direct tunnel between your phone and computer, supporting all features including **live previews** and **interactive page control**.
- **Server relay:** when direct peer connections cannot be established across networks, relay supports **assistant chats, read-only file previews, and managing browsers and tabs**; live previews and direct page interaction require a direct connection.

</details>

<details>
<summary><b>What if I cannot connect to my computer, or it says the computer is locked?</b></summary>
<br>

- Make sure your computer is awake, online, and WebCross desktop is running and unlocked. If you see "Computer locked", unlock your desktop and retry.
- If LAN discovery cannot find your computer during pairing, choose **direct pairing by address** on your computer, scan again, and ensure local network permission is granted on your phone.
- If connection still fails, verify desktop status, generate a fresh pairing code, or switch to server relay if enabled on your account.

</details>

<details>
<summary><b>Can I pair multiple computers or switch phones?</b></summary>
<br>

Yes. You can pair multiple computers and switch targets anytime from the computer picker. One account registers one active phone at a time; when switching phones, choose **Replace phone** in account settings or during sign-in to sign out the old phone and pair the new one—local files and browser data on your computers remain untouched.

</details>

<details>
<summary><b>What data does the app send? How do I turn off usage statistics?</b></summary>
<br>

**Share usage statistics is off by default.** When enabled, it sends only daily app and OS versions, a random statistics ID rotated roughly every 90 days, and aggregate feature counts to improve pairing, connections, and browser controls—never account details, chats, or URLs. Turning it off immediately deletes the local queue and statistics ID. See the [Privacy Policy](https://webcrossai.cn/en/privacy).

</details>

<details>
<summary><b>Is it open source? How does it relate to DSH Go?</b></summary>
<br>

WebCross Pocket is built on open-source [DSH Go](https://github.com/ccch1mneyyy/dsh-go), with its core source licensed under [AGPL-3.0](LICENSE). Brand names, logos, and select assets are governed separately; see [ASSETS.md](ASSETS.md) and [License and acknowledgments](#license-and-acknowledgments).

</details>

## Build from source

Run from the repository root (requires a configured Flutter toolchain; see [CONTRIBUTING.en.md](CONTRIBUTING.en.md) and [app/tool/webcross/README.md](app/tool/webcross/README.md) for platform prerequisites):

```bash
# Run development build (use -d to target a specific device)
./app/tool/webcross/dev/run-pocket.sh dev

# Prepare Xcode project for iOS device debugging (after creating app/tool/webcross/config/ios_signing.local.json)
./app/tool/webcross/dev/prepare-ios.sh

# Interactive build for Android APK or iOS IPA (outputs to app/out/)
./app/tool/webcross/build/build-pocket.sh

# Build HarmonyOS HAP release package
python3 app/tool/webcross/build/with-app-id.py -- bash tooling/ohos/build-hap.sh --release --distribution store
```

Run tests and checks:

```bash
python3 -m unittest app/tool/webcross/tests/test_*.py
python3 app/tool/webcross/build/with-app-id.py -- bash -ec 'cd app && flutter test tool/webcross/tests/packaged_links_test.dart'
```

## Repository layout

| Path | Contents |
| --- | --- |
| `app/lib/webcross/` | WebCross Pocket UI and logic (account, QR pairing, desktop link, tasks, browser control, templates, theme) |
| `app/lib/` | Shared Flutter chat shell, settings, adaptive layout, and localization resources (`app/lib/l10n/`) |
| `app/android/`, `app/ios/`, `app/ohos/` | Native host projects for Android (Kotlin), iOS (Swift), and HarmonyOS (ArkTS) |
| `app/tool/webcross/` | Pocket-specific dev runners, release packaging scripts, brand assets, and build configs |
| `packages/` | Underlying client and remote transport packages |
| `docs/`, `tooling/` | Architecture notes, build/gate scripts, and documentation assets |

## Privacy and risks

- **Remote actions have real effects:** starting or closing desktop browsers, closing tabs, controlling webpages, and prompting your assistant all execute on your computer. Keep pairing QR codes, pairing links, and account credentials private.
- **AI is fallible:** assistant responses and page actions may be wrong or misled by webpage content. Review previews and confirm manually before financial, account, or irreversible actions.
- **Account deletion & local data:** deleting your account from mobile clears cloud pairings and signs out all devices, while local files and browser data on your computers remain.
- **No warranty:** provided "as is" under [AGPL-3.0](LICENSE) without express or implied warranties.

## Contribute

Bug reports and feature suggestions are welcome in [Issues](https://github.com/Aitheris/webcross-pocket/issues). Please read [CONTRIBUTING.en.md](CONTRIBUTING.en.md) for external PR policy, coding guidelines, and validation commands; report security vulnerabilities privately via [SECURITY.en.md](SECURITY.en.md).

## License and acknowledgments

- **Code license:** licensed under [AGPL-3.0](LICENSE); third-party components are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Brand and assets:** the WebCross name, logo, and select assets are governed separately (see [ASSETS.md](ASSETS.md)); modified distributions should use their own brand name and icons.
- **Acknowledgments:** built on [DSH Go](https://github.com/ccch1mneyyy/dsh-go) by [ccch1mneyyy](https://github.com/ccch1mneyyy), alongside the compatible remote transport ecosystem and open-source community components.

<br>

<p align="center"><sub>WebCross Pocket · <a href="https://webcrossai.cn">webcrossai.cn</a></sub></p>
