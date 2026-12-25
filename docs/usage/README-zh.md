# xcas 使用指南

[English](README.md) · [安装](../../README-zh.md#安装)

Android 项目直接参阅 [Gradle 和 Flutter Android 远程缓存](remote-zh.md)。Apple 项目按以下步骤准备。

1. 安装完整版 Xcode 26 或更高版本。Xcode 27 起支持路径映射。
2. 用构建账号运行 `xcas doctor` 检查环境。
3. 按下表选择指南。

| 工具 | 本地开发 | CI |
| --- | --- | --- |
| 原生 | [Xcode](xcode-zh.md#xcode) · [xcodebuild](xcode-zh.md#xcodebuild) | [归档](xcode-zh.md#ci-和-jenkins) |
| Flutter | [VS Code 和 Android Studio](flutter-zh.md#ide-调试) · [终端和 FVM](flutter-zh.md#终端) | [打包 IPA](flutter-zh.md#ci-和-jenkins) |

[命令行参考](cli-zh.md) · [项目配置](cli-zh.md#项目配置) · [构建报告](cli-zh.md#构建报告) · [缓存管理](cli-zh.md#缓存管理)

## 常用命令

| 想看什么 | 命令 |
| --- | --- |
| 项目配置 | `xcas config` |
| Xcode 版本、缓存目录 | `xcas status` |
| 构建耗时、缓存命中次数 | `xcas stats --current-project` |
| 对比构建耗时 | [跑三轮基准测试](cli-zh.md#基准测试) |

> `stats` 会自动导入使用 xcas 缓存目录的 Xcode 构建，包括 `flutter run` 触发的原生构建。`cache n/a` 表示日志缺少统计，命中次数未知。
