#!/bin/bash
# Kawagotchiii（LÖVE 11.5），遵循 PortMaster Copter / Balatro 的运行约定。
# 不用 set -e：PortMaster 共用脚本有允许失败的平台探测，关键步骤单独检查。

LAUNCHERDIR=$(cd -- "$(dirname -- "$0")" && pwd) || exit 1
# 在加载 PortMaster 前记录，连 control.txt 缺失、游戏目录放错也有日志。
exec > "$LAUNCHERDIR/Chiikawa-launch.log" 2>&1
echo "Kawagotchiii launch: $(date)"

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
elif [ -d "/mnt/mmc/MUOS/PortMaster/" ]; then
  controlfolder="/mnt/mmc/MUOS/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi

if [ ! -f "$controlfolder/control.txt" ]; then
  echo "PortMaster control.txt missing: $controlfolder. Install/update PortMaster."
  exit 1
fi
source "$controlfolder/control.txt" || exit 1
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
# 正常退出、缺文件和运行失败都执行 PortMaster 清理，并保留游戏退出码。
trap 'status=$?; trap - EXIT; pm_finish; exit "$status"' EXIT
get_controls

if [ -z "$directory" ]; then
  echo "PortMaster did not provide the SD card directory. Update PortMaster."
  exit 1
fi
GAMEDIR="/${directory#/}/ports/chiikawa"
cd "$GAMEDIR" || { echo "Game folder missing: $GAMEDIR"; exit 1; }
exec > >(tee "$GAMEDIR/log.txt") 2>&1
echo "PortMaster=$controlfolder CFW=$CFW_NAME arch=$DEVICE_ARCH game=$GAMEDIR"

export XDG_DATA_HOME="$GAMEDIR/saves"
export XDG_CONFIG_HOME="$GAMEDIR/saves"
mkdir -p "$XDG_DATA_HOME" || exit 1
export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"
export CHII_PORTMASTER=1
# 旧固件映射与当前 muOS 不同且 A/B 反了时，可取消下一行注释手动交换。
# export CHII_SWAP_AB=1

if [ ! -f "$controlfolder/runtimes/love_11.5/love.txt" ]; then
  echo "Bundled love_11.5 runtime missing. Update/reinstall PortMaster (not a squashfs download)."
  exit 1
fi
source "$controlfolder/runtimes/love_11.5/love.txt" || exit 1
if [ ! -x "$LOVE_BINARY" ] || [ ! -f "$GAMEDIR/chiikawa.love" ]; then
  echo "Missing executable $LOVE_BINARY or game $GAMEDIR/chiikawa.love. Check installation/architecture."
  exit 1
fi

# 原生 SDL 手柄输入；gptokeyb 只负责退出热键，不加 -c，避免键盘和手柄重复触发。
# LOVE_RUN / GPTOKEYB 是 PortMaster 提供的命令串，需要按官方方式展开。
$GPTOKEYB "$LOVE_GPTK" &
pm_platform_helper "$LOVE_BINARY"
$LOVE_RUN "$GAMEDIR/chiikawa.love"
status=$?
echo "LÖVE exit status: $status"
exit "$status"
