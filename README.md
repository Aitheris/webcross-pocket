<div align="center">

<p><b>简体中文</b> · <a href="README.en.md">English</a></p>

<h1>WebCross Pocket</h1>

<p>
  WebCross 的移动协同客户端 — 随时随地查看与操控电脑上的任务、浏览器与会话。<br>
  支持 <b>Android · iOS · 鸿蒙（HarmonyOS）</b>
</p>

<p>
  <a href="https://github.com/Aitheris/webcross-pocket/releases/latest"><img alt="Android 8+" src="https://img.shields.io/badge/Android-8%2B-FF6B35?style=flat-square&logo=android&logoColor=white&labelColor=17181D"></a>
  <a href="app/ios/README.md"><img alt="iOS 15+" src="https://img.shields.io/badge/iOS-15%2B-FF6B35?style=flat-square&logo=apple&logoColor=white&labelColor=17181D"></a>
  <a href="app/ohos/README.md"><img alt="HarmonyOS 7+" src="https://img.shields.io/badge/HarmonyOS-7%2B-FF6B35?style=flat-square&labelColor=17181D"></a>
  <a href="LICENSE"><img alt="许可证 AGPL-3.0" src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-AGPL--3.0-FF6B35?style=flat-square&labelColor=17181D"></a>
  <a href="https://webcrossai.cn"><img alt="官网 webcrossai.cn" src="https://img.shields.io/badge/%E5%AE%98%E7%BD%91-webcrossai.cn-FF6B35?style=flat-square&labelColor=17181D"></a>
</p>

<p>
  <a href="https://github.com/Aitheris/webcross-pocket/releases/latest"><img alt="从 GitHub Releases 下载" src="https://img.shields.io/badge/GitHub%20Releases-%E4%B8%8B%E8%BD%BD%E5%AE%89%E8%A3%85%E5%8C%85-FF6B35?style=for-the-badge&logo=github&logoColor=white&labelColor=17181D"></a>
  &nbsp;
  <a href="https://webcrossai.cn"><img alt="访问官网" src="https://img.shields.io/badge/webcrossai.cn-%E8%AE%BF%E9%97%AE%E5%AE%98%E7%BD%91-FF6B35?style=for-the-badge&labelColor=17181D"></a>
</p>

<p>
  <sub>连接电脑前需先在桌面端登录 WebCross 账号 · <a href="#install">安装说明</a> · <a href="#faq">常见问题</a> · <a href="https://github.com/Aitheris/webcross-pocket/issues">问题反馈</a></sub>
</p>

</div>

---

## 核心功能

