# WebCross Pocket 构建说明

在仓库根目录运行下列命令。工具链和平台依赖见 [贡献指南](../../../CONTRIBUTING.md)。

## 开发与调试

- **开发运行**。运行 `./app/tool/webcross/dev/run-pocket.sh dev`，可用 `-d` 指定设备。也可以在 Android Studio 中打开 `app` 并选择 `dev`。
- **iOS 真机调试**。在 Xcode 登录 Apple 账户，将 [签名配置示例](config/ios_signing.example.json) 复制为同目录的 `ios_signing.local.json`，填写 Apple Team ID。运行 `./app/tool/webcross/dev/prepare-ios.sh`，在 Xcode 选择真机并运行 `Runner`。签名配置仅保存在本地。

Android Studio 的 `prod` 启动配置加载国内生产配置。命令行可用 `./app/tool/webcross/dev/run-pocket.sh prod-global` 启动海外版。

## 发布构建

构建前准备对应平台的签名材料，并确认目标地区的生产配置（[国内](config/config_prod_cn.json)、[海外](config/config_prod_global.json)）。发布构建使用独立的 `.webcross-build/release/project/`，不会替换正在调试的工程。

| 平台 | 构建入口 | 产物 |
| --- | --- | --- |
| 安卓 | `./app/tool/webcross/build/build-pocket.sh` | `app/out/releases/<区域>/android/<版本号>/` |
| iOS | `./app/tool/webcross/build/build-pocket.sh` | `app/out/releases/<区域>/ios/<版本号>/` 下的应用包、签名归档和 IPA |
| 鸿蒙 | `python3 app/tool/webcross/build/with-app-id.py -- bash tooling/ohos/build-hap.sh --release --distribution store` | 鸿蒙发布包 |

发布时将三段版本号作为首个参数传入。安卓和 iOS 共用该版本号，包版本和归档目录随之更新，无需修改 `app/pubspec.yaml`。省略参数时沿用 `app/pubspec.yaml` 中的版本号。

安卓和 iOS 构建可在菜单中选择中国大陆或海外，也可通过 `--region cn` 或 `--region global` 指定。iOS 默认允许 Xcode 在导出时调整构建号。设置 `POCKET_IOS_BUILD_NUMBER` 可固定正整数构建号，导出后核对 IPA 的应用标识、实际版本、构建号和资源。两个区域当前共用 `cn.webcrossai.mobile`，同一个商店版本只能选择一份构建上架。

iOS 归档成功但未导出 IPA 时，命令返回失败，并在对应区域的版本目录保留 `WebCross Pocket-pending.xcarchive`。恢复 Xcode 账号和签名访问后可打开该归档重新导出，原有成功产物不受影响。

使用本地开发配置打包时，运行 `./app/tool/webcross/build/build-pocket.sh --dev`。该参数需要事先准备 `app/tool/webcross/config/config_dev.json`，可通过现有的 `dart app/tool/webcross/dev/prepare_dev.dart` 生成。开发包沿用发布签名和归档目录，同平台、同地区、同版本再次打包会替换对应产物。

安卓按区域和三段版本号归档，同一版本重新构建会更新本地归档。归档发布包时，请同时保存 `app/out/symbols/` 中对应的 Dart 符号文件。

构建和打包测试命令见[仓库构建说明](../../../README.md#从源码构建)。


## 安卓归档与发布

使用 Node.js 24.2 或更高版本、Android SDK Build Tools 和正式签名。构建脚本读取 APK 的实际版本、构建号、应用标识和架构，在归档目录生成安装包和 `manifest.json`。正式构建号沿用现有的分钟编码，不能用 `pubspec.yaml` 中的占位数字代替。

仓库只保留安卓构建所需的归档清单生成器。发布脚本、依赖清单、发布测试和环境配置仅保存在打包设备上。新设备需先从原打包设备复制发布脚本及依赖清单至 `app/tool/webcross/release/`，再执行 `npm ci --prefix app/tool/webcross/release --ignore-scripts`。凭据通过本机环境或 `app/tool/webcross/release/.env.local` 提供。

| 配置 | 用途 |
| --- | --- |
| `POCKET_ANDROID_SIGNING_CERT_SHA256` | 从正式签名证书取得的 SHA-256 指纹，允许冒号分隔 |
| `PUBLISH_COS_BUCKET`、`PUBLISH_COS_REGION`、`PUBLISH_COS_SECRET_ID`、`PUBLISH_COS_SECRET_KEY` | 国内 COS |
| `PUBLISH_R2_ENDPOINT`、`PUBLISH_R2_ACCESS_KEY_ID`、`PUBLISH_R2_SECRET_ACCESS_KEY` | R2 服务端点和打包设备凭据 |
| `PUBLISH_R2_BUCKET_CN`、`PUBLISH_R2_BUCKET_GLOBAL` | 对应区域的 R2 存储桶 |

在仓库根目录执行下列命令，构建菜单选择安卓。海外版将两处 `cn` 改为 `global`，版本号需与实际构建一致。

```bash
./app/tool/webcross/build/build-pocket.sh 2.1.2 --region cn
./app/tool/webcross/release/publish-pocket.sh 1.0.0 --region cn
```

国内同时上传 COS 和国内 R2，海外只上传海外 R2。沿用桌面端的 `installers/` 前缀，归档路径为 `installers/versions/v<版本号>/android/`。脚本先核对各节点的既有对象，再补传缺失对象，确认所有节点安装包就绪后再写入清单。部分上传失败时使用原归档重试，不要重建。同路径不同内容会拒绝覆盖。

服务端按区域分别配置 `RELEASE_R2_BASE_URL`，国内使用 `https://dl-cn.webcross.ai/installers/`，国际使用 `https://dl.webcross.ai/installers/`。国内另配 `RELEASE_CDN_BASE_URL` 和 `RELEASE_CDN_KEY`，由 EdgeOne 执行方式 D 鉴权（签名参数 `sign`，时间戳参数 `t`，十进制 Unix 秒），开启 COS 私有访问授权。EdgeOne 地址填写到 `/installers/`。保留长度和摘要响应头，COS 使用 `x-cos-meta-sha256`，R2 使用 `x-amz-meta-sha256`。后端无需上传凭据。

客户端在下载、安装或前往商店前复查发布状态，安卓下载时再申请地址。下架不会撤回已签发的链接或已交给系统安装器的文件。

管理员登录区域后台，新建 Pocket 安卓版本，输入版本号，读取安装包，编辑标题和更新说明并保存草稿。确认后从列表发布。下架后保留发布记录，可重新发布。只有草稿可以删除。苹果版本只需在服务端配置 `POCKET_IOS_APP_STORE_ID`，对应版本在商店上架后再发布。

## 源码镜像

在 GitHub 仓库配置变量 `GITEE_OWNER`、`GITEE_KNOWN_HOSTS`（经核实的 Gitee 主机公钥记录）及密钥 `GITEE_SSH_PRIVATE_KEY`。默认目标仓库为 `webcross-pocket`，可用变量 `GITEE_REPO` 指定。使用已有写入授权的部署密钥。工作流在默认分支可用后手动执行首次同步，后续只同步 `webcross`、`webcross-pocket_*` 分支和 `pocket-v*` 标签，不推送安装包和上游标签。
