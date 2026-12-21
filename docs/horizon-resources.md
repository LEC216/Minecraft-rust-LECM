# 旧版记录：在电脑上准备 Horizon 26.3 资源

此页只记录早期预览版的临时导入方式，不适用于新版资源页。新版通过「资源 → 下载并准备资源」在 iPhone 上直接生成 Horizon 数据，不再提供「检查本机目录」。正式流程见 [iPhone 端资源准备](on-device-resources.md)。

1. 使用自己有权使用的 Minecraft: Java Edition 26.3。按 [Horizon 官方准备说明](https://github.com/horizon-rust/horizon/blob/main/docs/native-client.md)安装并启动一次官方客户端，准备对应的服务端 JAR 和 JDK 25。
2. 在 Horizon 源码目录运行：

   ```sh
   cargo run --release -p horizon-prepare -- --prepare --complete \
       --minecraft-dir "/path/to/.minecraft" \
       --server-jar "/path/to/server.jar" \
       --output "/path/to/output/26.3"
   ```

   使用原来的资源目录时，不要覆盖唯一副本。需要复核时，可用相同的 `--output` 路径运行 `cargo run --release -p horizon-prepare -- --check --output "/path/to/output/26.3"`。
3. 先在 iPhone 打开 LECM 的「资源」页，随后把整个 `26.3` 文件夹复制到「文件 → 我的 iPhone → LECM → Horizon」。清单应位于 `Horizon/26.3/horizon-resources.json`，不要多套一层目录。
4. 回 LECM 点「检查本机目录」。预检确认版本和关键目录，并用清单核对 `facts.json`、`block-tags.json`、`model-states.json`。通过不等于整包经过验证，也不表示游戏已可启动。

当前预检按引擎链接探针所用的 [Horizon iOS 参考提交](https://github.com/Jotspot/horizon-ios/blob/41bdb7d7c8aa518970ffbe54736bea37b8337c68/crates/horizon-prepare/src/lib.rs) 中的清单格式 7 实现。若上游工具生成了不同格式，请勿手工修改清单伪装兼容。
