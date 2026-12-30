# LECM：Minecraft Java Edition iOS 启动器

LECM 是一个面向 iPhone 的第三方 Minecraft Java Edition 启动器预览项目，基于 [Horizon](https://github.com/horizon-rust/horizon) Rust 引擎构建。项目主要使用 Swift 与 Rust 开发，目标是在 ARM64 iPhone 和 iOS 16 及以上系统上提供可维护、可重建的移动端运行方案。

本项目与 Mojang Studios、Microsoft 或 Minecraft 官方没有隶属、授权或合作关系。Minecraft 是 Mojang Studios 的商标；使用本项目时，请遵守相关服务条款、软件许可和适用法律法规。

> **项目状态**：LECM 目前处于公开预览阶段。不同 iPhone 型号、iOS 版本、资源包、模组和光影包的兼容性可能存在差异，仓库中的构建通过、代码检查或局部真机验证不等同于完整产品验收。

## 项目特性

- 面向 ARM64 iPhone 与 iOS 16 及更高版本。
- 基于固定版本的 Horizon Rust 引擎和可复现补丁链构建。
- 支持在设备端准备 Minecraft Java Edition 游戏资源。
- 提供启动器设置、图形设置、性能诊断、触控按键编辑和资源管理功能。
- 支持将指定的 `.hmod` 模组和光影包同步到游戏目录。
- 提供设备端资源准备、引擎补丁和构建材料，便于审查与重建。

## 在 iPhone 上使用

1. 从项目的构建产物中获取未签名 IPA，并使用你自行选择且有权使用的签名工具完成签名和安装。
2. 首次启动后，在“资源”页面选择“下载并准备资源”。安装包不包含 Minecraft 游戏文件；资源下载和准备过程需要保持应用处于前台。
3. 资源准备完成后，在主页选择“开始游戏”。

资源下载优先使用 BMCLAPI，失败时回退至 Mojang 官方资源源。请确保网络环境稳定，并自行确认相关服务的可用性与使用权限。

## 模组与光影

可通过“文件”应用将可信文件放入：

```text
我的 iPhone/LECM/
```

启动时，启动器会处理 `Mods` 目录中的兼容 `.hmod` 文件；`Shaderpacks` 目录中的 `.hshader` 或 `.zip` 文件可在游戏的“视频设置 → 光影包”中选择。

当前不支持 Fabric、Forge 等 Java 模组加载器。光影包和第三方模组的兼容性未作完整保证，请仅使用你有权使用且来源可信的文件。裸 `.wasm` 文件仅用于沙盒自检，不会作为游戏模组加载。

## 从源码构建

构建 iOS 应用需要：

- macOS
- Xcode 及对应的 iPhoneOS SDK
- Rust `1.100.1`

项目提供 GitHub Actions 和 Codemagic 构建配置。GitHub Actions 工作流默认需要手动触发，具体参数与限制以工作流文件和平台实际状态为准。引擎版本、补丁链、资源准备流程及许可信息请参阅仓库中的脚本、`engine-probe/`、`docs/` 和构建配置。

本项目当前开发环境不包含 Xcode、iOS SDK 或 Rust iOS 工具链，因此 Linux 环境下只能执行脚本、文本和静态检查，不能将本地检查结果视为 iOS 安装包或真机验收结果。

## 仓库结构

| 目录 | 内容 |
| --- | --- |
| `Core/` | Swift Package 核心逻辑及测试 |
| `iOS/` | iOS 启动器、资源和应用配置 |
| `runtime/` | 原生运行时接口 |
| `engine-probe/` | Horizon/NCLR 引擎补丁与接口探针 |
| `wasm-sandbox/` | WASM 沙盒相关代码与测试 |
| `packaging/` | 服务端及相关打包脚本 |
| `scripts/` | 构建、检查和资源处理脚本 |
| `docs/` | 设计说明、重建说明和设备端文档 |

## 报告问题

请通过 [Issues](https://github.com/LEC216/Minecraft-rust-LECM/issues) 提交问题，并尽可能附上：

- LECM 版本或构建标识
- iPhone 型号与 iOS 版本
- 复现步骤
- 相关日志或截图
- 使用的资源包、模组或光影包信息

请勿在 Issue、日志或压缩包中上传 Apple ID 密码、签名证书、私钥、访问令牌、私人存档或其他敏感信息。

## 许可与第三方组件

本仓库的不同目录和第三方组件可能适用不同许可。使用、修改或重新分发前，请分别查看仓库中的许可文件、第三方声明和对应源码仓库，不要仅依据本 README 推断全部组件的许可范围。
