#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
environment="${1:-}"
case "$environment" in
  dev) dart "$script_dir/prepare_dev.dart" ;;
  prod) ;;
  *) printf '用法：%s {dev|prod} [Flutter 参数]\n' "$0" >&2; exit 2 ;;
esac
shift

exec python3 "$script_dir/../build/with-app-id.py" --ios-debug-signing -- \
  bash -c 'cd app && exec flutter run --dart-define-from-file="tool/webcross/config/config_$1.json" "${@:2}"' \
  pocket "$environment" "$@"
