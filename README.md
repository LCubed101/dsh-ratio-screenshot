# 比例截图 · DeepSeek Harness 插件

在 Harness 输入框旁选比例、点「截图」，拖动框选桌面。松开鼠标即生成 PNG，保存到桌面并复制到剪贴板。按 Esc 取消。

| 比例 | PNG 尺寸 |
| --- | --- |
| 3:4 小红书（默认） | 1080 × 1440 |
| 1:1 | 1080 × 1080 |
| 4:3 | 1440 × 1080 |
| 9:16 | 1080 × 1920 |
| 16:9 | 1920 × 1080 |

## 安装

需要 macOS、DeepSeek Harness 图形桌面客户端 0.2.2-rc.3 或更新版本，以及 Xcode 命令行工具（`xcode-select --install`）。

在 Harness 打开「插件 → 添加插件 → 安装第三方插件」，填入：

```text
github:LCubed101/dsh-ratio-screenshot
```

也可以用本地插件目录的绝对路径安装，或通过 CLI 安装：

```sh
dsh plugin --profile desktop add github:LCubed101/dsh-ratio-screenshot
```

安装后重开 Harness。首次截图时，按系统提示给 Harness 屏幕录制权限。截图在本机生成，不会自动加到对话，也不会上传。

插件参考了 [dsh-screenshot-macos](https://github.com/zhaoyanbo1/dsh-screenshot-macos) 的 Harness 插槽和宿主路由接入方式。
