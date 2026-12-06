#!/usr/bin/env bash
set -euo pipefail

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

options=('安卓' 'iOS' '全部')
selection=0
printf '请选择构建平台\n\n'
draw_menu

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

case "$selection" in
  0) platforms=(android) ;;
  1) platforms=(ios) ;;
  2) platforms=(android ios) ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
output_dir="$(cd "$script_dir/../../.." && pwd)/out"
builder=(python3 "$script_dir/with-app-id.py")
if [[ $selection != 0 ]]; then
  builder+=(--ios-release-signing)
fi
exec "${builder[@]}" -- bash -ec '
  output_dir=$1
  shift
  config=--dart-define-from-file=tool/webcross/config/config_prod.json

  export_ios() {
    local source=app/build/ios/iphoneos/Runner.app
    local previous=app/build/ios/previous-export.app
    local destination="$output_dir/WebCross Pocket.app"
    if [[ ! -d "$source" ]]; then
      printf "未找到 iOS 产物 %s\n" "$source" >&2
      return 1
    fi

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

  mkdir -p "$output_dir/symbols"
  for platform; do
    symbols_dir=$(mktemp -d "$output_dir/symbols/$platform.XXXXXXXX")
    build_args=("$config" --obfuscate "--split-debug-info=$symbols_dir")
    case "$platform" in
      android)
        bash tooling/build-apk.sh --no-companion --no-star -- "${build_args[@]}"
        apk="$output_dir/WebCross Pocket.apk"
        mv -f app/build/app/outputs/flutter-apk/app-arm64-release.apk "$apk"
        printf "安卓产物：%s\n" "$apk"
        ;;
      ios)
        (cd app && bash ../tooling/ios/build.sh --release "${build_args[@]}")
        export_ios
        ;;
    esac
    printf "Dart 符号文件：%s\n" "$symbols_dir"
  done
' pocket "$output_dir" "${platforms[@]}"
