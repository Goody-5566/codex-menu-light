# Codex 状态灯 · Codex Menu Light

一个 macOS 菜单栏小工具。它通过 Codex 的本地会话日志显示任务状态，无需配置 Hooks。

## 安装使用

1. 从 [Releases](../../releases) 下载 macOS ZIP，解压后把 **Codex 状态灯.app** 拖入「应用程序」。
2. 打开应用，菜单栏会出现三个灯。点击图标可查看正在运行的会话名称和各自的用时。

需要 macOS 13 或以上。安装包含 Apple 芯片和 Intel 两种架构的构建。发布包使用本地签名，未经 Apple 公证。首次启动若被 macOS 拦截，在确认来源后可以到「系统设置 → 隐私与安全性」查看是否有「仍要打开」选项。

| 指示灯 | 状态 |
| --- | --- |
| 🔴 红 | 至少一个会话已在本轮调用工具，并且本轮仍在运行 |
| 🟡 黄 | 有会话在思考或回复，没有会话符合红灯条件 |
| 🟢 绿 | 所有会话都已空闲 |
| 三灯都淡 | 暂时无法读取本地会话日志 |

运行中的会话按启动时间排序，每个会话独立计时。该轮结束后，对应的行会消失。新一轮从零开始计时。应用读取 `~/.codex/sessions` 和 `~/.codex/session_index.jsonl`。如果设置了 `CODEX_HOME`，它会从该目录查找这些文件。应用不发送日志或统计数据。

## 从源码构建

需要安装带 Swift 6 工具链的 Xcode 或 Command Line Tools。

```sh
./scripts/test.sh
./scripts/build.sh
open 'dist/Codex 状态灯.app'
```

构建脚本同时生成通用 App 和 ZIP，输出位于 `dist/`。

## 许可证

[MIT](LICENSE)
