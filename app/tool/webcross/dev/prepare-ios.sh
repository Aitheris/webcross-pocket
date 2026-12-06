#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ $# -gt 1 ]] || [[ $# -eq 1 && "$1" != "--prepare-only" ]]; then
  printf '用法：%s [--prepare-only]\n' "$0" >&2
  exit 2
fi

if [[ $# -eq 0 ]]; then
  dart "$script_dir/prepare_dev.dart"
fi

project="$(python3 "$script_dir/../build/with-app-id.py" --ios-debug-signing)"
printf 'Pocket 临时工程 %s\n' "$project"

if [[ "${1:-}" == "--prepare-only" ]]; then
  exit 0
fi

cd "$project/app"
flutter pub get
open ios/Runner.xcworkspace
