# nocalc

用 [Nolang](https://github.com/lizongying/nolang) + [noui](https://github.com/lizongying/noui) 实现的顺序计算器。

## 特点

- **不做运算符优先级**：和传统计算器一样从左到右结算，`2 + 3 × 4 = 20`。
- **括号只在有歧义时加**：只有「左侧顶层是 `+ / -`、当前是 `× / ÷`」才给左侧加括号，
  例如 `2 + 3 × 4` 显示为 `(2 + 3) × 4`；`2 × 3 + 4` 直接显示为 `2 × 3 + 4`。
- **结果靠右对齐**：展示区分两行，上面是算式、下面是带 `=` 前缀的结果（如 `= 20`），
  两行都右对齐、文本右边界落在同一条竖线上；两行右端各有一个底色透明的复制图标
  （上：复制算式，下：复制结果），也可以按 `Ctrl/Cmd+C` 复制结果。
  超过一屏（38 字）的文本会裁剪到显示区内，可按住展示区左右拖拽或滚轮横向滑动查看被隐藏的部分；
  复制仍然复制完整内容。
- **浮点显示**：结果统一四舍五入到 12 位小数，`0.1 + 0.2` 显示 `0.3`，不会露出 `0.30000000000000004`。
- **键盘可用**：数字、`+ - * /`、`.`、`Enter/=`、`Backspace`、`Esc`；`C` 全清，`S` 切换正负号。
- **三个清除键**：顶排「全清」清掉全部状态；「清除」每次清掉一个 token：右操作数 →
  运算符 → 左操作数（`12+23+34` → `12+23+` → `12+23` → `12+` → `12` → `0`）；
  「清尾」每次退一格：右操作数末位 → 运算符 → 左操作数末位
  （`12+23+34` → `12+23+3` → `12+23+` → `12+23` → `12+2` → `12+` → `12`）。
  到达完成态后继续按仍然逐格回退，不会一次清到头。底排 `±` 在 `=` 左边。
- **按钮布局**：四列按钮宽 88px、间距 10px，整行在窗口内居中；展示区与按钮区同宽同边界，右端复制图标也跟着内缩对齐。
- **窗口固定尺寸**：406×480，禁止拖拽缩放（window-ext 关掉 `WE-F-RES`）。
- **标题与光标**：窗口标题就是「计算器」，有提示时形如「计算器 · 已复制算式」（状态只在标题栏显示）；
  鼠标移到按钮或复制图标上变成系统小手，空白处恢复箭头。
- **应用图标（跨平台）**：窗口标题栏、任务栏、macOS Dock、Linux 窗口管理器都显示统一的计算器图标。
  图标在编译期嵌入可执行文件（单文件分发，不依赖外部资源），用 SDL3 的 `SDL_SetWindowIcon` 设置；
  Windows 用 `.ico`、macOS 用 `.icns`、Linux 用 hicolor PNG，源文件与生成脚本见 `nocalc/assets/icon/`。
- 除零时算式行显示 `1 ÷ 0`，结果行显示 `= 错误`（红），不会把错误结果当成正常结果。

## 结构

```
nocalc/
├── run.sh                 # 构建并运行 GUI（自动设置 SDL 动态库路径）
├── workspace.noml         # 登记同名包
├── .workspace.noml        # 本地 noui 路径覆盖（默认 ../noui/noui）
├── nocalc/
│   ├── main.no            # noui 界面 + 事件循环 + 计算器状态机
│   ├── lib.no             # 导出 calc 模块符号
│   ├── package.noml       # 声明 noui 依赖
│   ├── ccwrap.sh          # 注入 SDL3 / noui shim 的 -I/-L
│   ├── src/calc.no        # 纯逻辑：顺序求值、括号渲染、输入编辑
│   ├── tests/calc.no      # 核心语义测试
│   └── assets/icon/       # 应用图标源与各平台格式（见下）
└── .agents/               # rules / skills / plans / specs
```

### 应用图标资源

`nocalc/assets/icon/` 存放图标源与各平台格式：

| 文件 | 用途 |
| --- | --- |
| `icon.svg` | 矢量源文件（改图标从这里开始） |
| `icon.png` / `icon-{16,32,48,64,128,256}.png` | 通用 PNG 与各尺寸 |
| `icon.ico` | Windows 可执行文件 / 任务栏（内嵌 6 种尺寸） |
| `icon.icns` | macOS App / Dock |
| `icon.bmp` | 编译期嵌入 main.no 的 64×64 BMP，供 SDL_SetWindowIcon 运行时加载 |
| `hicolor/<尺寸>/apps/nocalc.png` | Linux freedesktop hicolor 图标主题 |
| `nocalc.desktop` | Linux 桌面入口 |

从 SVG 重新生成全部图标：

```sh
cd nocalc/assets/icon
magick -background none -depth 8 icon.svg -resize 512x512 PNG32:icon.png
for s in 16 32 48 64 128 256; do
  magick icon.png -resize "${s}x${s}" -define png:color-type=6 "icon-${s}.png"
done
magick icon-{16,32,48,64,128,256}.png -define icon:auto-resize=256,128,64,48,32,16 icon.ico
magick icon.png -background '#1d2130' -alpha remove -alpha off -resize 64x64 -depth 24 BMP3:icon.bmp
mkdir -p icon.iconset
cp icon-16.png icon.iconset/icon_16x16.png; cp icon-32.png icon.iconset/icon_16x16@2x.png
cp icon-32.png icon.iconset/icon_32x32.png; cp icon-64.png icon.iconset/icon_32x32@2x.png
cp icon-128.png icon.iconset/icon_128x128.png; cp icon-256.png icon.iconset/icon_128x128@2x.png
cp icon-256.png icon.iconset/icon_256x256.png; cp icon.png icon.iconset/icon_256x256@2x.png
iconutil -c icns icon.iconset -o icon.icns
```

运行时只需 `icon.bmp`：它被 `#{embed='nocalc/assets/icon/icon.bmp'}` 编进二进制，
启动时写到系统临时目录交给 SDL 加载后立即删除，因此发布单个可执行文件即可，无需附带图标文件。

## 依赖

- `no` 编译器（`no version` 可用）。
- noui 的 C shim：本机 noui 仓库需先执行 `./build-shims.sh`，默认按同级目录
  `../noui/noui/dist` 查找；也可用 `NOUI_DIR=<noui 包目录>` 覆盖。
- macOS：`brew install llvm sdl3 sdl3_ttf`。

`nocalc/package.noml` 声明了 nohub 依赖
`noui@github.com/lizongying/nolang:v0.4.56`；本地开发时 `.workspace.noml`
把 `noui` 指到同级 noui 仓库，避免每次拉取 AST 包。

## 快速开始

```sh
# 首次使用：先构建 noui shim
cd ../noui/noui && ./build-shims.sh && cd -

# 构建并运行计算器
./run.sh
```

只构建：

```sh
no build -cc ./nocalc/ccwrap.sh -o tmp/nocalc nocalc
```

## 测试

```sh
no test nocalc/tests
```

核心测试覆盖：顺序求值 `2+3*4=20`、优先级歧义才加括号、同级运算不加括号、
负数操作数、除零、数字/小数点/正负号/退格的输入编辑。

界面层还有两个可选的构建期自检开关（默认关闭）：

```sh
# 打印布局矩形 + 窗口图标设置结果（ICON ok=1 retry=N 表示图标已生效；
# dummy 视频驱动没有真实窗口，SetWindowIcon 恒返回 0，ICON ok=0 属正常，真实桌面环境会成功）
no build -cc ./nocalc/ccwrap.sh -ld-DEBUG-LAYOUT=1 -o tmp/layout nocalc

# 注入按键 / 鼠标，端到端验证顺序求值、按需括号 + 复制
# （1: 2+3*4，2: 2+(-3)，3: 1/0，4: 未按等号复制，5: 点结果行复制图标，
#   6: 点算式行复制图标，7: 2+3×4+5×6 多步括号与 expr-op 跟踪，
#   8: 12+23+34 →(清尾) 12+23+3 →(清尾) 12+23+ →(清除) 12+23+ →(清除) 12+23
#       →(清除) 12+ →(清除) 12 →(清尾) 1 →(清尾) 0，最后 5 = 验证仍能输入，
#   9: 鼠标 hover 按钮 / 空白处，验证小手光标切换，
#   10: 完成态继续清尾 12+23 →(清尾) 12+2 →(清尾) 12+ →(清尾) 12，
#   11: 超长算式裁剪 + 拖拽横向滚动，12: 0.1 + 0.2 = 0.3）
no build -cc ./nocalc/ccwrap.sh -ld-SELFTEST=1 -o tmp/selftest nocalc
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy NOUI_MAX_FRAMES=20 ./tmp/selftest
```

## CI 说明

nocalc 是 GUI（noui + SDL3/SDL3_ttf + C shim），不是纯 Nolang 程序，不能用
`build-nolang` action 直接交叉。两个 workflow 都在 macOS runner 上跑：

- `.github/workflows/test.yml`：分支 / PR 触发。跑纯逻辑单测 + macOS 原生 GUI 构建
  + 端到端 SELFTEST 冒烟（1/7/8/10/11/12）。检出 noui 源码到 `noui-src` 并改写
  `.workspace.noml` 指向它，再 `noui-src/build-shims.sh` 生成 C shim。
- `.github/workflows/release.yml`：tag `v*` 或手动触发。`scripts/build-cross.sh`
  产出 6 平台二进制（darwin/linux/windows × amd64/arm64）——darwin/arm64 用 Apple
  clang 原生编，其余平台用 zig 交叉 SDL3/SDL3_ttf/zlib 静态库 + noui C shim。
  nocalc 始终走软件后端（GPU 不执行），GPU shim 用空桩满足链接（符号下划线按
  Mach-O/ELF/COFF 区分）。产物含 6 平台二进制 + Windows 运行时 DLL + AST 包 + checksums。

两个 workflow 都固定编译器 `v0.4.60`、noui `v0.1.13`，与 `package.noml` 对齐，
保证同一 tag 的产物可复现。`build-cross.sh` 也可本地手动跑：

```sh
# 需先装 zig / cmake / llvm / sdl3 / sdl3_ttf，并让 NOUI_DIR 指向 noui 包
NOUI_DIR=../noui/noui ./scripts/build-cross.sh 0.1.0 all   # 或单个平台 linux-amd64 等
```