WebCross Pocket 基于开源项目 [DSH Go](https://github.com/ccch1mneyyy/dsh-go) 构建，定位为 **WebCross 桌面端的移动伴侣**，让你在手机和平板上随时跟进并接管桌面端工作：

<table>
  <tr>
    <td width="50%" valign="top">
      <b>账号互联，多机切换</b><br>
      在电脑上允许访问后，同一账号的移动设备即可连接。每台电脑同时仅允许一台移动设备连接。
    </td>
    <td width="50%" valign="top">
      <b>实时画面与网页接管</b><br>
      查看与启停电脑上的浏览器、管理标签页与操作记录。直连支持实时画面与全屏操控（点击、输入、复制粘贴及常用快捷键），弱网自动切换定时截图。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>任务进度与人工介入</b><br>
      按「待处理 / 进行中 / 已结束」追踪任务状态、执行记录与产物文件预览；网页遇到登录、验证码或确认弹窗时，在手机上点一下即可让桌面端继续执行。
    </td>
    <td width="50%" valign="top">
      <b>桌面助手对话与模板</b><br>
      支持在手机端发起对话、语音输入与朗读、回复中途插话，或从指定浏览器与标签页直接开聊；内置搜索资料、商品比价、总结网页、采集表格等官方模板。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>直连与加密中转双通道</b><br>
      优先通过局域网或点对点直连传输，保证低延迟预览与网页操控；跨网直连受限时可切换服务器中转，继续对话、只读查看产物及管理浏览器和标签页。
    </td>
    <td width="50%" valign="top">
      <b>横屏平板与双语体验</b><br>
      横屏手机与平板自动切换常驻侧栏与宽屏排版；默认采用 WebCross 暖橙配色，支持深浅主题随系统切换，以及简体中文与英文完整界面，并可按需连接兼容远程主机。
    </td>
  </tr>
</table>

<a id="install"></a>

## 安装与使用

### 下载客户端

| 平台 | 系统要求 | 获取方式 |
| --- | --- | --- |
| **Android** | Android 8.0（API 26）+ | 从 [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) 或[官网](https://webcrossai.cn)下载 APK |
| **iOS** | iOS 15.0+（iPhone / iPad） | 从 App Store 或 [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) 获取 |
| **鸿蒙 / HarmonyOS** | HarmonyOS 7.0（API 26）+ | 从应用市场或 [GitHub Releases](https://github.com/Aitheris/webcross-pocket/releases/latest) 获取 |

### 首次连接步骤

1. 登录桌面端，在 **WebCross Pocket** 中开启 **允许访问**。
2. 在手机端打开 **WebCross Pocket** 并登录同一 WebCross 账号。
3. 选择电脑。如有其他设备正在使用，确认接管即可切换。

<a id="faq"></a>

## 常见问题

<details>
<summary><b>WebCross Pocket 和 WebCross 桌面端是什么关系？收费吗？</b></summary>
<br>

WebCross Pocket 是 WebCross 桌面端的手机伴侣客户端，用于在手机上远程查看任务、操控浏览器以及与桌面助手对话，**不在手机本地运行大模型或浏览器引擎**。应用源码开源免费；部分在线中转或云端能力取决于你的 WebCross 账号服务配置。

</details>

<details>
<summary><b>支持哪些手机系统？占多少空间？</b></summary>
<br>

- **Android**：Android 8.0（API 26）及以上。
- **iOS**：iOS 15.0 及以上（支持 iPhone / iPad）。
- **鸿蒙（HarmonyOS）**：HarmonyOS 7.0（API 26）及以上。

由于桌面端与浏览器均运行在你的电脑上，手机端无需下载庞大的本地运行环境。

</details>

<details>
<summary><b>局域网直连和服务器中转有什么区别？</b></summary>
<br>

- **直连（局域网 / 点对点）**：设备与电脑之间建立加密直连通道，支持全部功能，包括**实时画面预览**与**网页内点击/键盘操控**。
- **服务器中转**：当跨网环境无法建立直连时，中转模式支持**会话对话、只读文件预览、浏览器及标签页管理**；实时画面与网页内交互仍需直连。

</details>

<details>
<summary><b>一直连不上电脑，或者提示电脑已锁定怎么办？</b></summary>
<br>

- 确保电脑已开机、联网且 WebCross 桌面端处于运行和解锁状态；若提示「电脑已锁定」，在桌面端解锁后重试即可。
- 检查两端是否登录同一账号、电脑是否已允许访问，并确认本地网络权限。
- 新连接需要联网授权。直连失败时可使用中转（需账号支持）。

</details>

<details>
<summary><b>可以连接多台电脑吗？换手机怎么办？</b></summary>
<br>

电脑和移动设备分别计算登录额度。一台移动设备每次连接一台电脑。接管会断开原有连接，保留对方登录及电脑上运行的任务。

</details>

<details>
<summary><b>会收集哪些数据？怎么关闭使用统计？</b></summary>
<br>

**分享使用统计默认关闭**。开启后仅按日发送应用与系统版本、约 90 天轮换的随机统计标识及功能使用聚合次数，用于改进连接和浏览器体验，绝不包含账号信息、对话内容或网页地址；在设置中随时关闭后，本地队列和统计标识会立即删除。详情见[隐私政策](https://webcrossai.cn/zh/privacy)。

</details>

<details>
<summary><b>开源吗？和 DSH Go 是什么关系？</b></summary>
<br>

WebCross Pocket 基于开源项目 [DSH Go](https://github.com/ccch1mneyyy/dsh-go) 构建，主体源码以 [AGPL-3.0](LICENSE) 开源发布。品牌标识与部分资源的使用限制见 [ASSETS.md](ASSETS.md) 与[授权与致谢](#授权与致谢)。

</details>

## 从源码构建

在仓库根目录执行（需已配置好 Flutter 工具链，平台环境与前置依赖见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [app/tool/webcross/README.md](app/tool/webcross/README.md)）：

```bash
# 运行开发版本（可通过 -d 指定设备）
./app/tool/webcross/dev/run-pocket.sh dev

# 准备 iOS Xcode 调试工程（需先复制并配置 app/tool/webcross/config/ios_signing.local.json）
./app/tool/webcross/dev/prepare-ios.sh

# 交互式构建 Android APK 或 iOS IPA（输出到 app/out/）
./app/tool/webcross/build/build-pocket.sh

# 构建鸿蒙 HAP 发布包
python3 app/tool/webcross/build/with-app-id.py -- bash tooling/ohos/build-hap.sh --release --distribution store
```

运行测试与检查：

```bash
python3 -m unittest app/tool/webcross/tests/test_*.py
python3 app/tool/webcross/build/with-app-id.py -- bash -ec 'cd app && flutter test tool/webcross/tests/packaged_links_test.dart'
```

## 目录

| 路径 | 内容 |
| --- | --- |
| `app/lib/webcross/` | WebCross Pocket 专属界面与逻辑（账号、账号互联、桌面连接、任务、浏览器操控、模板与主题） |
| `app/lib/` | 共享 Flutter 对话外壳、设置、自适应布局与国际化资源（`app/lib/l10n/`） |
| `app/android/`、`app/ios/`、`app/ohos/` | Android（Kotlin）、iOS（Swift）、HarmonyOS（ArkTS）三端原生宿主工程 |
| `app/tool/webcross/` | Pocket 专属调试、多端打包、图标品牌资源与配置脚本 |
| `packages/` | 基础通信与远端传输客户端包 |
| `docs/`、`tooling/` | 架构说明、构建门禁脚本与文档资源 |

## 隐私与风险提示

- **远程操作具有真实影响**：通过手机启停桌面浏览器、关闭标签页、控制页面或向助手下达任务，都会在你的电脑上真实执行；请勿向他人泄露账号凭据。
- **AI 并非万无一失**：助手的回复与网页操作可能出错，也可能受网页内容诱导；涉及资金、账号安全或重要数据时，请先查看预览再人工确认。
- **账号与本地数据**：在手机端注销账号会清除设备授权并退出所有设备，但你电脑本地的文件与浏览器数据会保留。
- **无担保声明**：本软件按「现状」依据 [AGPL-3.0](LICENSE) 提供，不作任何明示或默示担保。

## 参与贡献

欢迎在 [Issues](https://github.com/Aitheris/webcross-pocket/issues) 提交使用反馈、Bug 报告与改进建议。关于外部 Pull Request 策略、代码风格与校验命令，请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)；安全漏洞请参考 [SECURITY.md](SECURITY.md) 私密报告。

## 授权与致谢

- **开源许可**：主体源码以 [AGPL-3.0](LICENSE) 发布，第三方组件说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- **品牌与素材**：WebCross 名称、标识及部分展示素材另受授权约束（见 [ASSETS.md](ASSETS.md)），再发布修改版时请更换自有品牌名称与图标素材。
- **致谢**：本项目基于 [DSH Go](https://github.com/ccch1mneyyy/dsh-go)（原作者 [ccch1mneyyy](https://github.com/ccch1mneyyy)）开发，特此致谢；底层传输亦得益于兼容的远程连接生态与开源社区组件。

<br>

<p align="center"><sub>WebCross Pocket · <a href="https://webcrossai.cn">webcrossai.cn</a></sub></p>
