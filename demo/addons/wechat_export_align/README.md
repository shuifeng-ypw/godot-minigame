# WeChat Export Align 伴侣插件（可选）

配合 `addons/godot-minigame`（`v1.0.4` + `minigame4.7.0.8.tpz`）使用的纯 GDScript `EditorExportPlugin` 后处理伴侣插件。导出微信小游戏后自动执行双分包拆分、包体红线预检以及 iOS 高性能+ 真机兼容性补丁，无需手动修改模板产物。

## 启用方式

1. 将本目录（`wechat_export_align/`）复制到你的 Godot 工程 `res://addons/wechat_export_align/` 下；
2. 在编辑器 **项目 -> 项目设置 -> 插件** 中勾选启用 **WeChat Export Align**；
3. 导出预设中建议在 `exclude_filter` 排除 `addons/wechat_export_align/*`，避免将编辑器插件打包进小游戏分包。

## 开关说明（位于 `export_plugin.gd` 顶部）

| 常量 | 默认值 | 说明 |
| --- | --- | --- |
| `ENABLE_DUAL_SUBPACKAGES` | `true` | 将 `engine/demo-pck.bin` 拆分为独立 `subpackages/game/` 分包，清理残留旧分包目录，重写 `engine/game.js` 与 `game.json` 的 `subpackages`，并校验微信主包 ≤ 4 MiB / 单分包 ≤ 20 MiB / 总包 ≤ 30 MiB 限额 |
| `ENABLE_MAX_DPR_2` | `true` | 将 `engine/godot.js` 与 `godot-loader.js` 的最大像素比钳位至 `2.0`，降低 3x DPR 机型填充开销 |
| `ENABLE_IOS_HIGH_PERF_FLAGS` | `true` | 在 `game.json` 中自动写入 `"iOSHighPerformance": true` 与 `"iOSHighPerformance+": true` |
| `DISABLE_WXGLX_ON_IOS_HIGH_PERF` | `true` | 在 iOS 高性能/高性能+ 模式下自动设置 `__GODOT_DISABLE_WXGLX = true`，切回标准 WebKit `webgl2`，规避宿主 `wxwebgl2` 二次重进着色器句柄串台问题 |
| `USE_NATIVE_LOADING_TO_AVOID_CANVAS_CONFLICT` | `true` | 启动期改用微信原生 `wx.showLoading`，避免 `godot-loader.js` 提前在主屏 Canvas 上创建 GL 上下文引发冲突（关闭后恢复自定义进度条） |

## 始终生效的运行时修复（针对 `minigame4.7.0.8.tpz`）

- 优先调用 `WXWebAssembly.instantiate`（兼容去除前导 `/` 重试），避免在 iOS 高性能+ 独立 WebKit 进程中被原生 `WebAssembly.instantiateStreaming` 抢占卡死首屏；
- 将 `GL.getSource` 替换为有符号 `HEAP32` + `UTF8ToString` 实现，避免缺失 `TextDecoder` 报错及 `-1` 长度越界；
- 为 `engine/godot-sdk.js` 的 `localFetch` 补齐分包路径前导 `/` 失败重试与显式 `Error` 拒绝。
