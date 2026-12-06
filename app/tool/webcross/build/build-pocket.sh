#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf '用法：%s [版本号] [--dev] [--region <cn|global>]\n' "$0" >&2
}

version=""
if [[ $# -gt 0 && $1 != -* ]]; then
  if [[ ! $1 =~ ^(0|[1-9][0-9]{0,8})(\.(0|[1-9][0-9]{0,8})){2}$ ]]; then
    printf 'Pocket 版本号必须是三段数字，例如 2.1.2。\n' >&2
    exit 2
  fi
  version=$1
  shift
fi

region=""
dev=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dev)
      dev=true
      shift
      ;;
    --region)
      if [[ $# -lt 2 || -z $2 ]]; then
        usage
        exit 2
      fi
      region=$2
      shift 2
      ;;
    --region=*)
      region=${1#--region=}
      shift
      ;;
    *)
      printf '未知参数：%s\n' "$1" >&2
      usage
      exit 2
      ;;
  esac
done

if [[ -n $region && $region != cn && $region != global ]]; then
  printf '发布地区必须是 cn 或 global。\n' >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ $dev == true && ! -f "$script_dir/../config/config_dev.json" ]]; then
  printf '缺少 config_dev.json。请先准备本地开发配置。\n' >&2
  exit 2
fi

if [[ ! -t 0 || ! -t 1 ]]; then
  printf '请在交互式终端运行此脚本。\n' >&2
  exit 2
fi

draw_menu() {
  local index marker
  for index in "${!options[@]}"; do
    marker=' '
    if [[ $index == "$selection" ]]; then
      marker='❯'
    fi
    printf '\033[2K%s %s\n' "$marker" "${options[index]}"
  done
  printf '\033[2K↑ ↓ 移动，回车确认\n'
}

select_option() {
  local prompt=$1
  shift
  options=("$@")
  selection=0
  printf '%s\n\n' "$prompt"
  draw_menu

  local key suffix
  while true; do
    IFS= read -rsn 1 key || exit 1
    case "$key" in
      '') break ;;
      $'\e')
        IFS= read -rsn 2 -t 1 suffix || continue
        case "$suffix" in
          '[A'|'OA') selection=$(( (selection + ${#options[@]} - 1) % ${#options[@]} )) ;;
          '[B'|'OB') selection=$(( (selection + 1) % ${#options[@]} )) ;;
          *) continue ;;
        esac
        printf '\033[%dA' "$((${#options[@]} + 1))"
        draw_menu
        ;;
    esac
  done
  selected_index=$selection
}

prepare_android_python() {
  local candidate
  local probe='import ssl; from urllib.request import HTTPSHandler'
  if python3 -I -c "$probe" >/dev/null 2>&1; then
    return 0
  fi
  while IFS= read -r candidate; do
    if "$candidate" -I -c "$probe" >/dev/null 2>&1; then
      export PATH="${candidate%/*}:$PATH"
      printf '安卓构建改用支持 HTTPS 的 Python：%s\n' "$candidate" >&2
      return 0
    fi
  done < <(type -ap python3)
  printf '安卓构建需要支持 HTTPS 的 Python 3。请修复 Python 的 SSL 依赖，或将可用的解释器目录加入 PATH。\n' >&2
  return 1
}

select_option '请选择构建平台' '安卓' 'iOS' '全部'
platform_selection=$selected_index

case "$platform_selection" in
  0) platforms=(android) ;;
  1) platforms=(ios) ;;
  2) platforms=(android ios) ;;
esac

if [[ -z $region ]]; then
  printf '\n'
  select_option '请选择发布地区' '中国大陆 (cn)' '海外 (global)'
  case "$selected_index" in
    0) region=cn ;;
    1) region=global ;;
  esac
fi

if [[ $platform_selection != 1 ]]; then
  prepare_android_python
fi

case "$region" in
  cn) config_file=tool/webcross/config/config_prod_cn.json ;;
  global) config_file=tool/webcross/config/config_prod_global.json ;;
esac

if [[ $dev == true ]]; then
  config_file=tool/webcross/config/config_dev.json
fi

output_dir="$(cd "$script_dir/../../.." && pwd)/out"
builder=(python3 "$script_dir/with-app-id.py" --release)
if [[ $platform_selection != 0 ]]; then
  if [[ -n ${POCKET_IOS_BUILD_NUMBER:-} && ! $POCKET_IOS_BUILD_NUMBER =~ ^[1-9][0-9]*$ ]]; then
    printf 'POCKET_IOS_BUILD_NUMBER 必须是大于零的整数。\n' >&2
    exit 2
  fi
  builder+=(--ios-release-signing)
