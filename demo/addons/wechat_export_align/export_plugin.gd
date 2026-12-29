@tool
extends EditorExportPlugin
## 微信小游戏双分包导出对齐与 iOS 高性能+ 兼容补丁伴侣脚本（适配 godot-minigame v1.0.4 + minigame4.7.0.8.tpz）。

const MAIN_PKG_LIMIT_BYTES := 4 * 1024 * 1024
const SUB_PKG_LIMIT_BYTES := 20 * 1024 * 1024
const TOTAL_PKG_LIMIT_BYTES := 30 * 1024 * 1024

## 按需调整以下开关
const ENABLE_DUAL_SUBPACKAGES := true
const ENABLE_MAX_DPR_2 := true
const ENABLE_IOS_HIGH_PERF_FLAGS := true
const DISABLE_WXGLX_ON_IOS_HIGH_PERF := true
const USE_NATIVE_LOADING_TO_AVOID_CANVAS_CONFLICT := true

var _export_dir: String = ""


func _get_name() -> String:
	return "WeChatExportAlign"


func _export_begin(features: PackedStringArray, _is_debug: bool, path: String, _flags: int) -> void:
	_export_dir = ""
	var is_wechat: bool = features.has("wechat")
	if not is_wechat:
		var platform := get_export_platform()
		if platform != null and platform.get_name() == "小游戏":
			is_wechat = true
	if not is_wechat:
		var lower_path := path.to_lower()
		if lower_path.ends_with("game.js") or lower_path.contains("wechat"):
			is_wechat = true
	if not is_wechat:
		return

	var dir_path := path.get_base_dir() if path.get_extension() != "" else path
	if dir_path.begins_with("res://") or dir_path.begins_with("user://"):
		dir_path = ProjectSettings.globalize_path(dir_path)
	elif dir_path != "" and not dir_path.is_absolute_path():
		dir_path = ProjectSettings.globalize_path("res://").path_join(dir_path).simplify_path()
	_export_dir = dir_path


func _export_end() -> void:
	if _export_dir == "":
		return
	var target_dir := _export_dir
	_export_dir = ""
	call_deferred("_run_deferred_align", target_dir)


func _run_deferred_align(target_dir: String) -> void:
	if target_dir == "" or not FileAccess.file_exists(target_dir.path_join("game.json")):
		return

	var result: Dictionary = align_export_dir(target_dir)
	print("[WeChatExportAlign] 包体统计: main=%d B (%.2f MiB), engine=%d B (%.2f MiB), game=%d B (%.2f MiB), total=%d B (%.2f MiB)" % [
		int(result.get("main_bytes", 0)),
		float(result.get("main_bytes", 0)) / 1048576.0,
		int(result.get("engine_bytes", 0)),
		float(result.get("engine_bytes", 0)) / 1048576.0,
		int(result.get("game_bytes", 0)),
		float(result.get("game_bytes", 0)) / 1048576.0,
		int(result.get("total_bytes", 0)),
		float(result.get("total_bytes", 0)) / 1048576.0,
	])
	if not bool(result.get("ok", false)):
		push_warning("[WeChatExportAlign] 对齐或包体校验未通过: %s" % String(result.get("error", "")))


static func _engine_game_js_source() -> String:
	return "\n".join([
		"import './godot-sdk'",
		"import './godot'",
		"const exe = '/engine/godot';",
		"const pack = '/subpackages/game/demo-pck.bin';",
		"if (typeof wx !== 'undefined' && typeof wx.loadSubpackage === 'function') {",
		"\twx.loadSubpackage({",
		"\t\tname: 'game',",
		"\t\tsuccess: () => GODOTSDK.startGame(exe, pack),",
		"\t\tfail: (err) => console.error('[GodotMinigame] Failed to load game subpackage:', err),",
		"\t});",
		"} else {",
		"\tGODOTSDK.startGame(exe, pack);",
		"}",
	]) + "\n"


