# nocalc

用 [Nolang](https://github.com/lizongying/nolang) + [noui](https://github.com/lizongying/noui) 实现的顺序计算器。

> 从 Release 下载的 macOS 二进制首次打开会触发系统安全拦截，处理方法见下文
> 「macOS 下载版：首次打开与安全提示」。

## 安装

### 用 `no` 安装（推荐，支持 macOS / Linux / Windows Git Bash）

先安装 `no` 编译器，一键脚本会自动下载最新的 `no` 到 `$HOME/.local/bin`：

```sh
curl -fsSL https://raw.githubusercontent.com/lizongying/nolang/main/install.sh | sh
```

若 `$HOME/.local/bin` 不在 `PATH`，先加入：

```sh
export PATH="$HOME/.local/bin:$PATH"
```

用 `no version` 验证安装成功，然后安装 nocalc 的可执行文件：

```sh
no install nocalc@github.com/lizongying/nocalc
```

安装后终端里直接运行 `nocalc` 即可启动（二进制放在 `~/no/bin` 并创建软链接）。

版本列表与更多信息见 nohub 页面：
<https://lizongying.github.io/nohub/?package=nocalc@github.com/lizongying/nocalc>

### 从 GitHub Releases 下载

也可以直接到 [Releases 页面](https://github.com/lizongying/nocalc/releases) 下载对应平台的独立可执行文件，
解压（如有）后运行即可。macOS 用户首次打开前请先阅读下方的安全提示。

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
- **窗口固定尺寸**：406×480，禁止拖拽缩放。
- **标题与光标**：窗口标题就是「计算器」，有提示时形如「计算器 · 已复制算式」（状态只在标题栏显示）；
  鼠标移到按钮或复制图标上变成系统小手，空白处恢复箭头。
- **应用图标（跨平台）**：窗口标题栏、任务栏、macOS Dock、Linux 窗口管理器都显示统一的计算器图标。
- 除零时算式行显示 `1 ÷ 0`，结果行显示 `= 错误`（红），不会把错误结果当成正常结果。

## macOS 下载版：首次打开与安全提示

Release 里提供的是**未签名、未公证的独立可执行文件**（`nocalc-darwin-arm64-vX.Y.Z` /
`nocalc-darwin-amd64-vX.Y.Z`），不是 `.app`，也没有 Apple 开发者签名与公证。
从浏览器下载后 macOS 会给文件打上隔离属性 `com.apple.quarantine`，Gatekeeper 因此拦截，
常见表现为：

- 「无法打开，因为来自身份不明的开发者」
- 「无法打开，因为 Apple 无法检查其是否包含恶意软件」
- 「已损坏，无法打开。你应该将它移到废纸篓」

下面任选一种方法即可正常打开，**只需处理一次**（重新下载会重新加上隔离属性，需要再来一遍）。

### 0. 先选对架构

Release 有两个 macOS 文件，先确认本机芯片：

```sh
uname -m   # arm64 = Apple Silicon；x86_64 = Intel
```

- Apple Silicon（M 系列）→ `nocalc-darwin-arm64-vX.Y.Z`（原生，推荐）
- Intel → `nocalc-darwin-amd64-vX.Y.Z`
- Apple Silicon 也能跑 amd64 版（经 Rosetta 2），但优先用 arm64。

### 方法一（推荐）：终端去掉隔离属性后直接运行

```sh
cd ~/Downloads
# 文件名按实际下载的版本替换
chmod +x nocalc-darwin-arm64-vX.Y.Z
xattr -d com.apple.quarantine nocalc-darwin-arm64-vX.Y.Z
./nocalc-darwin-arm64-vX.Y.Z
```

- `xattr -d` 若报 `No such xattr: com.apple.quarantine`，说明文件没被隔离，直接运行即可。
- 也可以对下载目录一次性清除：`xattr -cr ~/Downloads`（会清掉该目录所有文件的隔离属性，注意范围）。
- 窗口出现即启动成功；终端保持打开，关闭终端会同时关闭计算器。

### 方法二：系统设置里「仍要打开」

1. 先在 Finder 里双击该文件一次（会弹出被拦截的提示，此时系统才会记录）。
2. 打开**系统设置 → 隐私与安全性**，向下找到类似
   「`nocalc-darwin-...` 被阻止，因为来自身份不明的开发者」的提示。
3. 点**仍要打开（Open Anyway）**，在二次确认框里再点一次**打开**。
4. 之后再用 Finder 双击或终端运行就不会被拦。

> macOS 版本差异：Ventura 及以后在「隐私与安全性」；更早版本在「安全性与隐私 → 通用」。

### 方法三：Finder 右键打开

在 Finder 中**右键（Control+点击）→ 打开 → 打开**。部分 macOS 版本对独立可执行文件
不显示该选项，此时用方法一或方法二。

### 常见报错

| 报错 | 原因 | 处理 |
| --- | --- | --- |
| 已损坏，无法打开 | 隔离属性导致，并非真的损坏 | 方法一 `xattr -d`，或方法二「仍要打开」 |
| 来自身份不明的开发者 | 未签名 / 未公证 | 同上 |
| `Permission denied` | 下载后没有执行位 | `chmod +x <文件>` |
| `bad CPU type in executable` | 架构选错 | 按 `uname -m` 换对应版本 |
| 每次打开都要重新处理 | 重新下载会重新加隔离属性 | 下载后先执行一次 `xattr -d` |

安全提示：以上操作请只对本项目 GitHub Releases 页面下载的官方产物执行。
第三方来源的同名文件请先核对校验和：

```sh
shasum -a 256 nocalc-darwin-arm64-vX.Y.Z
# 与 Release 的 checksums-sha256.txt 中对应行比对
```

## 参与开发

想从源码构建、运行测试、了解项目结构或 CI 配置，见 [CONTRIBUTING.md](CONTRIBUTING.md)。
