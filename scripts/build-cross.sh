#!/usr/bin/env bash
# nocalc 6 平台交叉编译：darwin/linux/windows × amd64/arm64
#
# 背景：nocalc 是 GUI（noui + SDL3/SDL3_ttf + C shim），不是纯 Nolang 程序，
# 不能用 build-nolang action 直接交叉。noui/scripts/build-cross.sh 已趟平
# SDL3/ttf/zlib 交叉编译的坑，本脚本沿用同一套工具链与产物布局，针对 nocalc
# 做两点适配：
#   1) GPU shim 用空桩：nocalc 依赖 window-ext，app.no 的 app-window-push-gpu
#      无条件引用两套后端符号；nocalc 始终走软件后端（APP-GPU=0），GPU 函数
#      从不被调用，空桩只用于满足链接。符号下划线按平台区分：Mach-O 带 "_"，
#      ELF/COFF 不带。
#   2) no build 在 workspace 根执行：main.no 的 #{embed} 路径相对 workspace 根，
#      且依赖经 NOUI_DIR 指向的本地 noui 包（其 package.noml 声明 link-libs）。
#   3) 产物名统一为 nocalc-<os>-<arch>-v<ver>（对齐 noview/notools/noui）：
#      v 前缀在 out_name() 里加，release.yml 只复制不再追加版本号；Windows
#      链接器顺带产出的 .pdb 默认删除，不随发布上传（WINDOWS_PDB=true 可保留）。
#
# 依赖：zig / cmake / python3 / curl / git（CI 由 release.yml 安装）。
#
# 用法：build-cross.sh <version> [all|<platform>]
#   platform: darwin-arm64 darwin-amd64 linux-amd64 linux-arm64 windows-amd64 windows-arm64
set -euo pipefail

# 有些环境把 https://github.com/ 用 insteadOf 重写成 ssh（无交互会卡 host key）。
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=url.https://github.com/.insteadOf
export GIT_CONFIG_VALUE_0=https://github.com/

W=$(cd "$(dirname "$0")/.." && pwd)          # nocalc workspace 根
VER="${1:-dev}"
WHAT="${2:-all}"
WORK="${CROSS_WORK_DIR:-$W/tmp/.cross}"      # 中间产物（tmp/ 已忽略）
DIST="$W/dist"
ZIG="${ZIG:-$(command -v zig)}"

NOUI_DIR="${NOUI_DIR:-$(cd "$W/../noui/noui" 2>/dev/null && pwd)}"
[ -n "$NOUI_DIR" ] || { echo "[cross] 找不到 noui 包，请用 NOUI_DIR 指定" >&2; exit 2; }
[ -f "$NOUI_DIR/src/shim/shim.c" ] || { echo "[cross] NOUI_DIR 缺 src/shim/shim.c" >&2; exit 2; }

SDL3_TAG="release-3.4.20"
SDLTTF_TAG="release-3.2.2"
ZLIB_TAG="v1.3.1"

# GPU shim 符号基名（不含平台相关的前导下划线）。新增 GPU FFI 时同步扩充。
GPU_SYMS="noui_gpu_clip noui_gpu_delay noui_gpu_display_scale1000
noui_gpu_draw_rect noui_gpu_draw_round noui_gpu_draw_shadow
noui_gpu_draw_tex noui_gpu_draw_tex_rot
noui_gpu_font_cands_at noui_gpu_font_cands_count
noui_gpu_font_defaults_at noui_gpu_font_defaults_count noui_gpu_font_init
noui_gpu_frame noui_gpu_init noui_gpu_quit noui_gpu_set_clear
noui_gpu_tex_size noui_gpu_text_load
noui_gpu_window_create noui_gpu_window_get_size noui_gpu_window_get_title
noui_gpu_window_set_always_on_top noui_gpu_window_set_bordered
noui_gpu_window_set_fullscreen noui_gpu_window_set_max_size
noui_gpu_window_set_maximized noui_gpu_window_set_min_size
noui_gpu_window_set_opacity noui_gpu_window_set_resizable
noui_gpu_window_set_size noui_gpu_window_set_title"

