#!/bin/sh
# -cc 链接包装器：注入 SDL3 / SDL3_ttf 与 noui C shim 的 -I/-L 路径。
# 默认按「noui 与本仓库同级」解析；可用 NOUI_DIR 显式覆盖。
#   NOUI_DIR             默认 ../../noui/noui（相对本包目录）
#   NOUI_LLVM_PREFIX     默认 /opt/homebrew/opt/llvm
#   NOUI_SDL3_PREFIX     默认 /opt/homebrew/opt/sdl3
#   NOUI_SDL3_TTF_PREFIX 默认 /opt/homebrew/opt/sdl3_ttf
W=$(cd "$(dirname "$0")" && pwd)
NOUI_DIR=${NOUI_DIR:-$(cd "$W/../../noui/noui" 2>/dev/null && pwd)}
LLVM_PREFIX=${NOUI_LLVM_PREFIX:-/opt/homebrew/opt/llvm}
SDL3_PREFIX=${NOUI_SDL3_PREFIX:-/opt/homebrew/opt/sdl3}
TTF_PREFIX=${NOUI_SDL3_TTF_PREFIX:-/opt/homebrew/opt/sdl3_ttf}

if [ -z "$NOUI_DIR" ] || [ ! -f "$NOUI_DIR/dist/libnoui-shim.a" ]; then
    echo "找不到 noui shim：请先在本机 noui 仓库执行 ./build-shims.sh，或用 NOUI_DIR=<noui 包目录> 指定" >&2
    exit 2
fi

exec "$LLVM_PREFIX/bin/clang" \
    -I"$NOUI_DIR/src/shim" \
    -I"$SDL3_PREFIX/include" \
    -I"$TTF_PREFIX/include" \
    -L"$NOUI_DIR/dist" \
    -L"$SDL3_PREFIX/lib" \
    -L"$TTF_PREFIX/lib" \
    "$@"
