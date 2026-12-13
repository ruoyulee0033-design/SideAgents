# AgentBar 架构与数据边界

## 代码组织

| 路径 | 职责 |
| --- | --- |
| Package.swift | SwiftPM 可执行程序与 XCTest 目标 |
| Sources/AgentBar/AgentBarApp.swift | AppKit 入口与进程生命周期 |
| Sources/AgentBar/Launcher.swift | 悬浮面板、显示器、菜单、登录启动、窗口切换、状态调度 |
| Sources/AgentBar/LaunchTarget.swift | 应用标识与安装路径解析 |
| Sources/AgentBar/UI | 拖放、暂存卡片和角标绘制 |
| Sources/AgentBar/Monitoring | 额度、待确认事件、文件监听、网络可达性和角标读取 |
| Tests/AgentBarTests | 不接触真实账号的单元测试 |
| Resources / Tools | 应用元数据、预览图与可重复生成图标的 Swift 绘图源码 |
| Scripts / docs/examples | 本地打包、检查脚本和可选的 macOS CI 模板 |

## 运行机制

主线程处理窗口与控件。串行队列负责读取状态，文件变化后合并短时间内的重复事件，另有每 2 秒一次的轻量检查，处理日志轮换和文件替换。角标每 4 秒刷新。系统进入屏幕休眠时停止定时器、文件监听和网络检测任务，唤醒时重新读取。

- **待确认事件**　按运行中的 Codex 进程读取当天桌面日志的增量，匹配提问与权限通知。Antigravity 使用本地 conversation_summaries.db 中近期记录的等待步骤，按会话和步骤去重。两者都依赖上游内部格式，可能漏报。图标跳动不会接受或拒绝请求。
- **额度**　只读打开本机 .cockpit_tools 下的 SQLite 账户索引和额度记录，优先复用最近数据，检查数据库及 WAL 变化。超过一小时的样本不再参与新计算。读取账户标识用于匹配数据，无需输入 API 密钥。
- **角标**　优先动态调用 LaunchServices 的非公开接口，读取失败时尝试系统 lsappinfo 和已授权的辅助功能。系统升级可能改变行为，公开发行前需重新审查这些接口。
- **窗口与文件**　应用顺序、安装位置和显示器标识保存在本机 UserDefaults。缺少辅助功能授权时会退回隐藏应用。暂存卡保存本地文件 URL，最终附件由用户拖到选定会话。

## 网络与隐私

仅对正在运行的应用类别发起 HTTPS HEAD 请求。目标为 chatgpt.com、gemini.google.com、daily-cloudcode-pa.googleapis.com，其他应用共用 captive.apple.com 和备用 www.apple.com.cn。正常约 60 秒一次，首次失败约 3 秒后复核，连续失败后约每 10 秒重试。网络路径改变时重新检查。部分 4xx 响应仍能证明入口可达，代理或登录状态可能导致判断与实际使用不同。

请求不附带本地会话、文件内容、额度、账号或登录凭据。目标站点仍可看到常规连接元数据。日志和会话摘要可能含有敏感信息，读取限于本地处理。不要将真实日志、数据库、偏好、附件、签名材料或包含个人信息的截图提交到仓库。