# SDL3 静态链接 macOS 所需 frameworks（取自 sdl3.pc 的 Libs.private）
MAC_FRAMEWORKS="-Wl,-framework,CoreMedia -Wl,-framework,CoreVideo -Wl,-framework,Cocoa \
-Wl,-weak_framework,UniformTypeIdentifiers -Wl,-framework,IOKit -Wl,-framework,ForceFeedback \
-Wl,-framework,Carbon -Wl,-framework,CoreAudio -Wl,-framework,AudioToolbox \
-Wl,-framework,AVFoundation -Wl,-framework,Foundation -Wl,-framework,GameController \
-Wl,-framework,Metal -Wl,-framework,QuartzCore -Wl,-weak_framework,CoreHaptics -lpthread -lm"

mkdir -p "$WORK" "$DIST"
say() { echo "[cross] $*"; }

# 发布资产命名：nocalc-<os>-<arch>-v<ver>[.exe]（ noview/notools/noui 的
# nohub 约定：no install 按 <tool>-<os>-<arch>-<version> 找资产，version = tag）。
# VER 传纯数字（如 0.1.3），v 前缀只在这里加一次，CI staging 只复制不追加。
out_name() {
    case "$1" in
        windows-amd64|windows-arm64) echo "nocalc-$1-v$VER.exe" ;;
        *)                           echo "nocalc-$1-v$VER" ;;
    esac
}

need() { command -v "$1" >/dev/null 2>&1 || { echo "[cross] 缺少工具: $1" >&2; exit 1; }; }
need curl; need git; need cmake; need python3; need "$ZIG"
"$ZIG" version

# ── 源码下载（codeload 对 tar 稳定；SDL_ttf vendored 依赖需 git submodule） ──
fetch_sdl3_src() {
    local dir="$WORK/sdl3-src"
    [ -f "$dir/CMakeLists.txt" ] && return
    say "下载 SDL3 源码 ($SDL3_TAG)"
    mkdir -p "$dir"
    curl -fsSL "https://codeload.github.com/libsdl-org/SDL/tar.gz/refs/tags/$SDL3_TAG" \
        | tar xzf - -C "$dir" --strip-components=1
}
fetch_sdlttf_src() {
    local dir="$WORK/sdlttf-src"
    [ -f "$dir/CMakeLists.txt" ] && [ -f "$dir/external/freetype/CMakeLists.txt" ] && return
    say "下载 SDL_ttf 源码 + vendored 依赖 ($SDLTTF_TAG)"
    rm -rf "$dir"
    git clone --depth 1 --branch "$SDLTTF_TAG" https://github.com/libsdl-org/SDL_ttf.git "$dir"
    git -C "$dir" submodule update --init external/freetype external/harfbuzz
}
fetch_zlib_src() {
    local dir="$WORK/zlib-src"
    [ -f "$dir/CMakeLists.txt" ] && return
    say "下载 zlib 源码 ($ZLIB_TAG)"
    mkdir -p "$dir"
    curl -fsSL "https://codeload.github.com/madler/zlib/tar.gz/refs/tags/$ZLIB_TAG" \
        | tar xzf - -C "$dir" --strip-components=1
}

# ── zig 交叉工具链 wrapper（CMake 用）─────────────────────────────────────
make_zig_wrappers() {
    local name="$1" target="$2" system="$3" processor="$4"
    local dir="$WORK/$name"; mkdir -p "$dir/bin"
    cat > "$dir/bin/cc" <<EOF
#!/bin/sh
exec "$ZIG" cc --target=$target "\$@"
EOF
    cat > "$dir/bin/cxx" <<EOF
#!/bin/sh
exec "$ZIG" c++ --target=$target "\$@"
EOF
    cat > "$dir/bin/ar" <<EOF
#!/bin/sh
args=""
for a in "\$@"; do
  case "\$a" in
    qc|q|rc|c) args="\$args rcs";;
    *) args="\$args \"\$a\"";;
  esac