static func align_export_dir(export_dir: String) -> Dictionary:
	var dir_path := export_dir.strip_edges()
	if dir_path == "" or not DirAccess.dir_exists_absolute(dir_path):
		return _make_result(false, "导出目录不存在: %s" % export_dir, 0, 0, 0, 0)

	var game_subpkg_dir := dir_path.path_join("subpackages/game")
	if ENABLE_DUAL_SUBPACKAGES:
		var src_pck_path := dir_path.path_join("engine/demo-pck.bin")
		var dst_pck_path := game_subpkg_dir.path_join("demo-pck.bin")

		# 1. 将 demo-pck.bin 移入 subpackages/game/（若已在目标位置则保持幂等）
		if FileAccess.file_exists(src_pck_path):
			DirAccess.make_dir_recursive_absolute(game_subpkg_dir)
			if FileAccess.file_exists(dst_pck_path):
				DirAccess.remove_absolute(dst_pck_path)
			var move_err := DirAccess.rename_absolute(src_pck_path, dst_pck_path)
			if move_err != OK:
				return _make_result(false, "无法移动 engine/demo-pck.bin 至 subpackages/game/demo-pck.bin (err=%d)" % move_err, 0, 0, 0, 0)
		elif not FileAccess.file_exists(dst_pck_path):
			return _make_result(false, "缺失核心分包文件 engine/demo-pck.bin 或 subpackages/game/demo-pck.bin", 0, 0, 0, 0)

		# 2. 创建微信分包必需的空入口文件 subpackages/game/game.js
		DirAccess.make_dir_recursive_absolute(game_subpkg_dir)
		var gf := FileAccess.open(game_subpkg_dir.path_join("game.js"), FileAccess.WRITE)
		if gf == null:
			return _make_result(false, "无法写入 subpackages/game/game.js", 0, 0, 0, 0)
		gf.store_string("")
		gf.close()

		# 3. 重写 engine/game.js，先加载 game 分包再启动 Godot
		var engine_js_path := dir_path.path_join("engine/game.js")
		DirAccess.make_dir_recursive_absolute(engine_js_path.get_base_dir())
		var ef := FileAccess.open(engine_js_path, FileAccess.WRITE)
		if ef == null:
			return _make_result(false, "无法写入 engine/game.js", 0, 0, 0, 0)
		ef.store_string(_engine_game_js_source())
		ef.close()

		# 4. 清理旧单包/残留 subpack 文件与目录
		_remove_file_if_exists(dir_path.path_join("engine/empty-tips.bin"))
		_remove_dir_recursive(dir_path.path_join("subpackages/subpack"))
		_remove_dir_recursive(dir_path.path_join("subpacks"))
		_remove_file_if_exists(dir_path.path_join("godot-subpack-managed.json"))
		_remove_file_if_exists(dir_path.path_join(".godot-subpack-managed.json"))

	# 5. 更新 game.json：确保双分包声明及 iOS 高性能双开关（按需）
	var game_json_path := dir_path.path_join("game.json")
	if FileAccess.file_exists(game_json_path) and (ENABLE_DUAL_SUBPACKAGES or ENABLE_IOS_HIGH_PERF_FLAGS):
		var raw_json := FileAccess.get_file_as_string(game_json_path)
		var parsed: Variant = JSON.parse_string(raw_json)
		if parsed is Dictionary:
			var data: Dictionary = parsed
			if ENABLE_DUAL_SUBPACKAGES:
				var existing_subs: Array = data.get("subpackages", []) if data.get("subpackages", null) is Array else []
				var updated_subs: Array = []
				var has_engine := false
				var has_game := false
				for item: Variant in existing_subs:
					if item is Dictionary:
						var entry: Dictionary = item
						var sub_name := String(entry.get("name", ""))
						if sub_name == "subpack":
							continue
						if sub_name == "engine":
							has_engine = true
							entry["root"] = "engine/"
						elif sub_name == "game":
							has_game = true
							entry["root"] = "subpackages/game/"
						updated_subs.append(entry)
					else:
						updated_subs.append(item)
				if not has_engine:
					updated_subs.append({"name": "engine", "root": "engine/"})
				if not has_game:
					updated_subs.append({"name": "game", "root": "subpackages/game/"})
				data["subpackages"] = updated_subs
			if ENABLE_IOS_HIGH_PERF_FLAGS:
				data["iOSHighPerformance"] = true
				data["iOSHighPerformance+"] = true
			var formatted_json := JSON.stringify(data, "  ") + "\n"
			if formatted_json != raw_json:
				var jf := FileAccess.open(game_json_path, FileAccess.WRITE)
				if jf == null:
					return _make_result(false, "无法写入 game.json", 0, 0, 0, 0)
				jf.store_string(formatted_json)
				jf.close()

	# 6. 可选钳位最大渲染像素比为 2
	if ENABLE_MAX_DPR_2:
		_clamp_export_dpr(dir_path)

	# 7. 修复 iOS 高性能/高性能+ 模式运行时兼容性问题
	_fix_ios_high_perf_runtime(dir_path)

	# 8. 统计主包、engine 分包、game 分包与总包字节数并校验微信硬限额
	var engine_bytes: int = _dir_size_bytes(dir_path.path_join("engine"))
	var game_bytes: int = _dir_size_bytes(game_subpkg_dir) if ENABLE_DUAL_SUBPACKAGES else 0
	var total_bytes: int = _dir_size_bytes(dir_path)
	var main_bytes: int = maxi(0, total_bytes - engine_bytes - game_bytes)

	var errors := PackedStringArray()
	if main_bytes > MAIN_PKG_LIMIT_BYTES:
		errors.append("主包体积超限: %d B > %d B (4 MiB)" % [main_bytes, MAIN_PKG_LIMIT_BYTES])
	if engine_bytes > SUB_PKG_LIMIT_BYTES:
		errors.append("engine 分包体积超限: %d B > %d B (20 MiB)" % [engine_bytes, SUB_PKG_LIMIT_BYTES])
	if ENABLE_DUAL_SUBPACKAGES and game_bytes > SUB_PKG_LIMIT_BYTES:
		errors.append("game 分包体积超限: %d B > %d B (20 MiB)" % [game_bytes, SUB_PKG_LIMIT_BYTES])
	if total_bytes > TOTAL_PKG_LIMIT_BYTES:
		errors.append("总包体积超限: %d B > %d B (30 MiB)" % [total_bytes, TOTAL_PKG_LIMIT_BYTES])

	return _make_result(errors.is_empty(), "; ".join(errors), main_bytes, engine_bytes, game_bytes, total_bytes)


