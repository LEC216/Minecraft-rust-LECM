# iPhone 端准备 Horizon 26.3 资源

目标：玩家只用 iPhone 完成下载和首次准备。电脑生成与手动导入是早期开发路径，现已从启动器资源页移除。

## 已核对的参考实现

[NCLR 设备端入口](https://github.com/NativeCraftLauncherRust/NCLR/blob/45d94ce96040196702624229170080c51f632e64/port/horizon-ios/src/lib.rs) 在同一 iOS 进程内调用 [`hzr-device::assemble_from_jar_clean`](https://github.com/NativeCraftLauncherRust/NCLR/blob/45d94ce96040196702624229170080c51f632e64/port/hzr-device/src/lib.rs)。Rust 导出器读取下载的 26.3 JAR 生成运行表，再用资源索引和本地对象组装。结果先写进暂存目录，经结构验证后才替换旧目录。正常入口不需要 Java、服务端 JAR 或预制 `ship.hzr3`。注意该修订版 `hzr-device` 的命令行 `assemble` 仍是旧的预制包路径，原型应调用 Rust 库入口，而不是照搬 CLI。

## LECM 接入顺序

1. 保留现有 BMCLAPI 优先、官方回退和完整文件校验。已核验的缓存正好能提供库入口三个输入：`client.jar`、`asset-index.json`、`assets/objects/`，不再下载一份或要求用户导入文件。
2. 独立验证导出器：固定参考源码版本，核查组件许可及署名要求，再用同一份 26.3 输入验证库入口。先做宿主测试，再编译到 arm64 iPhoneOS。游戏原始文件与生成数据不提交、不进公开构建产物。
3. 手机端用后台任务组装到 App 私有目录；只允许一个准备任务，展示导出与组装进度。失败保留已校验下载和可用的旧资源。重新启动时识别未完成暂存目录，不把它当成可启动资源。
4. 将设备生成与手动导入分开验收：NCLR 生成的 schema 7 清单只有版本等元数据，不带 LECM 0.0.6 手动预检要求的三个顶层 SHA-256 字段。不能直接套用手动预检，也不能删掉校验或补假的哈希。设备生成须通过导出器的结构验证，并记录输入身份和生成器版本。历史上的手动导入规则不适用于当前资源下载流程。
5. 参考实现与 LECM 现有链路使用不同的 Horizon 修订版。不能只看 `schema: 7` 就认定兼容；用 LECM 将实际接入的引擎验证生成目录能被读取，再验证真机生成、重复使用及中断恢复。资源准备通过不等于游戏入口已接通。

0.0.8 已在 iPhone 上验证「下载并准备资源」成功。真机测试的是生成阶段，不代表 Horizon 已经读过结果。

## 开发验证脚本

参照固定的 NCLR 修订版运行本仓库的 Rust 探针。脚本只取上游资源准备相关源码与许可证文件；不运行 NCLR 启动器，也不下载游戏文件。这个脚本用于开发测试，不是玩家的安装步骤。

```sh
# 用合成的损坏 JAR 测试：实际的组装库应返回错误，已有资源必须保持不变。
bash scripts/check-device-preparer.sh --self-test

# 只检查 Rust 的 arm64 iPhoneOS 目标，不做 Xcode 链接或真机运行。
rustup target add aarch64-apple-ios
bash scripts/check-device-preparer.sh --check-ios

# 可选：以自己有权使用、已经完整校验的 26.3 缓存作本机组装测试。
# 输出目录须不存在，其上级目录须已经存在。
bash scripts/check-device-preparer.sh "/path/to/verified-cache" "/path/to/output/26.3"
```

探针将缓存和输出分离，并在临时位置完成生成；验证通过才发布目录。这个探针尚未接入 SwiftUI，也没有验证生成结果能被 LECM 选定的引擎读取。

### 启动器桥接探针

```sh
# 用 C 调真实静态库，检查进度回调、错误缓冲和失败后的文件状态。
bash scripts/check-device-preparer.sh --check-abi
# Linux 验证 arm64 iPhoneOS 静态库；macOS 有 Xcode 时再实际链接 Swift。
bash scripts/check-device-preparer.sh --check-ios-abi
```

桥接口由调用方持有错误缓冲；进度回调只在同步调用期间借用，报告输入检查、组装和发布三个阶段。探针只接受已校验缓存，不提供下载或账号功能。它还没有接入 SwiftUI，也不是可安装包。

### 实验性资源页接入

代码已接上「下载并准备资源」：先验证并复用下载，再在后台调用 Rust。生成结果位于应用私有目录，版本与生成器不匹配时不复用，不会自动删除旧文件。组装期间请留在前台；当前只可取消下载，不能中途取消组装。

普通预览不包含这项功能。在 macOS/Xcode 可用同一个手动工作流选择 `device_prepare` 验证编译；不另外创建自动构建。0.0.8 的实验模式将独立上传未签名测试 IPA 和匹配的源码、对象文件及重链接材料，不上传游戏文件。0.0.8 在 iPhone 上已显示「手机端资源已准备」，无需另外手动导入。尚未验证真正的引擎启动。

实验构建后的许可、分发与真机验收见[测试包检查单](device-preparer-release-checklist.md)。

### 下一关：用 Horizon 自己的读取器验证

固定同一个 [Horizon iOS 参考提交](https://github.com/Jotspot/horizon-ios/tree/41bdb7d7c8aa518970ffbe54736bea37b8337c68)。宿主探针直接调用渲染器的 `Assets::load`，让引擎解析版本、方块状态表和方块标签，而不只读取准备器留下的完成标记。探针不会写入资源、开窗口或创建存档；它只在独立进程调用一次，读取器的全局状态和进程生命周期不会影响启动器。

```sh
# 开发人员运行：合成数据通过；缺标签、无方块状态和错误数据版本必须失败。
RUSTUP_TOOLCHAIN=1.100.1 bash scripts/check-engine-resource-read.sh --self-test

# 可选：检查合法、自备的完整生成目录；不要求玩家使用电脑。
RUSTUP_TOOLCHAIN=1.100.1 bash scripts/check-engine-resource-read.sh /path/to/prepared/26.3
```

后续 iOS 接入须读应用私有的既有生成目录，不能要求重下、迁移或把生成器的收据当作引擎校验。存档仍用独立可写目录。不要在已运行的 SwiftUI App 内直接调用 Horizon 的 `main`：参考版的 winit 拥有应用事件循环，且入口会改变进程工作目录。先明确 UIKit/Metal 的生命周期归属，再以真机出现第一帧为启动验收线。方块资源能读不等于纹理、世界或首帧通过。

[NCLR 的 iOS 入口](https://github.com/NativeCraftLauncherRust/NCLR/blob/45d94ce96040196702624229170080c51f632e64/ios/main.m)是可复现的参考：点开始保存一次性启动请求，下一次进程启动时先消耗请求，然后在首次进入 UIKit 前选启动器或引擎。这适合最早的真机首帧验证。如果要在同一个进程内从 SwiftUI 无重启切到游戏，必须改接渲染视图和事件回调，而不是在后台线程再开一套应用循环。两条路径都不需要玩家把电脑生成的数据复制到 iPhone。

宿主自测已使用上述固定提交通过：真实 `Assets::load` 读取了 7 个合成方块状态，分别拒绝缺少必要标签、空方块表和错误数据版本。这个结果不涉及真实手机文件。

引擎接入可从 `DevicePreparedResources.launchDirectories(in:)` 获取两个目录：0.0.8 生成的私有资源目录和独立的 `LECM/Game` 存档目录。路径检查不复制、不重新下载，也不把存在的标签文件当成引擎解析成功。当前「开始游戏」沿用这些路径，由同一个 UIKit 循环接管。

### 原生 iOS 启动探针

`scripts/check-engine-ios-startup.sh --prepare-only` 在临时目录把同一个固定 Horizon 客户端接到 LECM 的两个沙盒路径；不会改编译工作流或现有启动器。目录从有效的 iOS 沙盒 `HOME` 派生，不回退到临时目录。它进入独立存档目录后沿用 Horizon 自己的 winit 启动，总共只有一个应用循环；不会在 SwiftUI 里再开一个。

在 macOS/Xcode 可用 `--check-ios` 链接 arm64 iPhoneOS 可执行文件；脚本不会制成或上传 IPA。为隔离首帧问题，探针关闭会改动准备目录的触控纹理下载和精灵缓存写入，不预置服务器列表。这不是正式可玩包，仍须继续审计其他资源写入、接回触控和接入启动器界面。

同一个手动 Actions 工作流的 `engine_startup_check` 选项只跑这一项，不跑预览打包任务。发起时填写描述具体用途的中文标题。

首帧预览的冷启动交接使用 `LECMColdLaunch`：启动器只写一次性请求；下次打开 LECM 时，在 UIKit 启动之前消费请求并检查资源。资源不可用时只进启动器；进入引擎后，即使引擎返回错误，也不会在同一进程再启动 SwiftUI。请求不包含账号、存档或资源内容。这是保留的旧入口探针，不是当前启动器的直启流程；可用 `bash scripts/test-engine-launch-request.sh` 做回归验证。

入口库的源码预检用 `--prepare-ffi`，macOS 下用 `--check-ios-ffi` 编译 arm64 静态库。这个目标只导出给启动器调用的 `lecm_horizon_enter_ios`，不定义可执行程序的 `main`。它保留已经验证过的原生启动路径；Rust 返回错误以后不会在同一进程切回 SwiftUI。普通 `--check-ios` 检查独立可执行文件，完整启动器另用下文的链接或打包模式。

### 主菜单启动交接（仅链接验证）

手动运行 GitHub Actions 的 `engine_menu_link_check` 模式，检查 SwiftUI 启动器、原有资源组装器和 Horizon 能否链接成同一个 iPhoneOS 可执行文件。此模式不产出 IPA，不会因提交自动运行，也不代表真机已能打开菜单。

当前直启模式下，「开始游戏」检查手机端的私有资源，再把启动请求交给同一个 UIKit 循环中的 Horizon 宿主，不要求重启 App。一键启动、进入世界与基础触控已在先前测试包中验证；新改动仍需真机验证。上文的一次性冷启动请求保留给旧入口探针和回归测试。

整包检查把 Horizon 入口、NCLR 资源组装接口和 LECM 版本握手编进同一个 Rust 静态库，避免两个独立静态库重复定义 Rust 内存分配接口。原来的资源预览包和独立 Horizon 启动检查仍各自走原路径。开发者可运行 `bash scripts/check-engine-ios-startup.sh --prepare-combined` 复核固定版本和 iPhoneOS 依赖锁定；此命令不尝试链接或打包。