done
eval exec "$ZIG" ar \$args
EOF
    cat > "$dir/bin/ranlib" <<EOF
#!/bin/sh
exec "$ZIG" ranlib "\$@"
EOF
    chmod +x "$dir/bin/cc" "$dir/bin/cxx" "$dir/bin/ar" "$dir/bin/ranlib"
    cat > "$dir/toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME $system)
set(CMAKE_SYSTEM_PROCESSOR $processor)
set(CMAKE_C_COMPILER "$dir/bin/cc")
set(CMAKE_CXX_COMPILER "$dir/bin/cxx")
set(CMAKE_AR "$dir/bin/ar")
set(CMAKE_RANLIB "$dir/bin/ranlib")
EOF
}

# no build 的 cc wrapper：过滤 "-x ir"（zig cc 不认），注入 -L 库路径。
make_no_ccwrap_zig() {
    local out="$1" target="$2"; shift 2
    local ldflags=""
    for d in "$@"; do ldflags="$ldflags -L\"$d\""; done
    cat > "$out" <<EOF
#!/bin/sh
args=""; prev=""
for a in "\$@"; do
  if [ "\$prev" = "-x" ] && [ "\$a" = "ir" ]; then prev=""; continue; fi
  if [ "\$a" = "-x" ]; then prev="-x"; continue; fi
  prev=""; args="\$args \"\$a\""
done
eval exec "$ZIG" cc --target=$target $ldflags \$args
EOF
    chmod +x "$out"
}

# GPU 空桩静态库：$1=输出.a  $2=编译器命令串  $3=(保留,兼容旧签名)  $4=ar 命令串
# 注意：符号一律用 C 基名（noui_gpu_*）。Mach-O 的 clang/zig 会自动加前导 "_"，
# ELF/COFF 不加；因此源码里不能再手写下划线，否则 Mach-O 变成 "__noui_*"。
make_gpu_stub() {
    local out="$1" cccmd="$2" _unused="$3" arcmd="$4"
    python3 - "$out" "$cccmd" "$arcmd" "$GPU_SYMS" <<'PY'
import sys, subprocess, tempfile, os, shlex
out, cccmd, arcmd, syms = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4].split()
names = syms
src = "\n".join("long %s(void){return 0;}" % n for n in names)
d = tempfile.mkdtemp(); c = os.path.join(d, "stub.c"); o = os.path.join(d, "stub.o")
open(c, "w").write(src)
subprocess.run(shlex.split(cccmd) + ["-c", c, "-o", o], check=True)
subprocess.run(shlex.split(arcmd) + [out, o], check=True)
PY
}

# 从源码交叉编 SDL3 + zlib + SDL_ttf 全套静态库。
build_sdl_stack() {
    local B="$1" TC="$2"; shift 2
    local extra=("$@")
    say "交叉编 SDL3 静态库"
    cmake -S "$WORK/sdl3-src" -B "$B/sdl3-build" "${extra[@]}" \
        -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_HIDAPI=OFF \
        -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_ALSA=OFF -DSDL_PULSEAUDIO=OFF \
        -DSDL_TEST=OFF -DSDL_EXAMPLES=OFF \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
    cmake --build "$B/sdl3-build" --target SDL3-static -j4 >/dev/null
    say "交叉编 zlib 静态库"
    cmake -S "$WORK/zlib-src" -B "$B/zlib-build" "${extra[@]}" \
        -DBUILD_SHARED_LIBS=OFF -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
    cmake --build "$B/zlib-build" --target zlibstatic -j4 >/dev/null
    [ -f "$B/zlib-build/libzlibstatic.a" ] && cp "$B/zlib-build/libzlibstatic.a" "$B/zlib-build/libz.a"
    say "交叉编 SDL_ttf + vendored freetype/harfbuzz 静态库"
    cmake -S "$WORK/sdlttf-src" -B "$B/ttf-build" "${extra[@]}" \
        -DSDL3_DIR="$B/sdl3-build" -DSDLTTF_VENDORED=ON -DSDLTTF_PLUTOSVG=OFF \
        -DBUILD_SHARED_LIBS=OFF -DSDLTTF_SAMPLES=OFF -DSDLTTF_INSTALL=OFF \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
    cmake --build "$B/ttf-build" --target SDL3_ttf-static -j4 >/dev/null
}

