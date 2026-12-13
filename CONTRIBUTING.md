# 开发约定

使用功能分支，提交时说明受影响的功能及验证方式。修改监控适配器时，优先增加合成测试数据，覆盖缺失、过期和格式不匹配等情况。

## 提交前

```sh
swift format format --in-place --recursive Sources Tests Tools
./Scripts/check.sh
git diff --check
```

图标的源文件为 Tools/Icon.swift。修改图标后同步更新预览图。

```sh
swift Tools/Icon.swift .build/AgentBar.iconset
cp .build/AgentBar.iconset/icon_128x128@2x.png Resources/AgentBar.png
```

本地运行 Scripts/check.sh 可执行全部测试与打包检查。仓库附有[可选的 GitHub Actions 模板](docs/examples/macos-ci.yml)，默认未启用。启用时用具备工作流权限的账号将模板复制到 .github/workflows/ci.yml 后提交，之后可手动触发或在向 main 发起合并请求时运行。不要把本地签名证书、个人路径、数据库或真实会话放进测试样例。构建产物保留在 dist 和 .build。

## 桌面回归检查

1. 从固定安装位置启动，检查应用名与图标，核对辅助功能已授权和未授权两种情况下的切换行为。
2. 切换显示器、拖动排序、重启，核对原来的顺序及显示位置。
3. 有额度、无额度、断网及恢复后，分别检查提示。确认图标只在出现新的待确认事件时跳动。
4. 用无敏感信息的测试文件验证悬停切换和暂存超时，确认不会自动发送。
5. 验证休眠唤醒后只有一个定时器，登录启动条目只指向一个安装位置。
