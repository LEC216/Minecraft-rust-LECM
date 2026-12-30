## 2026-12-28 13:20 · 真机验证：游戏内声音恢复

- 用户在 iPhone 实机安装修复后的 0.0.23 包（含 `a35c398` 的 NCLR 音频资源导入修复）并重新准备资源后确认：**游戏内声音已恢复**。
- 这验证了「无声根因是手机端资源组装漏掉 `assets/minecraft/sounds.json` 与 ogg 音频，而非 AVAudioSession」的判断；`a9cecf3`/`63280c7` 的会话激活保留无害。
- 仍需真机验收的项：光影包页列表（`ebcd6c7`）、五标签视频设置、Horizon 游戏省电开关、首装画质两端一致、性能诊断 HUD、触控编辑器键盘选择与高对比度、资源下载后台与 LECAuth 登录握手。

## 2026-12-28 12:59 · 修复旧资源目录导致「资源准备未完成：destination already exists」

- 用户截图反馈：声音修复后的包点「下载并准备资源」提示 `下载已保留；资源准备未完成：destination already exists: …/LECM/Prepared/nclr-45d94ce9/26.3`。
- 根因：`looksComplete` 在 `a35c398` 新增了声音资源要求，旧包生成的 `26.3` 目录被判为不完整；但手机端组装器 `require_new()`（`engine-probe/device_prepare.rs`）不会覆盖已存在的目标目录，于是「要重建」与「不许覆盖」互相冲突，每次重试都在组装阶段失败（下载缓存本身完好）。
- 修复：
  - `Core/Sources/LECMCore/DevicePreparedResources.swift` 新增 `stashIncomplete(in:fileManager:)`：目标存在（含悬空符号链接）时把它改名为同目录下的 `26.3.incomplete-<8位随机>` 并返回，不存在返回 nil。
  - `iOS/DeviceResourceAssembly.swift` 的 `prepare` 在调用 `lecm_prepare_probe_run` 前先 `stashIncomplete`；组装或本机校验失败时删掉新目录并原样移回旧目录，成功后删除旧目录。
  - `Core/Tests/LECMCoreTests/DevicePreparedResourcesTests.swift` 新增 `testStashesLeftoverIncompleteTreeSoFreshAssemblyCanPublish` 覆盖：无目录返回 nil、旧目录被移走且内容保留、目标目录再次为空、二次调用返回 nil。
- 验证情况：VPS 无 Swift/Xcode 工具链，未本地编译或跑测试；待构建时由 `swift test --package-path Core` 与 `LECM_DEVICE_PREPARE=1` 的启动器编译验证。按要求暂未触发构建，真机需装新包后在「资源」页重新准备资源。

## 2026-12-28 11:30 · 定位并修复游戏内始终无声音：iPhone 端资源组装漏掉全部音频

- 用户反馈最新 0.0.23 全量包界面有明显更新，但游戏依旧没有任何声音。
- 根因（不是 AVAudioSession）：LECM 手机端资源准备调用的固定 NCLR 修订 `45d94ce9` 的 `hzr-device` 组装器 `finish()` 中 `import_indexed` 只导入了 Fonts / Languages / Panorama / Packs，**没有导入 `Import::Sounds`**；而 `client.jar` 本身不含任何音频（注释明确 380 MB 声音只在 asset store 的对象里）。因此 `assets/minecraft/sounds.json` 与 `assets/minecraft/sounds/**.ogg` 从未写入准备好的资源目录，Horizon `SoundRegistry::load` 得到空注册表并告警 `Horizon: no sounds in …/assets`，游戏内静音，和之前 `a9cecf3`/`63280c7` 的 AVAudioSession 修复无关。下载阶段 `OfficialResourceDownloader` 已按 asset index 下载全部对象（含声音），所以无需重新下载。
- 修复提交 `a35c398`：
  - 新增 `engine-probe/NclrSounds.patch`：给 NCLR `port/hzr-fetch/src/jar.rs` 的 `Import::Sounds` 增加 `minecraft/sounds.json`；在 `port/hzr-device/src/lib.rs` 的 `finish()` 导入列表中加入 `jar::Import::Sounds`。`scripts/check-engine-ios-startup.sh` 与 `scripts/check-device-preparer.sh` 在 NCLR 检出后自动应用该补丁，重建材料里的 `nclr/` 也包含已打补丁源码。
  - `engine-probe/device_prepare.rs` 组装后强制校验 `assets/minecraft/sounds.json` 与 `assets/minecraft/sounds` 存在，缺失即报错，不再发布没有声音的资源树。
  - `Core/Sources/LECMCore/DevicePreparedResources.swift` 的 `looksComplete` 增加同样的声音资源检查（并更新 `DevicePreparedResourcesTests`）：已安装用户旧的不含声音资源目录会判为不完整，在资源页重新「下载并准备资源」时复用已有缓存、只重新组装并替换，生成含声音的新资源树；未重新准备前「开始游戏」会提示缺少资源。
  - `AVAudioSession` 激活（`a9cecf3`/`63280c7`）保留不变。
