#!/bin/sh
# 构建并运行 nocalc 顺序计算器。
# 依赖：no 编译器、noui 的 C shim（同级 ../noui/noui/dist）、SDL3 / SDL3_ttf。
set -e
W=$(cd "$(dirname "$0")" && pwd)
NO=${NO:-$(command -v no 2>/dev/null || true)}
if [ -z "$NO" ]; then
    echo "找不到编译器 no：请安装到 PATH 或设置 NO=<路径>" >&2
    exit 2
fi

NOUI_DIR=${NOUI_DIR:-$W/../noui/noui}
SDL_LIB=${NOUI_SDL3_PREFIX:-/opt/homebrew/opt/sdl3}/lib
TTF_LIB=${NOUI_SDL3_TTF_PREFIX:-/opt/homebrew/opt/sdl3_ttf}/lib
export PATH="/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:$PATH"
export DYLD_LIBRARY_PATH="$SDL_LIB:$TTF_LIB:$DYLD_LIBRARY_PATH"

mkdir -p "$W/tmp"
"$NO" build -cc "$W/nocalc/ccwrap.sh" -o "$W/tmp/nocalc" nocalc
exec "$W/tmp/nocalc"
