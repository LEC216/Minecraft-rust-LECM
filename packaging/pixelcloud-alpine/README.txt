LECM 0.0.22 · PixelCloud Alpine 兼容修订版服务端（Mod API 11）

启动方式与原镜像完全一致：sh run.sh
上传 Minecraft Java Edition Serverpack 模式，首次安装选择不需要，启动入口 run.sh；Java 版本选 25。
本修订针对 Runner 15533 的 Alpine Linux 3.18 / musl 1.2.4 与 glibc 冲突：在 Alpine 使用官方 Corretto 25 Alpine x64 版；Horizon GNU 二进制通过包内独立 ld-linux 与 glibc 库运行。保留服务器控制台标准输入，允许正常管理命令。无需 root、apk 安装或修改系统 libc；没有更换 Horizon 引擎和 Mod API。GNU/Linux 环境保留原生运行路径，有兼容 Java 25 就使用本机 Java。
保留原实例的世界、资源缓存、用户名单和 eula.txt。首次使用请阅读 Minecraft EULA，接受后自行确认 eula.txt。
新 ZIP 包含 server.properties（按 LECM 引擎真实生成的默认配置逐键调整）、64×64 server-icon.png 与随机新管理密钥。
覆盖已有实例之前，先备份世界与 server.properties、server-icon.png；新 ZIP 配置会替换同名配置，因此应在停服、备份后部署。此 ZIP 不包含世界、OP 名单、封禁/白名单、用户缓存或 eula.txt。
端口以 PixelCloud SERVER_PORT 为准，未设置时使用现有 PORT 或 25565；联网准备游戏资源保留 Alpine 专用 JDK 25 和哈希校验，资源已准备时不会重复下载。

固定共同引擎 Horizon 41bdb7d / Minecraft 26.3 / LECM Mod API 11，与这次 LECM iOS 0.0.22 共用改动一致。
已自带三个真实服务端组件：
  horizon-mods/lecteleport_server.hmod
  horizon-mods/lecadmin_server.hmod
  horizon-mods/galaxy_physics_server.hmod
AppleSkin 是客户端模组，不在服务端。必须由相应客户端拥有匹配客户端组件，OP 管理仍需要真实服务端权限。如果旧目录已存在同 ID 的旧模组，停服后先移走旧的重复包，不要同时放两个版本。
此后通过 /minecraft/horizon-mods/ 放入可信、兼容此固定 API 的 .hmod（或包含 horizon-mod.toml 的独立模组目录），重启生效；移出对应包后重启禁用。新模组若需要高于 11 的宿主 API 或新能力，必须另行适配或升级引擎，并不是任意 Wasm/Fabric/Forge/NeoForge 包都兼容。
可先运行 sh run.sh --check-mods，让实际服务器组件执行初始化并打印 Running；它不启动世界。资源未准备时跳过内容合并。sh run.sh --prepare-only 先准备资源；sh run.sh --check 检查 JDK/可执行文件。
仅允许可信管理员控制模组目录。升级内容前先备份存档。online-mode=false 为用户原配置，离线身份可被冒名；应妥善限制管理员权限和访问范围。管理端和 RCON 默认关闭，不要公开管理密钥。
build-inputs.txt 与 engine-patches/ 保留固定引擎、构建身份和四层共享补丁记录。以上源文件及模组作者、许可证随包保留。

隔离端到端验收：Alpine 3.18.12 / musl 1.2.4 内，Corretto 25 java/javac、三个服务端模组初始化、官方哈希校验的 Minecraft 26.3 资源生成（实际 Java exporter）、真实独立服务器启动 Done、15 秒内四次 Minecraft 状态查询及控制台 stop 正常存档退出 0，均已通过。测试使用专用本地测试世界及 127.0.0.1 端口，不包含在 ZIP 内。PixelCloud 真实实例及客户端进服仍需用户验收。
