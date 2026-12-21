# LECM · Minecraft Java 版 iOS 启动器

LECM 是基于 [Horizon](https://github.com/horizon-rust/horizon) Rust 引擎的第三方预览项目。目标为 **Minecraft: Java Edition 26.3**，构建面向 **ARM64 iPhone、iOS 16 或更高版本**，不代表所有机型均已实测。项目与 Mojang、Microsoft 无隶属关系。

## 0.0.19

[下载未签名 IPA](https://github.com/LEC216/Minecraft-rust-LECM/releases/download/v0.0.19/LECM-0.0.19-menu-unsigned.ipa) · [发行说明与重建材料](https://github.com/LEC216/Minecraft-rust-LECM/releases/tag/v0.0.19)

- 聊天发送后保留键盘，点「收起」结束输入。总、水平、垂直灵敏度均可保存到 300%。
- 离线档案或服务器列表读取失败时暂停编辑，保护已有数据。
- 第三方中文键盘连续发送、重启后设置保留、高刷机型帧率和区块距离效果仍需真机验证。

## 在 iPhone 上开始

1. 在 iPhone 上用已有的签名工具签名并安装 IPA。升级请用相同签名和 App 标识覆盖安装，不要先卸载，以免丢失存档和资源。
2. 在「资源」里点「下载并准备资源」。安装包不含游戏文件；首次准备请保持应用在前台。下载优先使用 BMCLAPI，失败时回退到 Mojang 官方源。
3. 资源准备好后，在「主页」点「开始游戏」。日常资源准备和游玩无需连接电脑。

## 模组和光影

在「文件 → 我的 iPhone → LECM」放入你信任的文件。启动游戏时，启动器会导入 `Mods` 里的兼容 `.hmod` 并首次启用；`Shaderpacks` 里的 `.hshader` 或 `.zip` 同步后，在游戏的「Horizon 设置 → 光影包」手动选择。不调用文件选择器。存档和已导入内容在应用私有目录中。

不支持 Fabric、Forge 等 Java 模组；光影兼容性尚未验证完整。已有 iPhone 用户反馈开启光影后地平线出现黑带(已修复)。裸 `.wasm` 仅用于[沙盒自检](docs/wasm-sandbox.md)，不会加载到游戏。更多见[设备端资源准备](docs/on-device-resources.md)。

## 从源码构建

需要 macOS、Xcode 的 iPhoneOS SDK 和 Rust `1.100.1`。在 [Actions](https://github.com/LEC216/Minecraft-rust-LECM/actions/workflows/preview.yml) 仅手动选择 `engine_menu_distribution` 并填写中文用途；提交不会触发构建。iOS 资源准备参考 [NCLR](https://github.com/NativeCraftLauncherRust/NCLR)，[固定引擎版本](https://github.com/Jotspot/horizon-ios/commit/41bdb7d7c8aa518970ffbe54736bea37b8337c68)及相关许可、源代码随重建材料提供。

[报告问题](https://github.com/LEC216/Minecraft-rust-LECM/issues)时请附 LECM 版本、机型、iOS 版本和复现步骤，不要上传凭据或私人存档。
