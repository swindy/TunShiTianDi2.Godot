extends SceneTree
## 引擎内回归：验证 data/spec/ 适配还原的运行时结构与原 ROM 导出表完全等价。
## 用法：godot --headless --path <工程目录> --script res://tools/check_spec_runtime.gd

const SpecData = preload("res://game/state/spec_data.gd")
const GameData = preload("res://game/state/game_data.gd")

var failures := 0


func check(valid: bool, message: String) -> void:
	if not valid:
		printerr("FAIL ", message)
		failures += 1


func source_data(path: String) -> Variant:
	var json := load(path) as JSON
	if json == null:
		check(false, "无法加载 " + path)
		return {}
	return GameData.integers(json.data)


func _initialize() -> void:
	var system := SpecData.system()
	check(system == source_data("res://data/system.json"), "SpecData.system() 与 system.json 不一致")

	var items := SpecData.jp_items()
	check(
		SpecData.integers(items) == source_data("res://data/battle/jp_items.json"),
		"SpecData.jp_items() 与 jp_items.json 不一致"
	)

	var formations := SpecData.jp_formations()
	check(
		SpecData.integers(formations) == source_data("res://data/battle/jp_formations.json"),
		"SpecData.jp_formations() 与 jp_formations.json 不一致"
	)

	var data := GameData.new()
	data.prepare()
	var first: Dictionary = data.table("system")
	var second: Dictionary = data.table("system")
	check(first == system, "GameData.table(\"system\") 与 SpecData.system() 不一致")
	check(second == system, "GameData 二次读取应重新加载")

	print("SPEC RUNTIME ", 5, " checks, ", failures, " failures")
	quit(0 if failures == 0 else 1)