# 编 noui C shim（shim.c + img_png.c）为静态库。
build_shim() {
    local B="$1" ccargs="$2" sdl_inc="$3" ttf_inc="$4" zlib_inc="$5"
    mkdir -p "$B/libs"
    $ccargs -c -O1 -I"$sdl_inc" -I"$ttf_inc" "$NOUI_DIR/src/shim/shim.c" -o "$B/shim.o"
    $ccargs -c -O1 -I"$NOUI_DIR/src/shim" -I"$zlib_inc" -I"$B/zlib-build" \
        "$NOUI_DIR/src/shim/img_png.c" -o "$B/img_png.o"
    local zig=$(echo "$ccargs" | awk '{print $1}')
    "$zig" ar rcs "$B/libs/libnoui-shim.a" "$B/shim.o" "$B/img_png.o"
}

# 最终 no build nocalc（从 workspace 根执行，embed 路径才正确）。
build_nocalc() {
    local ccwrap="$1" target="$2" out="$3"
    say "编 nocalc -> $out"
    # entry 用包目录 nocalc（workspace.noml 定义），cd 到 workspace 根 W 保证
    # main.no 的 #{embed='nocalc/assets/icon/icon.bmp'} 相对根解析正确。
    ( cd "$W" && NOUI_DIR="$NOUI_DIR" no build -cc "$ccwrap" -target "$target" -o "$out" nocalc )
}

# ── Linux（amd64 / arm64）：zig 交叉 + 源码静态库 ──────────────────────────
build_linux() {
    local arch="$1" target system processor
    case "$arch" in
        amd64) target=x86_64-linux-gnu;  system=Linux; processor=x86_64;;
        arm64) target=aarch64-linux-gnu; system=Linux; processor=aarch64;;
        *) echo "[cross] 未支持 linux 架构: $arch" >&2; exit 1;;
    esac
    say "准备 Linux/$arch 交叉工具链 ($target)"
    make_zig_wrappers "linux-$arch" "$target" "$system" "$processor"
    local B="$WORK/linux-$arch" TC="$WORK/linux-$arch/toolchain.cmake"
    fetch_sdl3_src; fetch_sdlttf_src; fetch_zlib_src
    build_sdl_stack "$B" "$TC" -DCMAKE_TOOLCHAIN_FILE="$TC" -DSDL_UNIX_CONSOLE_BUILD=ON

    say "编 noui shim + GPU 空桩 (linux/$arch)"
    build_shim "$B" "$ZIG cc --target=$target" \
        "$WORK/sdl3-src/include" "$WORK/sdlttf-src/include" "$WORK/zlib-src"
    make_gpu_stub "$B/libs/libnoui-gpu-shim.a" "$ZIG cc --target=$target" 0 "$ZIG ar rcs"

    make_no_ccwrap_zig "$B/ccwrap" "$target" \
        "$B/libs" "$B/sdl3-build" "$B/ttf-build" \
        "$B/ttf-build/external/freetype" "$B/ttf-build/external/harfbuzz" "$B/zlib-build"
    local out="$DIST/$(out_name "linux-$arch")"
    build_nocalc "$B/ccwrap" "$target" "$out"
    file "$out"
}