static func _clamp_export_dpr(dir_path: String) -> void:
	var godot_js_path := dir_path.path_join("engine/godot.js")
	if FileAccess.file_exists(godot_js_path):
		var src := FileAccess.get_file_as_string(godot_js_path)
		var updated := src.replace(
			"if(info&&info.pixelRatio){return info.pixelRatio}",
			"if(info&&info.pixelRatio){return Math.min(2,info.pixelRatio)}",
		).replace(
			"return window.devicePixelRatio||1},isFullscreen:",
			"return Math.min(2,window.devicePixelRatio||1)},isFullscreen:",
		)
		if updated != src:
			var wf := FileAccess.open(godot_js_path, FileAccess.WRITE)
			if wf != null:
				wf.store_string(updated)
				wf.close()

	var loader_js_path := dir_path.path_join("godot-loader.js")
	if FileAccess.file_exists(loader_js_path):
		var lsrc := FileAccess.get_file_as_string(loader_js_path)
		var lupdated := lsrc.replace(
			"gameGlobal.__godotMinigamePixelRatio = ratio;",
			"const clampedRatio = Math.min(2, ratio);\n            gameGlobal.__godotMinigamePixelRatio = clampedRatio;",
		).replace(
			"this.syncWindowDevicePixelRatio(ratio);\n            return ratio;",
			"this.syncWindowDevicePixelRatio(clampedRatio);\n            return clampedRatio;",
		)
		if lupdated != lsrc:
			var lf := FileAccess.open(loader_js_path, FileAccess.WRITE)
			if lf != null:
				lf.store_string(lupdated)
				lf.close()


