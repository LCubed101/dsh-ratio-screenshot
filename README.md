# 📸 小红书比例截图

**网页、文档、聊天，直接截成 3:4 竖图。**
从 macOS 菜单栏或 DeepSeek Harness 开始，省去发布前再裁一次图。

[Mac 菜单栏安装](#mac-菜单栏) · [DeepSeek Harness 安装](#deepseek-harness-插件) · [下载发行包](https://github.com/LCubed101/dsh-ratio-screenshot/releases/latest)

![固定 3:4 截图框和下方可移动的应用窗口示意](docs/fixed-frame.png)

## 固定一个框，截取两种结果

### 发小红书图文，用固定框截一张 3:4

按 **⌃4** 画框，再从上方的「比例」菜单切成 **3:4**，可以直接拖动框内微调位置。点 **固定框调窗口** 后，框留在原地，网页可以继续上下滚动，窗口也可以拖动和缩放。把标题和正文滚到框里，再点 **截图**。想继续移动框，点 **恢复拖框**。

![实录：保持 3:4 选区，让 GitHub 页面滚到合适位置](docs/fixed-frame-demo.gif)

### 截完整个列表，用长截图拼成一张

在 **macOS 14+** 选择 **长截图** 后自由框选，也可以在已有选区上方的 **比例** 菜单直接切成 **长截图**，再点 **开始长截图**。在框里向上或向下滚动，旁边会实时显示已拼接的长图。需要换位置时，点 **移动选区** 暂停，调整后再继续拼接。完成后点 **保存长图**。

![实录：滚动列表，旁边同步显示长截图预览](docs/scroll-capture-demo.gif)

PNG 保存到桌面并复制到剪贴板。Mac 菜单栏版和 Harness 截图后都可把右下角预览直接拖进对话框。Harness 也可以点输入框旁的 **最近截图** 添加到对话草稿。

默认使用 **自由比例**，需要时可切到 **3:4**，也支持 **1:1、4:3、9:16、16:9** 和自定义比例。3:4 的小红书图文推荐尺寸为 **1080 × 1440 px**。

**自由比例**可以随意画框，松手后拖四角改变宽高，拖框内移动整个选区，按 Enter 以原生像素保存 PNG。框好后，选区上方的 **比例** 菜单可切换 3:4、1:1、4:3、9:16、16:9 或自由比例，无需重新框选。

## Mac 菜单栏

需要 macOS 和 Xcode 命令行工具（`xcode-select --install`）。克隆仓库后，在仓库根目录运行：

```sh
./macos/enable-local-signing.sh
./macos/build.sh
open "$HOME/Applications/小红书比例截图.app"
```

点顶部菜单栏的「小红书比例截图」选择比例。截图后，右下角默认显示 3 秒可拖拽缩略图，鼠标悬停会暂停关闭。应用运行时，在任意 App 按 **⌃4** 可直接进入自由框选。菜单栏「小红书比例截图 → 设置」可录入自定义全局快捷键、选择或输入默认宽高比，并调整声音与预览时长，即时生效。默认快捷键为 Ctrl + 4，默认比例为自由比例。菜单栏「最近一张截图」可以复制图片或重新打开拖拽预览。首次使用时按 macOS 提示授予屏幕录制权限。

### 更新与录屏权限

本机构建前运行一次 `./macos/enable-local-signing.sh`，创建仅供这个应用使用的签名身份。之后继续运行 `./macos/build.sh` 即可复用该身份。已安装临时签名版时，先将旧应用移到其他目录，再安装稳定签名版并授权录屏。这是一次签名身份迁移。

使用 Apple 签名的发布环境可在构建时设置 `MACOS_SIGN_IDENTITY`。发布更新时保留同一个 Bundle ID 和签名身份。

## DeepSeek Harness 插件

需要 macOS、DeepSeek Harness 图形桌面客户端 0.2.2-rc.3 或更新版本，以及 Xcode 命令行工具（`xcode-select --install`）。

在 Harness 打开「插件 → 添加插件 → 安装第三方插件」，填入：

```text
github:LCubed101/dsh-ratio-screenshot
```

也可以用本地插件目录的绝对路径安装，或通过 CLI 安装：

```sh
dsh plugin --profile desktop add github:LCubed101/dsh-ratio-screenshot
```

安装后重开 Harness，从左侧底部打开「📸 小红书比例截图」，或点输入框旁的「截图」。比例会记住，首次使用时按系统提示授予屏幕录制权限。截图在本机生成，点击输入框旁的「最近截图」可把最新一张添加到当前草稿。

插件参考了 [dsh-screenshot-macos](https://github.com/zhaoyanbo1/dsh-screenshot-macos) 的 Harness 插槽和宿主路由接入方式。

长截图的实时拼接预览参考了 [PinTool](https://github.com/jayson-sheyue/PinTool) 和 [ScrollShot](https://github.com/saviour2048/scrollshot-app) 的交互。
