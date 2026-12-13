<p align="center"><img src="Resources/AgentBar.png" width="124" alt="AgentBar"></p>
<h1 align="center">AgentBar</h1>
<p align="center">macOS 左侧 AI 应用栏 · Swift / AppKit · macOS 15+</p>

把常用的 AI 应用放到指定屏幕的左侧。处理文档时，可以直接看见哪个应用需要确认、还剩多少额度、服务是否可达。单击图标切换，重复单击最小化当前窗口或隐藏应用。

## 使用

- **排列与切换**　拖动图标排序。右键管理应用、选择显示器、重新检测网络或设置登录启动。AgentBar 本身不占用原生 Dock 图标，其他应用是否出现在 Dock 由各自控制。
- **左侧标记**　白点表示运行中，蓝线表示当前应用，红色表示连接异常。网络探测仅判断服务入口是否可达，不能验证账号能否调用模型。
- **提醒**　右上角显示应用已有的角标。识别到新的待确认事件时，图标短暂跳动。点击回到对应应用处理。
- **右侧额度**　柱高优先取五小时剩余额度，缺失时回退到周额度。周剩余 ≥50% 为绿，20–49% 为黄，低于 20% 为红。只有短时数据时用灰色。悬停可查看数值。
- **文件转交**　将本地文件拖到支持的图标并稍停，切到应用后继续拖至输入框。也可以在图标上松手，用 60 秒内有效的暂存卡片再拖一次。用户自行确认发送。

| 能力 | ChatGPT / Codex | Antigravity | Gemini | 其他应用 |
| --- | --- | --- | --- | --- |
| 启动、切换、原生角标 | 支持 | 支持 | 支持 | 支持 |
| 网络提示 | ChatGPT 入口 | Google Cloud Code 入口 | Gemini 入口 | 通用联网检测 |
| 确认请求跳动 | 本地日志 | 本地会话摘要 | — | — |
| 剩余额度 | 单柱 | 上方 Gemini，下方第三方模型 | — | — |
| 文件转交 | 支持 | 支持 | 支持 | — |

额度需要 Cockpit Tools 已在本机生成匹配的记录。没有本地数据时，基础启动与切换功能仍可用。ChatGPT 按 Codex 桌面应用的包标识匹配。

## 本地构建

使用 macOS 15 或更高版本，安装带 Swift 6 工具链的完整 Xcode 并选中其开发者目录。项目只依赖系统框架与 SQLite。以下命令在仓库根目录运行。

```sh
swift test
./Scripts/build-app.sh
open dist/AgentBar.app
```

构建脚本生成本机架构的应用、全套图标和本地临时签名。安装时先退出运行中的旧版本，将构建结果复制到固定的 Applications 目录，再从该位置启动并设置登录启动。不要同时启动两份副本。

升级已有安装时，若之前使用自定义标识，请沿用该安装的标识，以便读取原来的偏好设置。旧应用仍叫 LeftBar 时将下面的路径换成旧应用路径。

```sh
installed="$HOME/Applications/AgentBar.app"
id=$(plutil -extract CFBundleIdentifier raw "$installed/Contents/Info.plist") &&
  BUNDLE_ID="$id" ./Scripts/build-app.sh
```

若需使用已有签名身份，可通过环境变量 `SIGN_IDENTITY` 指定。本地临时签名没有经过 Apple 公证。重建后系统可能要求重新授权辅助功能。只在需要最小化特定窗口或获取额外角标时授权。

## 开发与维护

- [架构、数据来源与隐私](docs/architecture.md)
- [同类产品对比与创新性评估](docs/positioning.md)
- [开发约定与回归测试](CONTRIBUTING.md)
- [版本变化](CHANGELOG.md)

本仓库用于私有开发。未授予开源分发许可。