static func _fix_ios_high_perf_runtime(dir_path: String) -> void:
	# 1) 修复 iOS 高性能+ 模式下 WebAssembly.instantiateStreaming 抢占 WXWebAssembly 及 GL.getSource 解码兼容
	var godot_js_path := dir_path.path_join("engine/godot.js")
	if FileAccess.file_exists(godot_js_path):
		var src := FileAccess.get_file_as_string(godot_js_path)
		var updated := src
		if not updated.contains("__wxWasm"):
			updated = updated.replace(
				"if (typeof (WebAssembly.instantiateStreaming) !== 'undefined') {",
				"const __wxWasm = (typeof WXWebAssembly !== 'undefined' && WXWebAssembly) || (typeof GameGlobal !== 'undefined' && GameGlobal.WXWebAssembly); if (!(__wxWasm && typeof __wxWasm.instantiate === 'function') && typeof (WebAssembly.instantiateStreaming) !== 'undefined') {",
			).replace(
				"WebAssembly.instantiate(loadPath + \".wasm.br\", imports).then(done);",
				"const __p1 = loadPath + \".wasm.br\", __p2 = __p1.replace(/^\\/+/, \"\"); (__wxWasm ? __wxWasm.instantiate(__p1, imports).catch(function (e) { return __p2 !== __p1 ? __wxWasm.instantiate(__p2, imports) : Promise.reject(e); }) : WebAssembly.instantiate(__p1, imports)).then(done);",
			).replace(
				"loadPromise = preloader.loadPromise(`${loadPath}.wasm.br`, size, true);",
				"loadPromise = ((typeof WXWebAssembly !== 'undefined' && WXWebAssembly) || (typeof GameGlobal !== 'undefined' && GameGlobal.WXWebAssembly)) ? Promise.resolve({}) : preloader.loadPromise(`${loadPath}.wasm.br`, size, true);",
			).replace(
				"const wasm_buffer = response.data;",
				"const wasm_buffer = response ? response.data : undefined;",
			)
		if not updated.contains("__wxPatchGetSource"):
			updated = updated.replace(
				"installWXGLXPatches();addOnPostRun(function(){GL.getSource=(shader,count,string,length)=>{let source=\"\";for(let i=0;i<count;++i){const ptr=HEAPU32[string+i*4>>2];const len=length?HEAPU32[length+i*4>>2]:undefined;if(len){const endPtr=ptr+len;const slice=HEAPU8.buffer instanceof ArrayBuffer?HEAPU8.subarray(ptr,endPtr):HEAPU8.slice(ptr,endPtr);source+=UTF8Decoder.decode(slice)}else{source+=UTF8ToString(ptr,len)}}return source}});",
				"function __wxPatchGetSource(){if(typeof GL===\"undefined\")return;GL.getSource=(shader,count,string,length)=>{let source=\"\";for(let i=0;i<count;++i){const ptr=HEAPU32[string+i*4>>2];const len=length?HEAP32[length+i*4>>2]:-1;if(len>0){source+=UTF8ToString(ptr,len)}else if(len<0){source+=UTF8ToString(ptr)}}return source}}installWXGLXPatches();__wxPatchGetSource();addOnPostRun(__wxPatchGetSource);",
			)
		if updated != src:
			var wf := FileAccess.open(godot_js_path, FileAccess.WRITE)
			if wf != null:
				wf.store_string(updated)
				wf.close()

	# 2) 兼容 iOS FileSystemManager.readFile 对分包路径前导斜杠 '/' 的解析差异
	var sdk_js_path := dir_path.path_join("engine/godot-sdk.js")
	if FileAccess.file_exists(sdk_js_path):
		var ssrc := FileAccess.get_file_as_string(sdk_js_path)
		if not ssrc.contains("readFile failed: "):
			var supdated := ssrc.replace(
				"localFetch:e=>new Promise(((t,s)=>{r.readFile({filePath:e,complete:e=>{t(e.data)}})}))",
				"localFetch:e=>new Promise(((t,s)=>{const p2=String(e).replace(/^\\/+/,\"\");r.readFile({filePath:e,complete:o=>{if(o&&o.data)t(o.data);else if(p2!==e)r.readFile({filePath:p2,complete:o2=>{o2&&o2.data?t(o2.data):s(new Error(\"readFile failed: \"+e))}});else s(new Error(\"readFile failed: \"+e))}})}))",
			)
			if supdated != ssrc:
				var sf := FileAccess.open(sdk_js_path, FileAccess.WRITE)
				if sf != null:
					sf.store_string(supdated)
					sf.close()

	# 3) 可选改用 wx.showLoading 避免 godot-loader.js 提前在主屏 canvas 上创建 GL 上下文
	if USE_NATIVE_LOADING_TO_AVOID_CANVAS_CONFLICT:
		var loader_js_path := dir_path.path_join("godot-loader.js")
		if FileAccess.file_exists(loader_js_path):
			var lsrc := FileAccess.get_file_as_string(loader_js_path)
			if not lsrc.contains("__useNativeLoading"):
				var lupdated := lsrc.replace(
					"            gameGlobal.__godotMinigameWXGLXEnabled = useWXGLX;\n            const contextType = useWXGLX ? \"wxwebgl2\" : \"webgl2\";\n            this.gl = this.onScreenCanvas.getContext(contextType, attrs);",
					"            gameGlobal.__godotMinigameWXGLXEnabled = useWXGLX;\n            if (wxApi && typeof wxApi.showLoading === \"function\") {\n                this.gl = null;\n                this.__useNativeLoading = true;\n                try { wxApi.showLoading({ title: this.currentText || \"加载中...\", mask: false }); } catch (e) {}\n                return;\n            }\n            const contextType = useWXGLX ? \"wxwebgl2\" : \"webgl2\";\n            this.gl = this.onScreenCanvas.getContext(contextType, attrs);",
				).replace(
					"        render() {\n            if (!this.gl) {\n                return;\n            }",
					"        render() {\n            if (!this.gl || this.cleanedUp) {\n                return;\n            }",
				).replace(
					"        cleanup() {\n            windowObject.removeEventListener(\"resize\", this.resizeHandler);\n\n            if (!this.gl) {\n                return;\n            }",
					"        cleanup() {\n            this.cleanedUp = true;\n            windowObject.removeEventListener(\"resize\", this.resizeHandler);\n            if (this.__useNativeLoading) {\n                this.__useNativeLoading = false;\n                try { if (wxApi && typeof wxApi.hideLoading === \"function\") wxApi.hideLoading(); } catch (e) {}\n            }\n\n            if (!this.gl) {\n                return;\n            }",
				).replace(
					"            this.gl.clear(this.gl.COLOR_BUFFER_BIT);\n        }",
					"            this.gl.clear(this.gl.COLOR_BUFFER_BIT);\n            this.gl = null;\n        }",
				)
				if lupdated != lsrc:
					var lf := FileAccess.open(loader_js_path, FileAccess.WRITE)
					if lf != null:
						lf.store_string(lupdated)
						lf.close()

	# 4) 可选在 iOS 高性能/高性能+ 模式下禁用 wxwebgl2 (EmscriptenGLX)，改用标准 WebKit webgl2
	if DISABLE_WXGLX_ON_IOS_HIGH_PERF:
		var glx_cfg_path := dir_path.path_join("glx-config.js")
		if FileAccess.file_exists(glx_cfg_path):
			var gsrc := FileAccess.get_file_as_string(glx_cfg_path)
			if not gsrc.contains("isIOSHighPerformanceMode"):
				var gupdated := gsrc.replace(
					"if (gameGlobal.__GODOT_DISABLE_WXGLX === undefined) {\n    gameGlobal.__GODOT_DISABLE_WXGLX = false;\n}",
					"if (gameGlobal.__GODOT_DISABLE_WXGLX === undefined) {\n    gameGlobal.__GODOT_DISABLE_WXGLX = Boolean(gameGlobal.isIOSHighPerformanceMode || gameGlobal.isIOSHighPerformanceModePlus);\n}",
				)
				if gupdated != gsrc:
					var gf := FileAccess.open(glx_cfg_path, FileAccess.WRITE)
					if gf != null:
						gf.store_string(gupdated)
						gf.close()


static func _make_result(
	ok: bool,
	error: String,
	main_bytes: int,
	engine_bytes: int,
	game_bytes: int,
	total_bytes: int
) -> Dictionary:
	return {
		"ok": ok,
		"error": error,
		"main_bytes": main_bytes,
		"engine_bytes": engine_bytes,
		"game_bytes": game_bytes,
		"total_bytes": total_bytes,
	}


static func _remove_file_if_exists(file_path: String) -> void:
	if FileAccess.file_exists(file_path):
		DirAccess.remove_absolute(file_path)


static func _remove_dir_recursive(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.include_navigational = false
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


static func _dir_size_bytes(dir_path: String) -> int:
	if not DirAccess.dir_exists_absolute(dir_path):
		return 0
	var total := 0
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return 0
	dir.include_hidden = true
	dir.include_navigational = false
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			total += _dir_size_bytes(full)
		else:
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				total += f.get_length()
				f.close()
		entry = dir.get_next()
	dir.list_dir_end()
	return total
