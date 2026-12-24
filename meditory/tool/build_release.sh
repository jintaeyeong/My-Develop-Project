#!/bin/sh
# 내보낼 APK 만들기.
#
# 프로젝트 폴더에서 그냥 빌드하면 그 폴더의 전체 경로(컴퓨터 사용자 이름 포함)가 앱 안에 남는다.
# 그래서 사용자 이름이 없는 임시 폴더에 복사해서 빌드하고, 다 된 APK에 경로가 남았는지 검사한다.
# 서명 키는 여기서 다루지 않는다.
#
#   tool/build_release.sh            # PATH의 flutter 사용
#   FLUTTER=/어딘가/flutter tool/build_release.sh
set -eu

flutter=${FLUTTER:-flutter}
src=$(cd "$(dirname "$0")/.." && pwd)
work=/tmp/meditory-build
out="$src/build/release"

rm -rf "$work"
mkdir -p "$work" "$out"
rsync -a --exclude build --exclude .dart_tool --exclude .gradle --exclude .idea --exclude Pods \
  --exclude local.properties --exclude '*.iml' "$src/" "$work/"

(cd "$work" && "$flutter" build apk --release --obfuscate --split-debug-info="$out/symbols")
apk="$out/meditory-release.apk"
cp "$work/build/app/outputs/flutter-apk/app-release.apk" "$apk"
rm -rf "$work"

home_dir=$(cd ~ && pwd)
found=$(unzip -p "$apk" | grep -a -c -e "$home_dir" -e "$src" || true)
echo "APK: $apk"
echo "이 컴퓨터의 폴더 경로가 남은 줄: $found"
[ "$found" = 0 ]
