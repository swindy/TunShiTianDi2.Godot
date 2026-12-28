extends RefCounted
## 启动时在后台读表，主场景按需接手。地图预览也可以直接从这里读取。
## system 表由 data/spec/ 规范化静态玩法表适配还原，其余表仍按 ROM 导出格式加载。
const SpecData = preload("res://game/state/spec_data.gd")
const TABLES := {
	"index": "res://data/maps/index.json",
	"doors": "res://data/maps/doors.json",
	"door_facing": "res://data/maps/door_facing.json",
	"people": "res://data/world/people.json",
	"chapter_one": "res://data/story/chapter_one.json",
	"ui": "res://data/ui/layout.json",
}

var _tables := {}


static func integers(value):
	return SpecData.integers(value)


func prepare() -> void:
	for key in TABLES:
		_tables[key] = _read_table(key)
	_tables["system"] = SpecData.system()


func table(key: String) -> Variant:
	if not _tables.has(key):
		return _read_table(key)
	var data = _tables[key]
	_tables.erase(key)
	return data


func _read_table(key: String) -> Variant:
	if key == "system":
		return SpecData.system()
	# 队伍和地图会改动各自的数据，不能写到另一局共用的 JSON 资源上。
	var source := ResourceLoader.load(TABLES[key], "JSON", ResourceLoader.CACHE_MODE_IGNORE) as JSON
	return integers(source.data) if key == "ui" else source.data