fi
exec "${builder[@]}" -- bash -ec '
  output_dir=$1
  config_file=$2
  region=$3
  version=$4
  shift 4
  config=--dart-define-from-file=$config_file
  package_version=$(awk "/^version:/ {print \$2; exit}" app/pubspec.yaml)
  ios_build_number=${POCKET_IOS_BUILD_NUMBER:-${package_version##*+}}
  if [[ -z $version ]]; then
    version=${package_version%+*}
    [[ $version =~ ^(0|[1-9][0-9]{0,8})(\.(0|[1-9][0-9]{0,8})){2}$ ]] || {
      printf "请检查 Pocket 正式版本号。\n" >&2
      exit 2
    }
  fi
  ios_dir="$output_dir/releases/$region/ios/$version"

  export_ios_product() {
    local source=$1 name=$2
    local destination="$ios_dir/$name"
    local previous="app/build/ios/previous-$name"

    if [[ -e "$destination" ]]; then
      mv "$destination" "$previous"
    fi
    if ! mv "$source" "$destination"; then
      if [[ -e "$previous" ]]; then
        mv "$previous" "$destination"
      fi
      return 1
    fi
    rm -rf "$previous"
    printf "iOS 产物：%s\n" "$destination"
  }

  export_ios() {
    local archives ipas bundles
    shopt -s nullglob
    archives=(app/build/ios/archive/*.xcarchive)
    ipas=(app/build/ios/ipa/*.ipa)
    shopt -u nullglob
    # Flutter can report a successful archive even when the distribution export failed.
    if [[ ${#archives[@]} == 1 && ${#ipas[@]} == 0 ]]; then
      export_ios_product "${archives[0]}" "WebCross Pocket-pending.xcarchive"
      printf "未导出 IPA。请检查 Xcode 账号和签名，使用保留的归档重试导出。\n" >&2
      return 1
    fi
    if [[ ${#archives[@]} != 1 || ${#ipas[@]} != 1 ]]; then
      printf "未找到唯一的 iOS 归档和 App Store IPA，请检查 Flutter 构建输出。\n" >&2
      return 1
    fi
    shopt -s nullglob
    bundles=("${archives[0]}"/Products/Applications/*.app)
    shopt -u nullglob
    if [[ ${#bundles[@]} != 1 || ! -d ${bundles[0]} || ! -f ${ipas[0]} ]]; then
      printf "iOS 归档或 IPA 不完整，请检查 Flutter 构建输出。\n" >&2
      return 1
    fi
    python3 app/tool/webcross/build/release_assets.py check "${ipas[0]}" "$version"
    cp -R "${bundles[0]}" "app/build/ios/WebCross Pocket.app"
    export_ios_product "app/build/ios/WebCross Pocket.app" "WebCross Pocket.app"
    export_ios_product "${archives[0]}" "WebCross Pocket.xcarchive"
    export_ios_product "${ipas[0]}" "WebCross Pocket.ipa"
  }

  mkdir -p "$output_dir/symbols"
  python3 app/tool/webcross/build/release_assets.py prepare-common
  for platform; do
    symbols_dir=$(mktemp -d "$output_dir/symbols/$platform.XXXXXXXX")
    build_args=("$config" --obfuscate "--split-debug-info=$symbols_dir")
    case "$platform" in
      android)
        if ! command -v flutter >/dev/null && [[ -f tooling/env.sh ]]; then
          source tooling/env.sh
        fi
        unset DSH_SIDE_BUILD DSH_RUN_BUILD
        [[ ! -e app/pubspec_overrides.yaml ]] || {
          printf "请先清理鸿蒙构建遗留的 app/pubspec_overrides.yaml。\n" >&2
          exit 1
        }
        code=$(python3 tooling/build_number.py)
        apk=app/build/app/outputs/flutter-apk/app-arm64-release.apk
        (
          cd app
          trap "(cd android && ./gradlew --stop -q) >/dev/null 2>&1 || true" EXIT
          flutter build apk --release --flavor arm64 --target-platform android-arm64 \
            --build-name "$version" --build-number "$code" "--dart-define=DSH_APP_VERSION=$version+$code" \
            "${build_args[@]}"
        )
        python3 -I tooling/check_apk_jni.py "$apk"
        python3 app/tool/webcross/build/release_assets.py check-apk "$apk"
        node app/tool/webcross/release/release-manifest.mjs "$output_dir" "$region" "$version" "$apk" "$code"
        ;;
      ios)
        python3 app/tool/webcross/build/release_assets.py prepare
        mkdir -p "$ios_dir"
        ios_build_args=(--export-method app-store)
        if [[ -n ${POCKET_IOS_BUILD_NUMBER:-} ]]; then
          ios_build_args=(--export-options-plist=ios/PocketExport.plist "--build-number=$POCKET_IOS_BUILD_NUMBER")
        fi
        (cd app && flutter build ipa --release --build-name "$version" \
          "${ios_build_args[@]}" "--dart-define=DSH_APP_VERSION=$version+$ios_build_number" "${build_args[@]}")
        export_ios
        ;;
    esac
    printf "Dart 符号文件：%s\n" "$symbols_dir"
  done
' pocket "$output_dir" "$config_file" "$region" "$version" "${platforms[@]}"
