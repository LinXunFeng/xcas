# xcas-release

在 xcas 仓库中打开 Codex，直接发送以下消息即可开始发版引导。

```text
$xcas-release
```

Codex 会先只读检查当前版本和待发布变更，建议是否发版及下一版本号。确认版本并授权后，才会修改代码、提交和发布。

也可以按需发送以下消息，将 `v0.1.1` 替换为目标版本。

| 场景 | 示例 |
| --- | --- |
| 推荐版本 | `$xcas-release 只读检查上次发版以来的变更，推荐下一版本。` |
| 本地准备 | `$xcas-release 准备 v0.1.1，修改版本号并运行测试，不提交、不推送。` |
| 正式发布 | `$xcas-release 发布 v0.1.1。测试通过后，用 GitHub 隐私邮箱提交并推送到 main，创建并推送标签，验证 curl 和 Homebrew 安装。` |
| 补同步 Homebrew | `$xcas-release v0.1.1 已发布。检查 tap，若同步失败则重试并验证，不重新发布。` |

准备发版时，Codex 会根据版本差异生成英文更新说明。推送标签后，GitHub Actions 会发布并核对说明，再自动更新 Homebrew tap。详见[发版指南](../../../docs/releasing.md)。