- 本地验证：固定 Horizon + 打补丁后的 NCLR 完整补丁链（含新版 `NclrSounds.patch`）应用与 `git diff --check` 通过；bash/python 语法检查通过。VPS 无 Xcode/Rust iOS 工具链，未本地编译；待推送 main 并触发包含本修复的新构建，真机需装新包并在「资源」页重新准备资源后验证声音。

## 2026-12-28 10:56 · 修复光影包页在游戏内看不到已同步光影包

- 用户反馈：光影包放入 Shaderpacks 文件夹后启动器能列出，但游戏内看不到；此前 `ec6339f`/`2fbb401` 修过扩展名仍无效。
- 根因：iPhone 视频设置统一页的「光影包…」按钮走 `graphics_ui::Action::OpenShaderPacks`，`options_ui.rs` 三处处理只执行 `self.push(Page::ShaderPacks)`，**没有像 `Act::Push(Page::ShaderPacks)` 那样发出 `Event::ListShaderPacks`**；游戏端 `Event::ListShaderPacks` 才调用 `shader_pack_list::scan(&Game::shader_packs_dir())` 填充 `settings.shader_packs`，因此光影包页一直显示空列表（与文件同步、扩展名无关）。
- 修复：在 `engine-probe/LECMUnifiedVideo.patch`（提交 `ebcd6c7`）的三处 `Action::OpenShaderPacks` 处理中补发 `Event::ListShaderPacks` 后再进入页面，重新生成补丁；固定 Horizon `41bdb7d` 上完整补丁链本地应用 + `git diff --check` 通过。
- 说明：正在运行的 Actions #53 触发于修复之前（`5ae821e`），不包含此修复；将推送 main 并重新触发包含本修复的 0.0.23 全量包构建。尚未真机验证。

## 2026-12-28 10:50 · 合入 0.0.21 分支缺失功能到 0.0.23 全量包

- 用户反馈 0.0.23 与 0.0.22 没区别，要求检查所有分支并把新功能合到一个包。审计结果：`origin/build/lecm-server-021`、`origin/diagnose/ios-refresh`、`origin/release/0.0.21-upload`、`origin/release/server-021-upload` 都停留在 0.0.19–0.0.21 快照，主分支已包含其中绝大多数内容；真正只存在于分支、main 缺失的是 0.0.21 一批功能：视频设置五标签（常用/画质/光影/性能/高级，含标签按钮与滚动记忆）、启动器「Horizon 游戏省电模式」开关与世界帧率上限提示、启动器与引擎共用首装画质配置（12 区块/8 模拟/60 帧/100%/省电关/FOV 80 等）、性能面板帧率诊断（实际刷新回调/上限/取帧等待）、游戏内 `Battery Mode` 中文名。
- 已按 `origin/build/lecm-server-021` 对应提交（`68d185e`、`f2882ca`、`6df3a45`、`39243e6`）移植到 main，提交 `4048479`（13 个文件，+504/-68）。`scripts/serverpack/run.sh` 与 0.0.21 服务端 ZIP 打包已被 main 的 `packaging/server-alpine` 与 Codemagic `lecauth-server-mirror` 取代，未回退。
- 本地验证：固定 Horizon `41bdb7d7c8aa518970ffbe54736bea37b8337c68` 上完整补丁链（含新版 `LECMUnifiedVideo.patch`、`apply-engine-ios-direct-launch.py` 诊断与 `first_run` 注入）逐项应用并 `git diff --check` 通过；`scripts/test-engine-launch-request.sh` 通过；Python 语法检查通过。VPS 无 Xcode/Rust iOS 工具链，未做本地编译；Swift 测试已把 `DisplayLinkSampleTests` 加入 preview.yml 与 codemagic.yaml 过滤列表。
- 下一步：推送 main 并触发 `preview.yml`（`engine_menu_distribution`）生成 0.0.23 全量未签名 IPA；尚未真机验证。

