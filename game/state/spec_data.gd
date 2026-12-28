extends RefCounted
## data/spec/ 规范化静态玩法表 → 运行时原表结构的适配层。
## 业务脚本继续按 ROM 整数下标与原有字段名访问；策划表里的派生字段、
## 中英文枚举与复刻/敌方专用道具不会改变运行时行为。
## 由 tools/build_spec_tables.py 生成并做逐字段等价性校验。

const ROOT := "res://data/spec/"

# 规范化字段 → ROM 原字段。只还原原表字段，隔离策划专用列。
const GENERAL_KEYS := {
	"name": "name", "strength": "strength", "iq": "iq", "speed": "speed",
	"enemy": "enemy", "army": "army", "enemy_magic": "enemyMagic",
	"enemy_tp": "enemyTP", "ap": "ap", "ac": "ac", "school": "school",
	"terrain": "terrain", "weapon": "weapon", "region": "region",
	"loot": "loot", "image": "image", "face": "face",
	"blank_label": "blankLabel",
}
const ITEM_KEYS := {"name": "name", "price": "price", "type": "type", "power": "power"}
const SPELL_KEYS := {
	"name": "name", "level": "level", "kind": "kind",
	"cost": "cost", "target": "target", "power": "power",
}
const TROOP_KEYS := {"hp": "hp", "base": "base", "ap": "ap", "ac": "ac"}
const TOWN_KEYS := {"arms": "arms", "goods": "goods", "inn": "inn", "train": "train", "goal": "goal"}
const JP_ITEM_FIELDS := {"casts": "casts", "targets": "target", "heal": "heal", "uses": "uses"}


static func integers(value):
	if value is float and value == floor(value):
		return int(value)
	if value is Array or value is Dictionary:
		for k in range(value.size()) if value is Array else value.keys():
			value[k] = integers(value[k])
	return value


static func _doc(name: String):
	# 与 GameData 一致：跳过资源缓存，避免跨局写入污染 JSON 资源。
	var source := ResourceLoader.load(ROOT + name + ".json", "JSON", ResourceLoader.CACHE_MODE_IGNORE) as JSON
	if source == null:
		push_error("无法读取规范化表 " + ROOT + name + ".json")
		return {}
	return integers(source.data)


static func _pick(row: Dictionary, mapping: Dictionary) -> Dictionary:
	var out := {}
	for key in mapping:
		if row.has(key):
			out[mapping[key]] = row[key]
	return out


static func _indexed(name: String, size: int, mapping: Dictionary, origin: String = "") -> Array:
	var out := []
	out.resize(size)
	for i in size:
		out[i] = {}
	for row: Dictionary in _doc(name):
		var id: int = int(row.id)
		if id < 0 or id >= size:
			continue
		if origin != "" and row.get("origin") != origin:
			# 的卢马占用 ROM 空槽时回填原槽数据，保持 system.items 逐字段等价。
			if row.get("overrides_rom_slot") and row.has("rom_slot"):
				out[id] = row.rom_slot.duplicate(true)
			continue
		out[id] = _pick(row, mapping)
	return out


static func _sparse(name: String, size: int, field: String) -> Array:
	var out := []
	out.resize(size)
	for i in size:
		out[i] = []
	for row: Dictionary in _doc(name):
		var id: int = int(row.id)
		if id >= 0 and id < size:
			out[id] = row[field]
	return out


## 还原 system.json 的 19 组顶层表，供 GameData.table("system") 使用。
static func system() -> Dictionary:
	var prog: Dictionary = _doc("progression")
	var world: Dictionary = _doc("world_items")
	var battles := []
	battles.resize(128)
	for row: Dictionary in _doc("battles"):
		battles[int(row.id)] = row.enemies
	return {
		"source": prog.rom_source,
		"generals": _indexed("generals", 256, GENERAL_KEYS),
		"items": _indexed("items", 128, ITEM_KEYS, "rom"),
		"spells": _indexed("spells", 53, SPELL_KEYS),
		"schools": _sparse("schools", 11, "spells"),
		"soldiers": prog.soldiers,
		"growth": prog.growth,
		"xp": prog.xp,
		"bags": world.bags,
		"initial": prog.initial,
		"shops": _sparse("shops", 40, "items"),
		"town": _indexed("town", 160, TOWN_KEYS),
		"chests": world.chests,
		"hidden": world.hidden,
		"warehouseDoors": world.warehouseDoors,
		"battles": battles,
		"troops": _indexed("troops", 7, TROOP_KEYS),
		"patrols": _sparse("patrols", 7, "officers"),
		"rules": _doc("rules"),
	}


## 还原 battle/jp_items.json，供 combat_items.gd 使用。
static func jp_items() -> Dictionary:
	var out := {"casts": {}, "targets": {}, "heal": {}, "uses": {}}
	for row: Dictionary in _doc("items"):
		if row.get("origin") != "rom":
			continue
		var key := str(row.id)
		for target in JP_ITEM_FIELDS:
			var value = row.get(JP_ITEM_FIELDS[target])
			if value != null:
				out[target][key] = value
	var rules: Dictionary = _doc("battle_item_rules")
	for key in rules:
		out[key] = rules[key]
	return out


## 还原 battle/jp_formations.json，供 formation_rules.gd 使用。
static func jp_formations() -> Dictionary:
	var doc: Dictionary = _doc("formations")
	var shared: Dictionary = doc.shared
	var out := {
		"retreat": shared.retreat,
		"timers": shared.timers,
		"walk_special": shared.walk_special,
		"positions": [],
		"y": [],
	}
	for row: Dictionary in doc.formations:
		out.positions.append(row.positions)
		out.y.append(row.y)
	return out
