#!/usr/bin/env python3
"""从 ROM 导出表与复刻扩展常量生成 data/spec/ 规范化静态玩法表。

只读取源数据，不修改运行时所用的 system.json / jp_*.json。
重新运行本脚本即可在源表更新后同步规范化表；verify() 会做逐字段反向比对。

用法：
    python tools/build_spec_tables.py
    python tools/build_spec_tables.py --check   # 只校验当前生成结果与源表一致
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
SPEC = DATA / "spec"
GAME = ROOT / "game"

SOURCE_FILES = [
    "data/system.json",
    "data/battle/jp_items.json",
    "data/battle/jp_formations.json",
    "game/state/army.gd",
    "game/state/enemy_gear.gd",
]


def load_json(rel: str):
    return json.loads((ROOT / rel).read_text(encoding="utf-8"))


def write_json(path: Path, obj) -> None:
    path.write_text(
        json.dumps(obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


# ---------------------------------------------------------------------------
# 枚举定义（语义来源于 game/state/army.gd、combat_items.gd、battle.gd、field_paint.gd）
# ---------------------------------------------------------------------------

ITEM_TYPE = {
    "0": "misc",
    "1": "sword",
    "2": "axe",
    "3": "spear",
    "4": "bow",
    "5": "blade",
    "128": "armor",
    "129": "helmet",
    "130": "shield",
    "136": "treasure",
}
ITEM_TYPE_ZH = {
    "0": "杂物/宝物",
    "1": "剑",
    "2": "斧",
    "3": "枪",
    "4": "弓",
    "5": "刀",
    "128": "护甲",
    "129": "头盔",
    "130": "盾牌",
    "136": "宝物",
}
WEAPON = {"0": "none", "1": "sword", "2": "axe", "3": "spear", "4": "bow", "5": "blade"}
WEAPON_ZH = {"0": "无", "1": "剑", "2": "斧", "3": "枪", "4": "弓", "5": "刀"}
GEAR_SLOT = {
    "0": "weapon",
    "1": "armor",
    "2": "helmet",
    "3": "shield",
    "4": "treasure_1",
    "5": "treasure_2",
}
GEAR_SLOT_ZH = {
    "0": "武器",
    "1": "护甲",
    "2": "头盔",
    "3": "盾牌",
    "4": "宝物一",
    "5": "宝物二",
}
SPELL_KIND = {
    "0": "fire",
    "1": "water",
    "2": "earth",
    "3": "heal",
    "4": "formation",
    "5": "support",
}
SPELL_KIND_ZH = {
    "0": "火计",
    "1": "水计",
    "2": "落石/木计",
    "3": "恢复计",
    "4": "阵型",
    "5": "辅助/状态计",
}
SPELL_TARGET = {"0": "none", "1": "ally_single", "128": "enemy_all"}
SPELL_TARGET_ZH = {"0": "无目标", "1": "我方单体", "128": "敌方全体"}
ITEM_TARGET = {"-1": "forbidden", "0": "no_selection", "1": "ally", "128": "enemy"}
ITEM_TARGET_ZH = {"-1": "不允许", "0": "不选人", "1": "选我方", "128": "选敌方"}
SCHOOL = {"0": "none", **{str(i): f"school_{i}" for i in range(1, 11)}}
GENERAL_TERRAIN = {"-1": "none", "0": "plain", "1": "mountain", "2": "forest", "3": "water"}
GENERAL_TERRAIN_ZH = {"-1": "无", "0": "平", "1": "山", "2": "林", "3": "水"}
REGION = {str(i): f"region_{i}" for i in range(7)}

SPECIAL_IDS = {
    "empty_slot": 252,
    "special_enemy": 253,
    "all_targets_flag": 128,
    "dilu": 0x4F,
    "red_hare": 0x50,
    "white_horse": 0x51,
    "mengde_book": 0x4E,
    "speed_boots": 0x52,
    "xiang_yu_gloves": 0x53,
    "imperial_seal": 0x80,
    "crossbow": 0x3F,
    "manual": 0x69,
    "rain_book": 0x6A,
    "secret_book": 0x71,
    "stratagem_bag": 0x77,
}

# 复刻新增道具，与 game/state/army.gd 顶部常量保持一致
REMAKE_ITEMS = {
    0x4F: {"name": "的卢马", "price": 0, "type": 136, "power": 0},
    0x80: {"name": "传国玉玺", "price": 0, "type": 0, "power": 0},
}

FIELD_MAP = {
    "generals": {
        "name": "name", "strength": "strength", "iq": "iq", "speed": "speed",
        "enemy": "enemy", "army": "army", "enemyMagic": "enemy_magic",
        "enemyTP": "enemy_tp", "ap": "ap", "ac": "ac", "school": "school",
        "terrain": "terrain", "weapon": "weapon", "region": "region",
        "loot": "loot", "image": "image", "face": "face",
        "blankLabel": "blank_label",
    },
    "items": {"name": "name", "price": "price", "type": "type", "power": "power"},
    "spells": {
        "name": "name", "level": "level", "kind": "kind", "cost": "cost",
        "target": "target", "power": "power",
    },
    "troops": {"hp": "hp", "base": "base", "ap": "ap", "ac": "ac"},
    "town": {"arms": "arms", "goods": "goods", "inn": "inn", "train": "train", "goal": "goal"},
}


def enum_lookup(table: dict, value, fallback: str = "unknown") -> str:
    return table.get(str(value), f"{fallback}_{value}")


def parse_enemy_items() -> dict[int, dict]:
    """解析 game/state/enemy_gear.gd 中 const ITEMS 的敌方专用装备条目。"""
    text = (GAME / "state" / "enemy_gear.gd").read_text(encoding="utf-8")
    pattern = re.compile(
        r'^\s*(\d+):\s*\{"name":\s*"([^"]+)",\s*"type":\s*(\d+),\s*"power":\s*(\d+)\}',
        re.M,
    )
    return {
        int(m.group(1)): {
            "name": m.group(2), "type": int(m.group(3)), "power": int(m.group(4))
        }
        for m in pattern.finditer(text)
    }


def build_enums() -> dict:
    school_zh = {"0": "无"}
    school_representatives = {}
    for i in range(1, 11):
        members = _school_members(i)
        names = []
        for g in members:
            label = f"{g['name']}#{g['id']}" if g["name"] in names else g["name"]
            if label not in names:
                names.append(label)
        school_representatives[str(i)] = names
        school_zh[str(i)] = f"派系{i}（{'/'.join(names[:3])}）"
    return {
        "note": "JSON 键为原始整数值的字符串形式；保留整数 ID 以便与 system.json / 存档 / ROM 地址互相对应。",
        "item_type": ITEM_TYPE,
        "item_type_zh": ITEM_TYPE_ZH,
        "gear_slot": GEAR_SLOT,
        "gear_slot_zh": GEAR_SLOT_ZH,
        "weapon": WEAPON,
        "weapon_zh": WEAPON_ZH,
        "spell_kind": SPELL_KIND,
        "spell_kind_zh": SPELL_KIND_ZH,
        "spell_target": SPELL_TARGET,
        "spell_target_zh": SPELL_TARGET_ZH,
        "item_target": ITEM_TARGET,
        "item_target_zh": ITEM_TARGET_ZH,
        "school": SCHOOL,
        "school_zh": school_zh,
        "general_terrain": GENERAL_TERRAIN,
        "general_terrain_zh": GENERAL_TERRAIN_ZH,
        "region": REGION,
        "special_ids": SPECIAL_IDS,
        "formation_spell_range": [21, 30],
        "army_code": {
            "soldier_max": 127,
            "growth_base": 128,
            "note": "army<128 时取 soldiers[army]；army>=128 时取 growth[(army & 127)][level-1]",
        },
        "school_representatives": school_representatives,
        "school_note": "派系 1~10 的原版无名称，此处按可学习该派系计策的武将命名，仅便于策划识别。",
    }


_SCHOOL_CACHE = {}


def _school_members(school: int) -> list[dict]:
    if not _SCHOOL_CACHE:
        s = load_json("data/system.json")
        _SCHOOL_CACHE.update(
            {
                i: [{**g, "id": idx} for idx, g in enumerate(s["generals"]) if g and g["school"] == i]
                for i in range(11)
            }
        )
    return _SCHOOL_CACHE.get(school, [])


def build_generals(s: dict) -> list[dict]:
    out = []
    for i, raw in enumerate(s["generals"]):
        if not raw:
            continue
        row = {FIELD_MAP["generals"][k]: v for k, v in raw.items()}
        row = {"id": i, **row}
        army = raw["army"]
        row["weapon_type"] = enum_lookup(WEAPON, raw["weapon"])
        row["school_name"] = enum_lookup(SCHOOL, raw["school"])
        row["terrain_type"] = enum_lookup(GENERAL_TERRAIN, raw["terrain"])
        row["army_source"] = "soldier" if army < 128 else "growth"
        row["army_growth_index"] = None if army < 128 else (army & 127)
        out.append(row)
    return out


def build_items(s: dict, jp: dict, enemy_items: dict[int, dict]) -> list[dict]:
    out = []
    casts = {int(k): v for k, v in jp["casts"].items()}
    targets = {int(k): v for k, v in jp["targets"].items()}
    heals = {int(k): v for k, v in jp["heal"].items()}
    uses = {int(k): v for k, v in jp["uses"].items()}
    ids = sorted(set(range(len(s["items"]))) | set(REMAKE_ITEMS) | set(enemy_items))
    for i in ids:
        if i in REMAKE_ITEMS:
            raw = REMAKE_ITEMS[i]
            origin = "remake"
        elif i in enemy_items:
            raw = enemy_items[i]
            origin = "enemy_only"
        else:
            raw = s["items"][i]
            origin = "rom"
        row = {
            "id": i,
            **{FIELD_MAP["items"][k]: v for k, v in raw.items()},
            "type_name": enum_lookup(ITEM_TYPE, raw["type"]),
            "casts": casts.get(i),
            "target": targets.get(i),
            "heal": heals.get(i),
            "uses": uses.get(i),
            "origin": origin,
        }
        if i == 0x4F:
            row["overrides_rom_slot"] = True
            row["rom_slot"] = {
                FIELD_MAP["items"][k]: v for k, v in s["items"][i].items()
            }
        out.append(row)
    return out


def build_spells(s: dict) -> list[dict]:
    out = []
    for i, raw in enumerate(s["spells"]):
        if not raw:
            continue
        row = {
            "id": i,
            **{FIELD_MAP["spells"][k]: v for k, v in raw.items()},
            "kind_name": enum_lookup(SPELL_KIND, raw["kind"]),
            "target_name": enum_lookup(SPELL_TARGET, raw["target"]),
            "formation_id": i - 21 if 21 <= i <= 30 else None,
        }
        out.append(row)
    return out


def build_formations(s: dict, jp: dict) -> dict:
    names = [s["spells"][21 + i]["name"] for i in range(10)]
    records = [
        {"id": i, "name": names[i], "spell_id": 21 + i,
         "positions": jp["positions"][i], "y": jp["y"][i]}
        for i in range(10)
    ]
    return {
        "formations": records,
        "shared": {
            "retreat": jp["retreat"],
            "timers": jp["timers"],
            "walk_special": jp["walk_special"],
        },
        "shared_note": "retreat / timers / walk_special 为 10 个阵型共用的战场参数表，不按阵型拆分。",
    }


def build_troops(s: dict) -> list[dict]:
    return [
        {"id": i, **{FIELD_MAP["troops"][k]: v for k, v in raw.items()}}
        for i, raw in enumerate(s["troops"]) if raw
    ]


def build_battles(s: dict) -> list[dict]:
    return [{"id": i, "enemies": row} for i, row in enumerate(s["battles"])]


def build_patrols(s: dict) -> list[dict]:
    return [{"id": i, "officers": row} for i, row in enumerate(s["patrols"]) if row]


def build_town(s: dict) -> list[dict]:
    return [
        {"id": i, **{FIELD_MAP["town"][k]: v for k, v in raw.items()}}
        for i, raw in enumerate(s["town"]) if raw
    ]


def build_shops(s: dict) -> list[dict]:
    return [{"id": i, "items": row} for i, row in enumerate(s["shops"]) if row]


def build_schools(s: dict) -> list[dict]:
    return [{"id": i, "spells": row} for i, row in enumerate(s["schools"]) if row]


def build_progression(s: dict) -> dict:
    return {
        "rom_source": s["source"],
        "soldiers": s["soldiers"],
        "growth": s["growth"],
        "xp": s["xp"],
        "initial": s["initial"],
    }


def build_rules(s: dict) -> dict:
    return s["rules"]


def build_world_items(s: dict) -> dict:
    return {
        "chests": s["chests"],
        "hidden": s["hidden"],
        "warehouseDoors": s["warehouseDoors"],
        "bags": s["bags"],
    }


def build_battle_item_rules(jp: dict) -> dict:
    return {k: jp[k] for k in ["critical", "restore", "smoke", "appear", "vanish"]}


def build_manifest(s: dict) -> dict:
    return {
        "generated_by": "tools/build_spec_tables.py",
        "purpose": "运行时静态玩法表（由 game/state/spec_data.gd 适配还原）与策划可读规范化表；位图与其他 ROM 导出表保持原样。",
        "rom_source": s["source"],
        "sources": {rel: sha256(ROOT / rel) for rel in SOURCE_FILES},
        "id_policy": "保留 ROM 整数 ID，并在每条记录中显式写出 id 字段；武将/道具/计策等空槽按定长数组下标还原，稀疏表（schools/patrols/shops/battles）保留下标对齐。",
        "field_maps": FIELD_MAP,
        "derived_fields": {
            "generals.weapon_type": "由 enums.weapon[weapon] 生成",
            "generals.school_name": "由 enums.school[school] 生成",
            "generals.terrain_type": "由 enums.general_terrain[terrain] 生成",
            "generals.army_source": "army < 128 → soldier，否则 growth",
            "generals.army_growth_index": "army >= 128 时为 army & 127，否则 null",
            "items.type_name": "由 enums.item_type[type] 生成",
            "items.casts/target/heal/uses": "从 battle/jp_items.json 按道具 ID 合并；未配置则为 null",
            "items.origin": "rom=ROM 导出表，remake=复刻新增/覆盖，enemy_only=敌方专用装备",
            "items.rom_slot": "0x4F 的卢马覆盖 ROM 空槽时保留的原槽数据，供适配层还原 system.items[0x4F]",
            "spells.kind_name": "由 enums.spell_kind[kind] 生成",
            "spells.target_name": "由 enums.spell_target[target] 生成",
            "spells.formation_id": "阵型计策 21..30 对应 0..9，其余为 null",
        },
        "field_notes": {
            "items.type=0": "不可装备的杂项，包含金钱占位、消耗药品与剧情关键道具，由 army.gd:197 slot() 返回 -1。",
            "items.target": "-1 不允许、0 不选人、1 选我方、128 选敌方；施放计策类道具与 0x5e~0x61 在 combat_items.gd:25 中固定返回 0，故不在 targets 表内。",
            "generals.enemy": "保留 ROM 原字段，未做语义重命名，含义以原版数值表为准。",
            "troops.hp": "4 个兵力档位；troops.base: 3 项基础参数；troops.ac: 5 项防御档位。",
            "town.arms": "武器店商品表 ID（指向 shops.id）；town.goods: 道具店商品表 ID。",
            "town.train": "默认 1，表示无训练设施。",
            "battles.enemies": "5 槽敌将 ID；252=空位哨兵，253=特殊敌兵/剧情队首，0=空编组。",
        },
        "runtime_adapter": "game/state/spec_data.gd 将本目录还原为 system / jp_items / jp_formations 的原运行时结构；策划扩展字段（origin、派生语义字段、复刻/敌方专用道具）不改变运行时行为。",
    }


def generate() -> dict:
    s = load_json("data/system.json")
    jp_items = load_json("data/battle/jp_items.json")
    jp_form = load_json("data/battle/jp_formations.json")
    enemy_items = parse_enemy_items()

    spec: dict = {}
    spec["enums.json"] = build_enums()
    spec["generals.json"] = build_generals(s)
    spec["items.json"] = build_items(s, jp_items, enemy_items)
    spec["spells.json"] = build_spells(s)
    spec["schools.json"] = build_schools(s)
    spec["progression.json"] = build_progression(s)
    spec["rules.json"] = build_rules(s)
    spec["world_items.json"] = build_world_items(s)
    spec["battle_item_rules.json"] = build_battle_item_rules(jp_items)
    spec["formations.json"] = build_formations(s, jp_form)
    spec["troops.json"] = build_troops(s)
    spec["battles.json"] = build_battles(s)
    spec["patrols.json"] = build_patrols(s)
    spec["town.json"] = build_town(s)
    spec["shops.json"] = build_shops(s)
    spec["manifest.json"] = build_manifest(s)
    return spec


def reconstruct_system(spec: dict) -> dict:
    """模拟 game/state/spec_data.gd:system()，用于验证运行时等价性。"""
    def rows(name: str) -> list[dict]:
        return spec[name]

    def indexed(
        name: str, size: int, keys: list[str],
        only_origin: str | None = None, rename: dict | None = None,
    ) -> list[dict]:
        out = [{} for _ in range(size)]
        rename = rename or {}
        for row in rows(name):
            if only_origin and row.get("origin") != only_origin:
                if row.get("overrides_rom_slot") and "rom_slot" in row:
                    out[row["id"]] = dict(row["rom_slot"])
                continue
            out[row["id"]] = {rename.get(k, k): row[k] for k in keys if k in row}
        return out

    def sparse(name: str, size: int, field: str) -> list:
        out = [[] for _ in range(size)]
        for row in rows(name):
            out[row["id"]] = row[field]
        return out

    prog = spec["progression.json"]
    world = spec["world_items.json"]
    return {
        "source": prog["rom_source"],
        "generals": indexed(
            "generals.json", 256, list(FIELD_MAP["generals"].values()),
            rename={v: k for k, v in FIELD_MAP["generals"].items()},
        ),
        "items": indexed("items.json", 128, list(FIELD_MAP["items"].values()), "rom"),
        "spells": indexed("spells.json", 53, list(FIELD_MAP["spells"].values())),
        "schools": sparse("schools.json", 11, "spells"),
        "soldiers": prog["soldiers"],
        "growth": prog["growth"],
        "xp": prog["xp"],
        "bags": world["bags"],
        "initial": prog["initial"],
        "shops": sparse("shops.json", 40, "items"),
        "town": indexed("town.json", 160, list(FIELD_MAP["town"].values())),
        "chests": world["chests"],
        "hidden": world["hidden"],
        "warehouseDoors": world["warehouseDoors"],
        "battles": [row["enemies"] for row in rows("battles.json")],
        "troops": indexed("troops.json", 7, list(FIELD_MAP["troops"].values())),
        "patrols": sparse("patrols.json", 7, "officers"),
        "rules": spec["rules.json"],
    }


def reconstruct_jp_items(spec: dict) -> dict:
    """模拟 game/state/spec_data.gd:jp_items()。"""
    out = {k: {} for k in ["casts", "targets", "heal", "uses"]}
    for row in spec["items.json"]:
        if row.get("origin") != "rom":
            continue
        key = str(row["id"])
        for target, field in [("casts", "casts"), ("targets", "target"), ("heal", "heal"), ("uses", "uses")]:
            if row.get(field) is not None:
                out[target][key] = row[field]
    out.update(spec["battle_item_rules.json"])
    return out


def reconstruct_jp_formations(spec: dict) -> dict:
    """模拟 game/state/spec_data.gd:jp_formations()。"""
    doc = spec["formations.json"]
    return {
        "retreat": doc["shared"]["retreat"],
        "timers": doc["shared"]["timers"],
        "walk_special": doc["shared"]["walk_special"],
        "positions": [row["positions"] for row in doc["formations"]],
        "y": [row["y"] for row in doc["formations"]],
    }


def verify(spec: dict) -> list[str]:
    """反向校验：从规范化表逐字段还原，确认与源表一致。"""
    errors: list[str] = []
    s = load_json("data/system.json")
    jp_items = load_json("data/battle/jp_items.json")
    jp_form = load_json("data/battle/jp_formations.json")
    enemy_items = parse_enemy_items()
    enums = spec["enums.json"]

    def check(cond: bool, msg: str) -> None:
        if not cond:
            errors.append(msg)

    # 枚举覆盖
    for i, raw in enumerate(s["items"]):
        if raw["name"]:
            check(enums["item_type"].get(str(raw["type"])) is not None, f"items[{i}].type 未定义")
    for raw in s["spells"]:
        if raw["name"]:
            check(enums["spell_kind"].get(str(raw["kind"])) is not None, "spells.kind 未定义")
            check(enums["spell_target"].get(str(raw["target"])) is not None, "spells.target 未定义")
    for raw in s["generals"]:
        if raw:
            check(enums["weapon"].get(str(raw["weapon"])) is not None, "generals.weapon 未定义")
            check(enums["school"].get(str(raw["school"])) is not None, "generals.school 未定义")
            check(enums["general_terrain"].get(str(raw["terrain"])) is not None, "generals.terrain 未定义")

    # 逐表还原
    for name, table_key, src_key in [
        ("generals.json", "generals", "generals"),
        ("items.json", "items", "items"),
        ("spells.json", "spells", "spells"),
        ("troops.json", "troops", "troops"),
        ("town.json", "town", "town"),
    ]:
        rows = {row["id"]: row for row in spec[name]}
        src = s[src_key]
        expected_ids = {i for i, raw in enumerate(src) if raw}
        if table_key == "items":
            expected_ids |= set(REMAKE_ITEMS) | set(enemy_items)
        check(set(rows) == expected_ids, f"{name} ID 集合不一致")
        for i, raw in enumerate(src):
            if i not in rows or not raw:
                continue
            if table_key == "items" and i in REMAKE_ITEMS:
                continue
            for old, new in FIELD_MAP[table_key].items():
                if old in raw:
                    check(new in rows[i] and rows[i][new] == raw[old], f"{name}[{i}].{new} 与源表不一致")
                else:
                    check(new not in rows[i], f"{name}[{i}].{new} 多出了源表没有的字段")

    # 道具跨文件字段
    items = {row["id"]: row for row in spec["items.json"]}
    for key, field in [("casts", "casts"), ("targets", "target"), ("heal", "heal"), ("uses", "uses")]:
        for k, v in jp_items[key].items():
            check(items[int(k)][field] == v, f"items[{k}].{field} 与 jp_items 不一致")

    # 阵型
    forms = spec["formations.json"]["formations"]
    check(len(forms) == 10, "formations 数量不为 10")
    for i, row in enumerate(forms):
        check(row["positions"] == jp_form["positions"][i], f"formations[{i}].positions 不一致")
        check(row["y"] == jp_form["y"][i], f"formations[{i}].y 不一致")
        check(row["name"] == s["spells"][21 + i]["name"], f"formations[{i}].name 不一致")
    for key in ["retreat", "timers", "walk_special"]:
        check(spec["formations.json"]["shared"][key] == jp_form[key], f"formations.shared.{key} 不一致")

    # 战斗编组与商店
    check([r["enemies"] for r in spec["battles.json"]] == s["battles"], "battles 不一致")
    check(
        {r["id"]: r["officers"] for r in spec["patrols.json"]}
        == {i: row for i, row in enumerate(s["patrols"]) if row},
        "patrols 不一致",
    )
    check(
        {r["id"]: r["items"] for r in spec["shops.json"]}
        == {i: row for i, row in enumerate(s["shops"]) if row},
        "shops 不一致",
    )

    # 交叉引用完整性
    general_ids = {r["id"] for r in spec["generals.json"]}
    item_ids = set(items)
    spell_ids = {r["id"] for r in spec["spells.json"]}
    shop_ids = {r["id"] for r in spec["shops.json"]}
    for row in spec["generals.json"]:
        if row["loot"]:
            check(row["loot"] in item_ids, f"generals[{row['id']}].loot 未命中 items")
    for row in spec["battles.json"]:
        for v in row["enemies"]:
            if v and v < SPECIAL_IDS["empty_slot"]:
                check(v in general_ids, f"battles[{row['id']}] 敌将 {v} 未命中 generals")
    for row in spec["town.json"]:
        for key in ["arms", "goods"]:
            if row[key]:
                check(row[key] in shop_ids, f"town[{row['id']}].{key} 未命中 shops")
    for school_id, spell_list in enumerate(s["schools"]):
        if spell_list:
            check(
                enums["school"].get(str(school_id)) is not None,
                f"schools[{school_id}] 未定义枚举",
            )
            for spell_id in spell_list:
                check(spell_id in spell_ids, f"schools[{school_id}] 计策 {spell_id} 未命中 spells")

    # 运行时适配等价性：spec 还原出的三张运行时表必须与源 JSON 完全一致
    check(reconstruct_system(spec) == s, "运行时还原 system.json 与源表不一致")
    check(reconstruct_jp_items(spec) == jp_items, "运行时还原 jp_items.json 与源表不一致")
    check(reconstruct_jp_formations(spec) == jp_form, "运行时还原 jp_formations.json 与源表不一致")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="只校验，不写文件")
    args = parser.parse_args()

    spec = generate()
    errors = verify(spec)
    if args.check:
        existing = {}
        for name in spec:
            p = SPEC / name
            if p.exists():
                existing[name] = json.loads(p.read_text(encoding="utf-8"))
        errors += [f"缺少生成文件: {name}" for name in spec if name not in existing]
        if not errors:
            for name, data in spec.items():
                if existing[name] != data:
                    errors.append(f"{name} 与源表生成结果不同步")
    else:
        SPEC.mkdir(parents=True, exist_ok=True)
        for name, data in spec.items():
            write_json(SPEC / name, data)
        print(f"已生成 {len(spec)} 个文件到 {SPEC.relative_to(ROOT).as_posix()}:")
        for name, data in spec.items():
            count = len(data) if isinstance(data, list) else len(data.get("formations", data))
            print(f"  {name:18s} {count:4d} 条  {(SPEC / name).stat().st_size / 1024:7.1f} KB")

    if errors:
        print("校验失败:", file=sys.stderr)
        for e in errors[:30]:
            print("  -", e, file=sys.stderr)
        return 1
    print("校验通过：所有字段与源表完全一致。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
