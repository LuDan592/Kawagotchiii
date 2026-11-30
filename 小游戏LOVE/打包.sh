#!/bin/bash
# 打包成 PortMaster 格式：输出 ROM/Chiikawa养成_PortMaster_vX.zip
# muOS：Chiikawa.sh 放 SD 卡 ROMS/Ports，chiikawa 放 SD 卡根目录 ports（同一张卡）。
set -euo pipefail
V=${1:?用法: 打包.sh 版本号 [--handheld] [--texture-scale 0.75]}
[[ "$V" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "版本号只能含字母、数字、点、下划线和短横线" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd); OUT=${CHII_PACKAGE_OUT:-$HERE/../ROM}; TMP=$(mktemp -d)
cleanup() {
    # 只清理由本次 mktemp 创建的打包临时目录，不使用 rm -rf。
    python3 - "$TMP" <<'PY_CLEAN'
import shutil
import sys
shutil.rmtree(sys.argv[1])
PY_CLEAN
}
trap cleanup EXIT
mkdir -p "$TMP/chiikawa"
cp "$HERE/port/Chiikawa.sh" "$TMP/"; cp "$HERE/port/port.json" "$TMP/chiikawa/"
cp "$HERE/port/真机安装说明.md" "$TMP/chiikawa/"
chmod +x "$TMP/Chiikawa.sh"
mkdir -p "$OUT"
# Python 3 zipfile 会正确标记中文文件名为 UTF-8，并保留启动脚本执行权限。
# macOS 自带 zip 未必编译了 Unicode 支持，直接打包中文名会在其他解压器中乱码。
shift
python3 "$HERE/tools/package_assets.py" "$HERE" "$TMP" "$OUT/Chiikawa养成_PortMaster_v$V.zip" "$@"
echo "OK $OUT/Chiikawa养成_PortMaster_v$V.zip"
