# 小红书比例截图 · macOS 菜单栏与 DeepSeek Harness

这个工具用来把网页、文档或聊天里的图文直接截成适合小红书发布的 **3:4 竖图**。框选时就锁定比例，截完可以直接上传，省去事后裁图和调整比例的步骤。

从 Mac 顶部菜单栏、全局快捷键或 DeepSeek Harness 打开固定比例框选。松手后可以直接拖动固定比例选区内的任意位置。要滚动下面的网页，按住空格再滚动，松开空格继续拖框。也可点「滚动页面」切换模式。点「截图」或按 Enter 保存 PNG 到桌面并复制到剪贴板，按 Esc 取消。

支持 3:4 小红书（默认）、1:1、4:3、9:16 和 16:9。PNG 保留框选区域的原始像素，边缘仅裁去对齐比例所需的像素。需要更高像素尺寸时，可扩大框选区域，或先放大页面内容再截图。

**长截图（macOS 14+）**：选择「长截图」后自由框选，点「开始长截图」，在固定框内缓慢向上或向下滚动。保留相邻画面的重叠，选区旁会实时显示拼接预览和已拼接高度。录制中点「移动选区」可暂停，调整后点「继续拼接」。已有长图时可上下挪框，并保留重叠内容；改变横向位置时，可以保存已有长图后再重新框选。拼好后点「保存长图」。长图按选区宽度输出 PNG，不锁定 3:4。

## Mac 菜单栏

需要 macOS 和 Xcode 命令行工具（`xcode-select --install`）。克隆仓库后，在仓库根目录运行：

```sh
./macos/enable-local-signing.sh
./macos/build.sh
open "$HOME/Applications/小红书比例截图.app"
```

点顶部菜单栏的「小红书比例截图」选择比例。截图后，右下角默认显示 2 秒可拖拽缩略图，鼠标悬停会暂停关闭。应用运行时，在任意 App 按 **⌃4** 可直接进入 3:4 小红书截图。菜单栏「小红书比例截图 → 设置」可录入自定义全局快捷键、选择或输入默认宽高比，并调整声音与预览时长，即时生效。默认仍为 Ctrl + 4 和 3:4。首次使用时按 macOS 提示授予屏幕录制权限。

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

安装后重开 Harness，点击左侧底部的「📸 小红书比例截图」或使用输入框旁的截图按钮。可选择预设比例，也可输入自定义宽高比，选项会记住。首次截图时，按系统提示给 Harness 屏幕录制权限。截图在本机生成，不会自动加到对话，也不会上传。

插件参考了 [dsh-screenshot-macos](https://github.com/zhaoyanbo1/dsh-screenshot-macos) 的 Harness 插槽和宿主路由接入方式。

长截图的实时拼接预览参考了 [PinTool](https://github.com/jayson-sheyue/PinTool) 和 [ScrollShot](https://github.com/saviour2048/scrollshot-app) 的交互。
