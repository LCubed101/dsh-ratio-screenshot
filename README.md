# 比例截图 · macOS 菜单栏与 DeepSeek Harness

从 Mac 顶部菜单栏、全局快捷键或 DeepSeek Harness 打开同样的固定比例框选。松开鼠标即生成 PNG，保存到桌面并复制到剪贴板。按 Esc 取消。

| 比例 | PNG 尺寸 |
| --- | --- |
| 3:4 小红书（默认） | 1080 × 1440 |
| 1:1 | 1080 × 1080 |
| 4:3 | 1440 × 1080 |
| 9:16 | 1080 × 1920 |
| 16:9 | 1920 × 1080 |

## Mac 菜单栏

需要 macOS 和 Xcode 命令行工具（`xcode-select --install`）。克隆仓库后，在仓库根目录运行：

```sh
./macos/build.sh
open "$HOME/Applications/比例截图.app"
```

点顶部菜单栏的「截图」选择比例。应用运行时，在任意 App 按 **⌥⇧⌘4** 可直接进入 3:4 小红书截图。首次使用时按 macOS 提示授予屏幕录制权限。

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

安装后重开 Harness，点击左侧底部的「📸 比例截图」或使用输入框旁的截图按钮。首次截图时，按系统提示给 Harness 屏幕录制权限。截图在本机生成，不会自动加到对话，也不会上传。

插件参考了 [dsh-screenshot-macos](https://github.com/zhaoyanbo1/dsh-screenshot-macos) 的 Harness 插槽和宿主路由接入方式。