# ── Windows（amd64 / arm64）：预编译库 + zig 交叉 shim ──────────────────────
build_windows() {
    local arch="$1" target system processor
    case "$arch" in
        amd64) target=x86_64-windows-gnu;  system=Windows; processor=x86_64;;
        arm64) target=aarch64-windows-gnu; system=Windows; processor=aarch64;;
        *) echo "[cross] 未支持 windows 架构: $arch" >&2; exit 1;;
    esac
    say "准备 Windows/$arch 交叉工具链 ($target)"
    make_zig_wrappers "windows-$arch" "$target" "$system" "$processor"
    local B="$WORK/windows-$arch" TC="$WORK/windows-$arch/toolchain.cmake"
    mkdir -p "$B/libs"
    local SDL3_INC SDL3_LIB TTF_INC TTF_LIB SDL3_A TTF_A
    if [ "$arch" = amd64 ]; then
        mkdir -p "$B/sdl3" "$B/ttf"
        if [ ! -f "$B/sdl3/x86_64-w64-mingw32/include/SDL3/SDL.h" ]; then
            curl -fsSL -o "$B/sdl3.tar.gz" \
                "https://github.com/libsdl-org/SDL/releases/download/$SDL3_TAG/SDL3-devel-${SDL3_TAG#release-}-mingw.tar.gz"
            tar xzf "$B/sdl3.tar.gz" -C "$B/sdl3" --strip-components=1
        fi
        if [ ! -f "$B/ttf/x86_64-w64-mingw32/include/SDL3_ttf/SDL_ttf.h" ]; then
            curl -fsSL -o "$B/ttf.tar.gz" \
                "https://github.com/libsdl-org/SDL_ttf/releases/download/$SDLTTF_TAG/SDL3_ttf-devel-${SDLTTF_TAG#release-}-mingw.tar.gz"
            tar xzf "$B/ttf.tar.gz" -C "$B/ttf" --strip-components=1
        fi
        local SDL3_H TTF_H
        SDL3_H=$(find "$B/sdl3" -type f -name SDL.h -path '*x86_64*' | head -1)
        TTF_H=$(find "$B/ttf" -type f -name SDL_ttf.h -path '*x86_64*' | head -1)
        SDL3_A=$(find "$B/sdl3" -type f -name 'libSDL3.dll.a' -path '*x86_64*' | head -1)
        TTF_A=$(find "$B/ttf" -type f -name 'libSDL3_ttf.dll.a' -path '*x86_64*' | head -1)
        [ -n "$SDL3_H" ] && [ -n "$TTF_H" ] && [ -n "$SDL3_A" ] && [ -n "$TTF_A" ] \
            || { echo "[cross] 未找到 mingw x86_64 头/库" >&2; exit 1; }
        SDL3_INC=$(dirname "$(dirname "$SDL3_H")")
        TTF_INC=$(dirname "$(dirname "$TTF_H")")
        SDL3_LIB=$(dirname "$SDL3_A"); TTF_LIB=$(dirname "$TTF_A")
    else
        mkdir -p "$B/sdl3" "$B/ttf"
        if [ ! -f "$B/sdl3/SDL3-3.4.20/include/SDL3/SDL.h" ]; then
            curl -fsSL -o "$B/sdl3.zip" \
                "https://github.com/libsdl-org/SDL/releases/download/$SDL3_TAG/SDL3-devel-${SDL3_TAG#release-}-VC.zip"
            unzip -q -o "$B/sdl3.zip" -d "$B/sdl3"
        fi
        if [ ! -f "$B/ttf/SDL3_ttf-3.2.2/include/SDL3_ttf/SDL_ttf.h" ]; then
            curl -fsSL -o "$B/ttf.zip" \
                "https://github.com/libsdl-org/SDL_ttf/releases/download/$SDLTTF_TAG/SDL3_ttf-devel-${SDLTTF_TAG#release-}-VC.zip"
            unzip -q -o "$B/ttf.zip" -d "$B/ttf"
        fi
        SDL3_INC="$B/sdl3/SDL3-3.4.20/include"; TTF_INC="$B/ttf/SDL3_ttf-3.2.2/include"
        SDL3_LIB="$B/sdl3/SDL3-3.4.20/lib/arm64"; TTF_LIB="$B/ttf/SDL3_ttf-3.2.2/lib/arm64"
        SDL3_A="$SDL3_LIB/SDL3.lib"; TTF_A="$TTF_LIB/SDL3_ttf.lib"
        [ -f "$SDL3_A" ] && [ -f "$TTF_A" ] || { echo "[cross] 未找到 VC.zip arm64 库" >&2; exit 1; }
    fi
    cp "$SDL3_A" "$B/libs/libSDL3.a"
    cp "$TTF_A" "$B/libs/libSDL3_ttf.a"
    cp "$SDL3_LIB/../bin/SDL3.dll" "$DIST/SDL3-windows-$arch.dll" 2>/dev/null \
        || cp "$SDL3_LIB/SDL3.dll" "$DIST/SDL3-windows-$arch.dll"
    cp "$TTF_LIB/../bin/SDL3_ttf.dll" "$DIST/SDL3_ttf-windows-$arch.dll" 2>/dev/null \
        || cp "$TTF_LIB/SDL3_ttf.dll" "$DIST/SDL3_ttf-windows-$arch.dll"

    fetch_zlib_src
    cmake -S "$WORK/zlib-src" -B "$B/zlib-build" -DCMAKE_TOOLCHAIN_FILE="$TC" \
        -DBUILD_SHARED_LIBS=OFF -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
    cmake --build "$B/zlib-build" --target zlibstatic -j4 >/dev/null
    [ -f "$B/zlib-build/libzlibstatic.a" ] && cp "$B/zlib-build/libzlibstatic.a" "$B/zlib-build/libz.a"

    say "编 noui shim + GPU 空桩 (windows/$arch)"
    build_shim "$B" "$ZIG cc --target=$target" "$SDL3_INC" "$TTF_INC" "$WORK/zlib-src"
    make_gpu_stub "$B/libs/libnoui-gpu-shim.a" "$ZIG cc --target=$target" 0 "$ZIG ar rcs"

    make_no_ccwrap_zig "$B/ccwrap" "$target" "$B/libs" "$B/zlib-build"
    local out="$DIST/$(out_name "windows-$arch")"
    build_nocalc "$B/ccwrap" "$target" "$out"
    # Windows 链接器会顺带产出 .pdb。对齐 noview / nolang build-nolang action
    # 的 windows-pdb=false 语义：默认不发布调试符号，WINDOWS_PDB=true 才保留。
    if [ "${WINDOWS_PDB:-false}" != "true" ]; then
        rm -f "$DIST"/*.pdb
    fi
    file "$out"
}

# ── macOS arm64：原生 clang + brew SDL3 动态库 ─────────────────────────────
build_macos_arm64() {
    say "编 macOS/arm64 nocalc（原生 + brew SDL3）"
    local LLVM_PREFIX=${NOUI_LLVM_PREFIX:-/opt/homebrew/opt/llvm}
    local SDL3_PREFIX=${NOUI_SDL3_PREFIX:-/opt/homebrew/opt/sdl3}
    local TTF_PREFIX=${NOUI_SDL3_TTF_PREFIX:-/opt/homebrew/opt/sdl3_ttf}
    local B="$WORK/darwin-arm64"; mkdir -p "$B/libs"
    # shim（brew 头）
    "$LLVM_PREFIX/bin/clang" -c -O1 -I"$SDL3_PREFIX/include" -I"$TTF_PREFIX/include" \
        "$NOUI_DIR/src/shim/shim.c" -o "$B/shim.o"
    "$LLVM_PREFIX/bin/clang" -c -O1 -I"$NOUI_DIR/src/shim" \
        "$NOUI_DIR/src/shim/img_png.c" -o "$B/img_png.o"
    "$LLVM_PREFIX/bin/llvm-ar" rcs "$B/libs/libnoui-shim.a" "$B/shim.o" "$B/img_png.o"
    # GPU 空桩（Mach-O 带下划线）
    make_gpu_stub "$B/libs/libnoui-gpu-shim.a" "$LLVM_PREFIX/bin/clang" 1 "$LLVM_PREFIX/bin/llvm-ar rcs"
    # ccwrap（Apple clang 认 -x ir，不过滤；brew 动态库路径）
    cat > "$B/ccwrap" <<EOF
#!/bin/sh
exec "$LLVM_PREFIX/bin/clang" \\
  -L"$B/libs" -L"$SDL3_PREFIX/lib" -L"$TTF_PREFIX/lib" \\
  "\$@"
EOF
    chmod +x "$B/ccwrap"
    local out="$DIST/$(out_name darwin-arm64)"
    ( cd "$W" && NOUI_DIR="$NOUI_DIR" no build -cc "$B/ccwrap" -o "$out" nocalc )
    file "$out"
}

# ── macOS amd64：Apple clang -arch x86_64 + 源码静态库 ─────────────────────
build_macos_amd64() {
    say "编 macOS/amd64 nocalc（Apple clang -arch x86_64 + 源码静态库）"
    local B="$WORK/darwin-amd64"
    fetch_sdl3_src; fetch_sdlttf_src; fetch_zlib_src
    build_sdl_stack "$B" "" \
        -DCMAKE_OSX_ARCHITECTURES=x86_64 \
        -DCMAKE_C_COMPILER=/usr/bin/clang -DCMAKE_CXX_COMPILER=/usr/bin/clang++
    mkdir -p "$B/libs"
    /usr/bin/clang -arch x86_64 -c -O1 \
        -I"$WORK/sdl3-src/include" -I"$WORK/sdlttf-src/include" \
        "$NOUI_DIR/src/shim/shim.c" -o "$B/shim.o"
    /usr/bin/clang -arch x86_64 -c -O1 -I"$NOUI_DIR/src/shim" \
        -I"$WORK/zlib-src" -I"$B/zlib-build" \
        "$NOUI_DIR/src/shim/img_png.c" -o "$B/img_png.o"
    /usr/bin/libtool -static -o "$B/libs/libnoui-shim.a" "$B/shim.o" "$B/img_png.o"
    # GPU 空桩（Mach-O 带下划线）
    make_gpu_stub "$B/libs/libnoui-gpu-shim.a" "/usr/bin/clang -arch x86_64" 1 "/usr/bin/ar rcs"
    cat > "$B/ccwrap" <<EOF
#!/bin/sh
exec /usr/bin/clang -arch x86_64 \\
  -L"$B/libs" -L"$B/sdl3-build" -L"$B/ttf-build" \\
  -L"$B/ttf-build/external/freetype" -L"$B/ttf-build/external/harfbuzz" \\
  -L"$B/zlib-build" \\
  "\$@" $MAC_FRAMEWORKS
EOF
    chmod +x "$B/ccwrap"
    local out="$DIST/$(out_name darwin-amd64)"
    ( cd "$W" && NOUI_DIR="$NOUI_DIR" no build -cc "$B/ccwrap" -target x86_64-macos-gnu \
        -o "$out" nocalc )
    file "$out"
}

usage() {
    echo "用法: build-cross.sh <version> [all|darwin-arm64|darwin-amd64|linux-amd64|linux-arm64|windows-amd64|windows-arm64]"
    exit 2
}
[ $# -ge 1 ] || usage

case "$WHAT" in
    all)
        build_macos_arm64; build_macos_amd64
        build_linux amd64; build_linux arm64
        build_windows amd64; build_windows arm64;;
    darwin-arm64)   build_macos_arm64;;
    darwin-amd64)   build_macos_amd64;;
    linux-amd64)    build_linux amd64;;
    linux-arm64)    build_linux arm64;;
    windows-amd64)  build_windows amd64;;
    windows-arm64)  build_windows arm64;;
    *)              usage;;
esac

say "完成，产物："
ls -lh "$DIST"/nocalc-* 2>/dev/null || true