## 2026-12-28 03:05 · 0.0.23 整合测试包 GitHub Actions #52 构建成功

- 在 main 提交 `efe8b3f`（0.0.23 全部改动：光影扩展名修复、触控键位高对比度、LECAuth 客户端、全局音频修复等）触发 `preview.yml` 的 `workflow_dispatch` 构建，运行 [Actions #52](https://github.com/LEC216/Minecraft-rust-LECM/actions/runs/52149866161)（run id 52149866161，`engine_menu_distribution=true`），2026-12-27 18:07:15Z 开始、19:03:50Z 结束，耗时约 56 分钟，结论 **success**。本次未做任何额外代码修改，无需修复重建。
- CI 已通过：wasm-sandbox `cargo test --locked`、Swift 测试（`HorizonGraphicsSettingsTests`/`HorizonTouchSensitivityTests`/`LauncherStorageTests`/`BundledModSeedTests`）、`scripts/test-engine-launch-request.sh`、`scripts/build-preview.sh` 完整链接并打包；`release_draft` 等其余作业按预期跳过，未发布任何 Release。
- 产物：`LECM-0.0.23-menu`（含 `LECM-0.0.23-menu-unsigned.ipa` 与 `LECM-0.0.23-menu-rebuild.zip`），artifact id `17994798454`，压缩包 101,742,015 字节（约 97.03 MB）；下载：https://github.com/LEC216/Minecraft-rust-LECM/actions/runs/52149866161 （或 API `GET /repos/LEC216/Minecraft-rust-LECM/actions/artifacts/17994798454/zip`，需令牌）。
- 0.0.23 未签名 IPA 已生成并通过 CI 打包产物核验，但仍**尚未做真机安装与功能验证**（启动、光影导入、触控高对比度、LECAuth 登录、音频输出均待真机验收）。

## 2026-12-24 14:09 · 自定义键盘选择流程校正

- 修正键盘选择补丁中添加后状态重置问题：点击「添加按键」现在保持自绘键盘选择界面，选中键位后创建按钮并回到编辑面板。
- 提交：`f8bdd46`。尚未构建和真机验证。

## 2026-12-24 14:08 · 触控编辑器可读性增强

- 用户反馈：选中自定义键位后，中间的大小/透明度等控件文字几乎看不见。
- 已新增 `LECMTouchEditorReadability.patch`：编辑器选中面板、调节控件和自定义按键编辑区域增加半透明黑色背景，保证文字在任何游戏场景上都能读清。
- 提交：`a060bf6`、`ad05fd7`。尚未构建和真机验证。

## 2026-12-24 14:06 · 自定义键位添加界面重做

- 用户要求删除低质量的“创建按键…”流程，改为点击“添加按键”后直接显示游戏内自绘键盘，不调用系统输入法。
- 已新增 `LECMTouchKeyboardPicker.patch`：键盘键位三列网格分页选择，点击后直接新增自定义按键；不再经过动作列表/创建按钮中间层。
- 已新增 `LECMCustomButtonFrame.patch`：自定义按键强制使用与内置 Offhand/Shield 相同的方框按钮绘制和按下状态。
- 提交：`154bb48`、`245f9cf`、`770e67f`、`2e1cd15`、`a86a8c9`、`f1fa782`、`175eb47`。尚未构建和真机验证。

## 2026-12-24 14:04 · 自定义键位退出路径修复

- 用户反馈：自定义键位界面点击保存或取消后只回到「触控设置」，没有直接回到游戏继续操作。
- 已新增 `engine-probe/LECMTouchEditorExit.patch`：编辑器关闭后调用 Horizon 的 `pad_back()`，直接关闭触控设置父页面并恢复游戏操作；触控点击、系统返回/Escape 都覆盖。
- 提交：`154bb48`、`245f9cf`。当前源码修复已提交，待与全局音频和官方服务器查询修复一起构建、真机验收。

## 2026-12-24 14:02 · 官方服务器查询卡住

- 用户反馈：iOS 启动器主页「LECM 官方服务器」在线人数一直显示「查询中…」。
- 根因定位：状态查询调用 Horizon `net::ping` 的 `Connection::connect_server`，会先进行 Minecraft SRV 解析；SRV/DNS 阻塞时 Swift 查询任务永远等不到返回，界面无法切到「暂无数据」。
- 已新增 `engine-probe/HorizonStatusDirect.patch`，让状态查询使用明确的 host:port 直连，不走 SRV；并接入 `scripts/check-engine-ios-startup.sh`。
- 提交：`c623d7e`、`04fecb6`。当前源码修复已提交，尚未构建 iOS IPA/真机验证；下一步与全局无声音修复一起构建测试。

## 2026-12-24 13:53 · 全局无声音修复

- 用户反馈：游戏从最开始就完全没有声音，不是服务器专属问题。
- 已在 iOS 启动 Horizon/CPAL 前激活 `AVAudioSession`（播放类别、游戏模式、系统输出路由），并覆盖直接启动与冷启动两条入口。
- 提交：`8dd167d`（C 启动入口）及前一提交 `a9cecf3`（Swift 音频会话函数）。
- 当前仅完成源码修复，尚未进行 iOS SDK 构建和真机声音验收；下一步构建测试版，重点确认启动音效、环境音、音乐及服务器内声音均恢复。

# LECM 项目状态

## 2026-12-24 00:09 · 项目切换交接

- 实际 服务器 Runner 15533 导入 Alpine 修复包后，用户转述平台诊断：init-data 以 UID 1000 运行，三个服务端 Hmod 为 root:0600，初始化失败；尚未进入游戏进程，无法据此判断真实平台 libc 修复是否通过。重新获取已交付 ZIP 并核验 SHA256 完全一致，三个 Hmod 的 ZIP Unix 权限原本均为 0644，horizon-mods 目录为 0755。平台说明它们并非正常 Web UI 上传；建议平台修复三个文件属主为 UID 1000、权限 0644，同时检查后续上传默认权限，保留存档与现有镜像。未收到修复后的开服结果，不重新打包、不擅自启动。服务器真实联机验收仍待确认。
- 用户于 00:09 明确切换到项目二 LECM-Android；项目一暂停主动源码和构建操作，保留 iOS 启动器真机已打开及服务器待平台验收结论。

## 2026-12-23 23:08 · 服务器 Alpine 兼容服务器镜像

- 用户提供 Runner 15533 平台日志：Alpine Linux 3.18/musl 1.2.4，原 GNU Corretto 25 与 Horizon 程序缺失 glibc 符号，5 次重启失败。加载器不兼容，不是模组或存档损坏。用户明确切回项目一修复。保留原 0.0.22、Horizon 41bdb7d、API11、三个服务端 Hmod、server.properties 和图标逐字节不变。修订 ZIP 将 JDK 换为官方 Alpine x64 Corretto 25.0.5.1.2（SHA256 `2ce3a0fab37f9c6a2232f8b8a672ddb9a0130170144c6b6c49cda779e987f155`），通过包内 Debian GNU libc 2.41-12+deb13u6 独立加载器与库启动原 GNU Horizon 程序，绝不替换宿主 musl。保留普通 GNU/Linux 兼容路径、原 `sh run.sh`、端口和资源校验；独立 Python 入口保留真实控制台 stdin，失去可执行权限时尝试私有临时执行副本。源码脚本保留于 `packaging/server-alpine/`，不提交二进制/私密配置/密钥/原始游戏文件，不自动构建。
- 隔离 Alpine **3.18.12 / musl 1.2.4**：java/javac、Horizon help、三模组 Running、真实官方清单与 114 个依赖库校验和游戏资源生成（实际 Java exporter，退出 0）、原引擎独立 26.3 测试服 Done 2.612s、真实 Minecraft 协议 777 状态读取四次、控制台 stop 保存三个维度并退出 0；权限缺失回退也通过三模组测试。测试世界、EULA、游戏缓存不随 ZIP 发布。最终 ZIP 267,088,340 字节、SHA256 `3d62698717ee26857b916c8e94a42bb0d23b5001320af9e37c296ca2333eeeef`、CRC 通过。仅私下交付，真实 服务器 环境及客户端进服仍待验收；不擅自运行付费服务器。
- 23:06 用户真机确认 iOS 0.0.22 启动器可以打开，Xcode 26.6 规避 iOS 27 启动闪退已真机通过（仅启动器，不代表游戏/模组全部通过）。用户自行盯 Codemagic，不重复触发。
- 22:53 安卓 0.0.22 #7 固定签名 APK 构建成功，用户看到链接且不用重复发送；安卓项目已记录并暂停。当前项目为项目一。

## 2026-12-23 22:25 · iOS 27 启动兼容修复

- 用户实测 0.0.22/22 在 iOS 27.3.1 打开约 0.08 秒即闪退。原始系统 IPS 日志主线程 `EXC_BREAKPOINT` / `SIGTRAP`，栈顶 `___UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption_block_invoke`，经 winit `UIApplicationMain` 进入 UIKit；当前 Info.plist 无 `UIApplicationSceneManifest`，Codemagic 原 `xcode: latest` 使用 Xcode 27 系列。Apple 明确 iOS 27 对最新 SDK 构建的应用强制使用 UIScene 生命周期。崩溃在游戏/模组载入前，非服务器镜像故障。
- 用户明确切回项目一并选择首轮快速兼容修复。Codemagic 固定 Xcode 26.6，构建前验证 iPhoneOS SDK 为 26.x，IPA 验收对已链接二进制再次检查 Mach-O SDK；保留原 0.0.22/22、包名、引擎、七模组、签名方式、资源和存档。仍只有手动构建，不自动触发或发布。暂时规避 SDK 27 的新要求，并非完成 UIScene 迁移；用户 23:06 确认真实 iPhone 启动器可以打开；后续仍应安排 UIKit/winit UIScene 正式适配并验收实际游戏。

## 2026-12-23 21:24 · 切换构建平台

- GitHub Actions #43 两次未取得 macOS 构建机，主任务取消、未进入编译。用户明确叫停后不再重排本次构建。main 增加 `codemagic.yaml`，使用 Mac mini M2 手动构建原有 0.0.22 整合包，复用固定工具链、原脚本和原测试；不自动触发、不签名、不创建发行版。产物包含未签名 IPA、手机友好 ZIP、重建 ZIP 与 SHA256 校验。等待用户在 Codemagic 发起首次真实编译，未验证真机。
- 独立 Linux x86_64 服务端镜像已完成且私下交付，Horizon 固定 41bdb7d、API 11、GLIBC 2.35；三个服务端模组初始化、69 项配置读回、ZIP CRC 已核验。尚未部署或真实联网游戏验证。

## 2026-12-23 20:14 · 四个已移植模组预装 V7（0.0.22 测试构建）

- 基于 iOS main 72648839cfe1570627a0741d76d0ce1210de0753、共同 Horizon 41bdb7d7c8aa518970ffbe54736bea37b8337c68。V7 替代 V6，不叠加。保留官方服务器主页卡片（实时人数、二次确认）、首次离线档案提示、多人游戏默认服务器与后台下载修复，正式整合测试包版本由已有 0.0.21 顺延到 0.0.22，保留原包名、签名、现有存档和用户配置。
- 四个模组共七个组件：AppleSkin 0.2.1 客户端、LECTeleport 0.2.0 客户端/服务端、LECAdmin 0.1.0 客户端/服务端、Galaxy Physics 0.1.0 客户端/服务端。启动器仅补缺、按原 receipt 记录，不覆盖用户文件和开关、已删除的旧包不自动补回。升级旧五包收据仅补两份 Galaxy，新增 Swift 测试，当前 Linux 环境无 Swift 未运行，留待 iOS CI。实际七份 SHA/CRC 和 staging 已过；覆盖、缺失、多出、篡改样本全部拒绝。
- Galaxy 共用原始 Rust 物理本体、真实死亡、方块/流体碰撞、逐维度物理、晚加入/移除同步、玩家六段皮肤/盔甲/双手物品渲染、使用键/触控抓取、管理命令和永久交互策略，服务端权限和可信位置。真实68项独立测试通过；真实 Horizon cargo check（无产品构建）通过。两个组件按官方 bare core + componentize 路径生成，仅真实 API11 导入；原生 Runtime 和实际 iOS Pulley 运行时七包同时加载/权限否决/侧别/禁用/命令根注册通过，分别31.59s和38.84s。iOS --prepare-combined 真实固定版本组合脚本退出0，1项路径测试、锁定 iPhoneOS 依赖图通过，未链接 iOS。Galaxy 客户端 SHA256 06a6a9cb24979fcf41aa00f6a23a317bff2d9cc2e476ebad83bd46189c184c38，服务端 fcf72ce538098c74535ffa0db2e9c6be69d01aa04029b8bdcd9e223d7183ff58；共同引擎累计 GalaxyPhysics.patch SHA256 03537c9db629f7913791eb41c208b57ec40fcdb45e12b174b64aa91646cdfd6d，必须在前三补丁之后。Android 可复用同两包及相同 host patch，尚未编辑 Android 项目或构建 APK。
- WASI 初版编译虽成功但含沙盒未授权导入，已作废，最终版本仅官方 Horizon 组件。布娃娃原包仅物品ID/数量，不伪造自定义附魔/染色/花纹；离线私有皮肤跨网仍受真实传输限制。Galaxy 保留原作者 GalaxyProLine 与 Apache-2.0；AppleSkin 保留 MIT/NOTICE；传送、OP 原作者 LEC，本轮项目所有者已授权提交仓库与测试构建；不擅自发布正式发行版。
- 用户已于 20:18 授权提交 GitHub 和一次 iOS 测试构建；提交本身不代表构建成功。未发 Release、未构建 APK/服务器、未实际进入游戏或真实联机。用户明确本次模组移植全程不再使用 Codex，后续恢复先咨询方案的调度。下一步经用户要求进行产品构建，再真机验收 UI/后台下载/实际渲染与抓取、真实服务器协同及权限；不可把代码/模拟验收当真机通过。

## 本地草稿 · iOS 资源下载（未提交、未构建 IPA）

- 基于 main 72648839。仅修改下载、恢复入口和提示。保留现有缓存、存档、版本、签名和引擎。
- 固定标识后台 URLSession，按原始 URL 接回系统任务，按 URL 摘要隔离暂存。清单依次验证后滚动排队最多 512 项。系统可在挂起期间继续已排队传输，补队、验证、镜像失败回退及生成可能等到前台。停止取消任务并保留已验证文件。
- winit 持有 UIKit 入口，不接管其应用代理。关闭后台事件拉起，启动器激活时根据未完成标记恢复。强退、系统终止、断网或限流时不保证持续传输。失败后可手动重试。
- BMCLAPI 优先，Mojang 回退。后台系统自动重定向无法逐跳拦截。保留 ATS，最低 TLS 1.2，限制初始和最终来源，验证 HTTP 状态、大小、SHA-1 和固定版本 SHA-256，未验证内容不进入正式缓存。
- Linux 兼容测试及模拟清单通过。待 iOS SDK 编译及真机验证切后台、系统终止恢复、取消和前台生成。

## 本地草稿 · 启动器首页与首次离线档案（未提交、未构建 IPA）

- 用户要求首页追加官方服务器卡片，与原游玩卡片等宽等高，采用原创余烬色村庄背景，不显示服务器地址，展示服务器实际报告的在线/上限人数，每 30 秒刷新，查询失败显示暂无数据。只在主页活跃且未启动游戏时轮询。
- 新卡片使用现有直连入口 `play.edgerunners.cn:31576`。点击加入先出现二次确认，取消无操作，确认后才尝试启动游戏并连接服务器。
- 首次进入启动器时，仅本地档案数据可读取且无档案才弹出创建昵称窗口；提示已展示后不重复弹出，取消可稍后在设置创建，已有档案及损坏数据不受影响。沿用原昵称校验和保存逻辑。
- 游戏内多人游戏列表单独预置 LECM 官方服务器（同一地址）。iOS startup overlay 在 Screen::list 入口一次性通过上游 NBT prepend 写入，已有同地址不重复、其它条目及字段不覆盖、损坏列表不改写，用户删除后不自动再加回。尚未原生编译或真机验证。
- UI 预览、源码差异检查通过；待 iOS SDK 编译、真机确认卡片、实时人数、确认加入、首次档案及后台下载。暂不提交或构建。

## 当前发行版

- [LECM 0.0.21](https://github.com/LEC216/Minecraft-rust-LECM/releases/tag/v0.0.21)，iOS 16 或更新版本，ARM64 iPhone。
- iOS 发行源码为标签 `v0.0.21` 对应的 `39243e6`，发行 IPA 来自 历史构建 #36（运行编号 50868123695）。当前 main 的文档更新与该标签分别维护。
- 游戏版本为 Minecraft Java 26.3，Horizon 锁定 `41bdb7d7c8aa518970ffbe54736bea37b8337c68`。
- 同一发行版提供 [服务器 Linux x86_64 服务端 ZIP](https://github.com/LEC216/Minecraft-rust-LECM/releases/download/v0.0.21/LECM-0.0.21-服务器-linux-x86_64.zip)。其二进制来自相同 Horizon 提交，部署脚本位于 `build/lecm-server-021` 分支。

## 仓库清理

已删除 10 条历史 Actions 运行记录。main 以原提交 `8875ead` 的源码生成单条根提交，仅更新本状态文档。Horizon 仍锁定 `41bdb7d7c8aa518970ffbe54736bea37b8337c68`。本次未构建、发布或进行真机验证。

## 已修复或已交付

| 项目 | 状态与证据 |
| --- | --- |
| 中文聊天发送后键盘收起 | 发送后清空输入框并保留键盘，加入「收起」按钮。用户在真机反馈连续输入正常。 |
| 触控灵敏度拖到 300% 回弹 | 三轴最大档做了浮点边界修正，重新读取配置和保留自定义键位有专项测试。用户反馈灵敏度正常。 |
| 高刷机型始终 60 FPS | 已定位为 Horizon 游戏省电模式生效。用户在诊断版关闭「电池模式」后确认恢复 120 FPS。0.0.21 在启动器提供独立开关。首装最大帧率仍按指定方案设为 60 FPS。 |
| 视频设置重复入口和遮挡 | 0.0.21 加入常用、画质、光影、性能、高级五个标签，移除重复的画质预设入口。进入 iPhone 菜单时隐藏性能面板。 |
| 启动器与首次进游戏的默认画质 | 两端共用同一份首装配置。关键默认值为自定义预设、60 FPS、关闭垂直同步和游戏省电、100% 渲染比例、视场角 80、渲染距离 12、模拟距离 8。已有设置优先读取。 |
| 存储异常与启动期间的资源下载 | 无法解码离线档案或服务器列表时暂停编辑，避免覆盖原数据。启动游戏期间禁用资源下载入口。 |
| 云朵位置和光影地平线 | 云朵位置此前已获真机确认。光影地平线黑带有对应补丁，README 记为已修复，其他光影包仍需逐一验证。 |
| 服务器 ZIP 首次准备与下载 | 补齐 `mods/` 和 `overrides/`，首次运行会下载校验并准备资源。历史打包任务（运行编号 50965555203）从空目录验证到生成资源清单、`server.properties` 和 `eula.txt`。公开发行直链已回下载并通过 ZIP 完整性检查。 |

## 待验证

- **iPhone 首装与覆盖升级**。用全新数据验证启动器和首次进游戏的默认值一致，再用已有配置覆盖安装，确认自定义配置和存档保留。
- **视频菜单操作**。验证五个标签、滚动位置、触控点击、光影入口，以及进出设置页时性能面板正确隐藏和恢复。
- **区块距离实际效果**。配置读写已有专项测试，仍需在真机分别确认渲染范围和模拟范围的实际变化。
- **0.0.21 高刷回归**。支持 120 Hz 的机型将最大帧率调至 120 FPS、关闭 Horizon 游戏省电后，复验轻场景能超过 60 FPS。60 FPS 的首装默认值是预期行为。
- **服务器 导入与联机**。服务端通过初始化测试，仍需在 服务器 确认解压导入、Python 3 和 JDK 25 可用、面板端口生效，接受 EULA 后开服，并从 iPhone 加入。
- **光影与模组兼容性**。按具体包验证，记录机型、版本及复现步骤。

「恢复本页默认」和性能面板四档显示未包含在 0.0.21。构建通过与打包校验的结论仅覆盖相应测试，真机反馈以上表具体项目为准。

## 2026-12-24 · iOS 内置 LECAuth 登录握手启动

- 已开始正式接入，不再停留在“方案”阶段。
- 新增 `engine-probe/LECMAuthClient.patch`（提交 `972e276`）：iOS Horizon 客户端在登录阶段识别 `lecauth:device_proof`，从 iOS Keychain 生成/读取设备 Ed25519 密钥，验证挑战格式并返回签名和公钥；不调用系统输入法，不把密钥写入普通文件。
- `scripts/check-engine-ios-startup.sh` 已接入该补丁（提交 `0b77584`），仅在 combined Horizon 构建链应用。
- 当前仍未完成：服务器端登录前门禁、离线模式的可靠传输绑定、iOS 构建与真机登录验收。客户端补丁尚未声称可用，下一步继续补齐服务端协议和构建验证。

## 2026-12-24 · LECAuth 离线模式兼容接口

- LECAuth 核心新增 `TransportBinding::from_offline_challenge`（LECAuth 提交 `9191fc6`），让固定 Horizon 离线模式可以用同一挑战中的服务器/连接标识计算协议绑定，客户端和服务端可继续完成握手。
- 该接口明确标注：它不是 TLS 或正版在线模式加密的替代品；仍需在服务器宿主登录前门禁中启用，并完成重放/代理边界验证。

## 2026-12-24 · LECAuth 补丁链已通过应用检查

- 已修正引擎补丁链的应用参数：统一使用 `git apply --unidiff-zero`，并规范化官方服务器查询、触控编辑器、按键选择、可读性等补丁格式。
- 在固定 Horizon `41bdb7d` 上运行 `LECM_ENGINE_DIRECT_START=1 ./scripts/check-engine-ios-startup.sh --prepare-combined`，所有补丁均成功应用，随后通过仓库 diff 检查。
- 当前验证卡点只有云环境没有 `cargo/rustc`，因此尚未完成 Rust 编译；没有把“补丁能应用”冒充成“iOS 包可安装”。
- LECAuth 客户端内置部分已进入引擎源码链：Keychain 设备密钥、`lecauth:device_proof` 登录查询响应、离线模式挑战绑定接口均已提交。下一步继续做服务器端登录前门禁和实际构建。

- LECAuth 离线绑定一致性测试已补入核心（提交 `d0f0952`）：服务端生成的挑战绑定与 iOS 客户端同域计算后可完成签名验收；仍待实际 cargo/Xcode 编译。

## 2026-12-24 · 服务器镜像配置更新包

- 以已验证的 `LECM-0.0.22-服务器-Alpine-API11-Server.zip` 为基线，重新生成配置更新包 `LECM-0.0.22-服务器-Alpine-API11-Server-config-updated.zip`。
- 新包 SHA256：`c55a9c870757dabfc6dd6b160177361b1a7f1349493ac7b3bca43f377785ce75`，已保存到 Library。聊天附件因 20 MiB 限制未直传，使用 Library 链接交付。
- 配置已按最终要求更新：enable-status=false、enable-query=true、enforce-whitelist=true、simulation-distance=6、view-distance=12、network-compression-threshold=12、online-mode=false、white-list=false。
- 本地 `sh run.sh --check` 通过，`sh run.sh --check-mods` 显示 galaxy_physics_server、lecadmin_server、lecteleport_server 均 Running。
- LECAuth 登录前门禁尚未接入服务器宿主，因此没有把它写入本包或宣称已内置；待服务端引擎接线与构建验证后再做下一版镜像。

## 2026-12-24 · LECAuth 服务器登录前门禁补丁

- 新增 `engine-probe/LECMAuthServer.patch`（提交 `b38cf3a`）：固定 Horizon 服务器在 `try_admit` 前发送 `lecauth:device_proof`，使用设备公钥签名验证，首次绑定昵称与设备，后续设备不匹配拒绝；绑定表只保存公钥并原子替换文件。
- 补丁包含 Cargo.lock 更新，已在固定 Horizon 41bdb7d 上执行 `cargo check --locked -p horizon-client --no-default-features`，编译通过，仅清理过一个未使用导入警告。
- 这是源码级服务器接入，尚未替换镜像二进制、未做客户端-服务器真实联机握手；下一步是编译服务端发行二进制、补 iOS 光影目录扫描修复，再重新打包并做联机验收。

## 2026-12-24 · iOS 光影文件夹识别修复

- 用户反馈：光影放入 Shaderpacks 后，游戏内检测不到。
- 根因确认：固定 Horizon 的 shader catalog 只扫描文件夹和 `.zip`，而启动器原来把 `.hshader` 原扩展名复制进游戏目录；同时同名目标存在时直接跳过，旧包替换也不会生效。
- 已修复 `iOS/WasmSandboxPanel.swift`（提交 `ec6339f`）：`.hshader` 同步到游戏目录统一转为 `.zip`；同名文件先比较内容，变化时替换，不再保留旧包；保留临时文件原子移动和大小/路径校验。
- 尚未做 iOS 真机光影列表验收；下一步与 LECAuth 客户端、服务器引擎一起构建测试。

## 2026-12-24 · LECAuth 服务器 release 构建卡点

- 服务器源码补丁 `LECMAuthServer.patch` 的 `cargo check --locked -p horizon-client --no-default-features` 已通过。
- 两次 release 构建尝试均在 Horizon/Wasmtime 大型依赖编译/链接阶段没有生成 `target/release/horizon-client`，进程输出中没有 Rust 错误；已停止盲目重试，避免继续消耗时间。
- 当前结论：服务器最终镜像不能交付。需要稳定构建环境或进一步的构建链排查后，才能替换服务器二进制并打包。
