# WebCross Pocket 构建

## iOS 真机调试

在 Xcode 的账户设置中登录 Apple 账户。将 `app/tool/webcross/config/ios_signing.example.json` 复制为同目录的 `ios_signing.local.json`，填写 Apple Team ID。签名配置仅保存在本地。

在仓库根目录运行 `./app/tool/webcross/dev/prepare-ios.sh`，在 Xcode 中选择 iPhone 后运行 `Runner`。只准备工程时可追加 `--prepare-only`。重新准备前请先结束正在运行的调试会话。

## 开发运行

在 Android Studio 中打开 `app`，选择 **dev** 或 **Pocket iOS Debug** 运行。**dev** 需要先启动本地账号服务，**prod** 使用生产服务配置。需要调试断点时，使用 **Flutter Attach**。

也可从仓库根目录运行 `./app/tool/webcross/dev/run-pocket.sh dev`，用 `-d` 指定设备。若本地服务使用指定网卡或端口，可设置 `WEBCROSS_DEV_LAN_IP` 或 `WEBCROSS_DEV_ACCOUNT_PORT`。

## 发布构建

构建前确认 `app/tool/webcross/config/config_prod.json` 使用目标区域的生产服务地址，并准备对应平台的签名材料。构建 iOS 时，在本地签名配置中填写目标团队的 Apple Team ID，并在 Xcode 中登录该团队的账户。

在仓库根目录运行 `./app/tool/webcross/build/build-pocket.sh`。按上下方向键选择安卓、iOS 或全部，按回车确认。确认前可按 `Ctrl+C` 退出。

| 平台 | 导出路径（相对于仓库根目录） |
| --- | --- |
| 安卓 | `app/out/WebCross Pocket.apk` |
| iOS | `app/out/WebCross Pocket.app` |

同一平台再次构建成功后会覆盖上一次导出的产物。发布时请将产物和 `app/out/symbols/` 中对应的 Dart 符号文件一起归档。iOS 分发包通过 Xcode 签名归档并导出。

### 其他构建入口

- 安卓并行测试包运行 `python3 app/tool/webcross/build/with-app-id.py -- bash tooling/build-apk.sh --side --no-companion --no-star -- --dart-define-from-file=tool/webcross/config/config_prod.json`。
- 鸿蒙发布包运行 `python3 app/tool/webcross/build/with-app-id.py -- bash tooling/ohos/build-hap.sh --release --distribution store`。
- 只准备临时工程运行 `python3 app/tool/webcross/build/with-app-id.py`。
