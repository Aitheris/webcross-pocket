#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
environment="${1:-}"
case "$environment" in
  dev)
    dart "$script_dir/prepare_dev.dart"
    config_file="tool/webcross/config/config_dev.json"
    ;;
  prod)
    config_file="tool/webcross/config/config_prod_cn.json"
    ;;
  prod-global)
    config_file="tool/webcross/config/config_prod_global.json"
    ;;
  *) printf '用法：%s {dev|prod|prod-global} [Flutter 参数]\n' "$0" >&2; exit 2 ;;
esac
shift

exec python3 "$script_dir/../build/with-app-id.py" --ios-debug-signing -- \
  bash -c 'cd app && exec flutter run --dart-define-from-file="$1" "${@:2}"' \
  pocket "$config_file" "$@"
