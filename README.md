# 📸 小红书比例截图

**网页、文档、聊天，直接截成 3:4 竖图。**
从 macOS 菜单栏或 DeepSeek Harness 开始，省去发布前再裁一次图。

[Mac 菜单栏安装](#mac-菜单栏) · [DeepSeek Harness 安装](#deepseek-harness-插件) · [下载发行包](https://github.com/LCubed101/dsh-ratio-screenshot/releases/latest)

![小红书比例截图，3:4 竖图示意](docs/window-fit.png)

## 从一张 3:4 截图开始

按 **⌃4**，在网页、文档或聊天里拖出一个框。松手后直接拖动框内可微调位置。按住**空格**可滚动下面的网页，松手继续拖框。按 **Enter** 将 PNG 保存到桌面并复制到剪贴板，按 **Esc** 取消。

| 想截什么 | 怎么操作 |
| --- | --- |
| 一段正文或聊天 | 框住内容，按 **Enter**。边缘只裁掉对齐宽高比所需的像素，保留原生清晰度。 |
| 固定框，自己调窗口 | 点 **固定框调窗口**。框留在原地，可拖动窗口、拉边缘或滚动页面。调好后点 **截图**，也可点 **恢复拖框**。手动调整无需辅助功能权限。 |
| 一整个浏览器或 App 窗口 | 框选后点 **窗口贴合**，再点击目标窗口。真实窗口会移到选区并按选区大小调整，支持响应式布局的内容会随窗口重新排版。按 Enter 保存。选择 3:4 时输出 **1080 × 1440 px**。 |
| 一整段要滚动的内容 | 在 macOS 14+ 选 **长截图**，自由框选后点 **开始长截图**，在框内缓慢上下滚动。可以查看实时拼接、暂停移动选区，再继续或保存。 |

默认比例为 **3:4**，也支持 **1:1、4:3、9:16、16:9** 和自定义比例。3:4 的小红书图文推荐尺寸为 **1080 × 1440 px**。窗口贴合需要额外开启 macOS「系统设置 → 隐私与安全性 → 辅助功能」。有最小尺寸的窗口需要画大一点，全屏窗口请先退出全屏。

## Mac 菜单栏

需要 macOS 和 Xcode 命令行工具（`xcode-select --install`）。克隆仓库后，在仓库根目录运行：

```sh
./macos/enable-local-signing.sh
./macos/build.sh
open "$HOME/Applications/小红书比例截图.app"
```

点顶部菜单栏的「小红书比例截图」选择比例。截图后，右下角默认显示 2 秒可拖拽缩略图，鼠标悬停会暂停关闭。应用运行时，在任意 App 按 **⌃4** 可直接进入 3:4 小红书截图。菜单栏「小红书比例截图 → 设置」可录入自定义全局快捷键、选择或输入默认宽高比，并调整声音与预览时长，即时生效。默认仍为 Ctrl + 4 和 3:4。菜单栏「最近一张截图」可以复制图片或重新打开拖拽预览。首次使用时按 macOS 提示授予屏幕录制权限。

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
