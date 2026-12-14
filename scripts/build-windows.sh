#!/bin/bash
set -eu

cd -- "$(dirname -- "$0")/.."
godot="${GODOT_BIN:-$(command -v godot || true)}"
if [[ -z "$godot" ]] && command -v mdfind >/dev/null; then
  bundle="$(mdfind 'kMDItemCFBundleIdentifier == "org.godotengine.godot"' | grep '/Godot.app$' | head -1)"
  if [[ -n "$bundle" ]]; then
    godot="$bundle/Contents/MacOS/Godot"
  fi
fi
if [[ -z "$godot" ]]; then
  printf '%s\n' 'Godot 4.7.2 の実行ファイルを GODOT_BIN で指定してください。' >&2
  exit 1
fi

version="$(sed -n 's/^config\/version="\([^"]*\)"/\1/p' project.godot)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  printf '%s\n' 'project.godot に配布用のバージョンを指定してください。' >&2
  exit 1
fi
release="Stacked-Sprite-Animation-Viewer-${version}-windows-x64"
mkdir -p build
work="$(mktemp -d "$PWD/build/.windows.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/$release/sample"

# クリーンな作業ツリーからも書き出せるように、先に素材をインポートする。
"$godot" --headless --import
"$godot" --headless --export-release "Windows x64" "$work/$release/StackedSpriteAnimationViewer.exe"
cp sample/player_sheet.png "$work/$release/sample/"
(
  cd -- "$work"
  zip -q -r "$release.zip" "$release"
)
mv -f -- "$work/$release.zip" "build/$release.zip"
printf '作成しました %s\n' "build/$release.zip"
