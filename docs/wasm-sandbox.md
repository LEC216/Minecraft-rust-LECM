# iOS 模组与 Wasm 沙盒

## iPhone 上试跑模组

1. 将信任的 `.hmod` 原文件复制到「文件 → 我的 iPhone → LECM → Mods」，不要解压。
2. 下次点「开始游戏」时，启动器先校验包、安装到游戏的 `horizon-mods/`，再自动启用新的兼容模组。无需刷新、点导入或到游戏里手动开启。
3. 不会覆盖同 ID 旧包，也不会把手动关掉的模组再次开启。Mods 文件夹是导入入口，移走源文件不等于卸载已经导入的副本；可在游戏的「选项 → 模组」停用。
4. 不兼容、损坏或无法读取的包会跳过；回到启动器设置可看上次导入摘要。测试新模组时请先用新世界。

这版目标是 LECM **当前固定 Horizon 引擎**的内容包与 Wasm Component 模组。不同 Horizon 版本的接口并不通用。不支持 Starling/Android 的原生库、Java 模组、原生 Rust 代码、或由新版 NCLR 专用运行时生成的所有 `.hmod`。导入验证通过，不等于已通过真机游戏测试。

iOS 运行时参考 [NCLR 的 Pulley 和内存配置](https://github.com/NativeCraftLauncherRust/NCLR/blob/4ca19681a8cf21eaf51efcf7c47bb09251cb07d5/patches/wasm-reservation.patch)，沿用这版 Horizon 的 Wasm 接口和权限声明，而不是移植 NCLR 专用的模组 ABI。不加载未受信的预编译本机代码。游戏模组可以使用已声明并由该版 Horizon 提供的游戏接口，因此请只放入信任的模组。

## 不进游戏：独立 Wasm 自检

「运行内置示例」的默认输入 `41` 应得到 `42`。也能从同一 `Mods` 目录手动试跑核心 Wasm 二进制（`.wasm`），它不是游戏模组入口。模块必须导出 `lecm_run(i32) -> i32`，不接受 WAT 或 Component，也不允许导入任何宿主功能。实例不共享状态，最多 256 KiB 输入、8 MiB 线性内存、一个 1,024 项表和每次 100,000 单位执行预算。该预算不是计时器。

```wat
(module
  (func (export "lecm_run") (param i32) (result i32)
    local.get 0
    i32.const 1
    i32.add))
```

```sh
cargo test --locked --manifest-path wasm-sandbox/Cargo.toml
```

## 自定义触控布局（0.0.14）

游戏内点暂停 →「自定义按键布局」即可拖动按键。点「保存」写入本机布局；「重置」后点「保存」恢复默认位置；「取消」保留原布局。
