# 俘虏与招降系统设计（可行性分析与实施方案）

- **状态**：设计提案（已完成源码级可行性核查，尚未实现）
- **日期**：2026-12-29
- **目标引擎**：Godot 4.8 stable（吞食天地2 高保真复刻工程）
- **关联系统**：行军队列与编成所（`s.order` / `s.reserve`）、战斗结算、武将图鉴（`EnemyBook`）、存档校验（`Records`）、章节剧情快照、无限信跨剧情招募（`time_rift`）
- **前置改动**：军师已不再影响出阵战位（`deployment.battle_ids()` 按队列顺序取前 5 名健在武将，不再后移军师），俘虏入队与该规则无冲突。

---

## 1. 结论摘要

**结论：可行性高，推荐实现，但禁止直接调用现有 `party_roster.join()` 来完成招降。**

「招降成功后默认进编成所」这一需求有现成的底层机制支撑（`s.reserve` + `transfer()` 自动配装补兵），等级与经验全军共享，不需要重做养成体系。真正的风险不在战斗逻辑，而在**存档校验、敌方装备编号、章节阵容校验与换队快照、敌将兵力码两极分化、军师计策系为空**这五处硬约束。

**MVP 三大前提：**
1. **只开放「纯敌将白名单池」**：排除主线固定入队角色、无限信角色、特殊编号与剧情锁定位，暂不允许第一章随机俘虏（或同步放宽 `chapter_one.valid_party`）。
2. **俘虏与玩家武将严格隔离存储**：未招降的俘虏存 `s.prisoners`（不进 `s.members`），招降成功后才创建成员记录并直接写入 `s.reserve`。
3. **不做敌方装备继承、不改剧情完成旗标、不在战斗胜利回调里弹交互问答**：捕获结果只在战后文本追加提示，招降/释放操作放在编成所菜单中完成。

---

## 2. 玩法设计

### 2.1 核心循环

```mermaid
flowchart TD
    A[野外/剧情战斗开始] --> B{是否满足可捕获条件?<br/>普通胜负 + 非脚本退兵 + 非单挑}
    B -- 否 --> Z[按原版流程结算]
    B -- 是 --> C[战斗胜利 finish_story_victory / finish_scene]
    C --> D[遍历敌方阵亡具名武将]
    D --> E{候选过滤:<br/>ID/姓名黑名单、按姓名去重、<br/>未入队、不在俘虏栏}
    E -- 通过 --> F[概率判定: 基础率 × 军师加成]
    F -- 命中且俘虏栏未满 --> G[加入 s.prisoners<br/>fight.result 追加「生擒敌将：XXX」]
    F -- 未命中或栏满 --> Z
    G --> Z
    Z --> H[城镇菜单: 编成所 → 招降俘虏]
    H --> I{玩家选择}
    I -- 招降 --> J[成功率判定:<br/>基础率 + 军师智力差修正]
    J -- 成功 --> K[创建 s.members 成员记录<br/>写入 s.reserve, 从 s.prisoners 移除<br/>装备包置空 / school 覆盖 / 兵力档修正]
    J -- 失败 --> L[留在 s.prisoners 可再次劝降]
    I -- 释放 --> M[从 s.prisoners 移除<br/>可选返还少量金钱]
    K --> N[玩家在编成所正常「编入队伍」<br/>走 transfer() 自动配装与补兵]
```

### 2.2 与玩家体验相关的规则要点

| 项目 | 建议设计 | 设计理由 |
| --- | --- | --- |
| 触发时机 | 战斗胜利结算时判定并入库，仅追加结果文本 | `finish_story_victory()` 后直接衔接剧情状态机，插问答框极易卡 UI |
| 可捕获战斗 | 仅限 `ended == "win"`、`live(1).is_empty()`、非 `timed_exit`、非 `STORY_EXITS`、非脚本退兵组 `[4,8,16,29,30,31]`、非单挑组 | 排除「击退/鸣金/回合到点撤退」造成的逻辑穿帮 |
| 敌方逃跑 | 未战败或主动撤退的敌将不可捕获（本项目敌方 AI 正常不退逃，仍以结算存活列表为准） | 防止「人跑了还被抓」 |
| 俘虏容量 | `s.prisoners` 上限建议 **16 人**（可调 16～24），满员后不再捕获新人（可在文本提示栏满） | 独立于 64 人的编成所容量，避免玩家忘记清理导致编成所被低质俘虏塞满 |
| 同名多 ID | 按 **`army.who(id)`（姓名）** 去重，不按 ID 去重；已在队、在编所、在俘虏栏的同名角色一律不再捕获 | 全表 14 组同名多 ID，且不同 ID 强度差异极大（见 §5.2） |
| 招降失败 | 不消失，保留在俘虏栏可再次劝降（可选加每日/每次进城镇次数限制防刷） | 避免 SL 重刷挫败感，概率本身已控制节奏 |
| 离队与重复招募 | 已招降俘虏之后若被玩家主动遣散离队，**不再二次出现捕获**（用 `s.flags` 或图鉴已招标记记录 `ever_recruited_captive`） | 防止无限刷同名武将 ID 冲突 |
| 编成所去向 | 招降成功 **只进 `s.reserve`**，不动 `s.order`、不动 `s.advisor` | 严格满足「默认进编所」需求 |

### 2.3 军师联动价值（与现有定位调整互补）

军师不再因身份被挤出前线战位后，可以让军师身份多一个非站位收益：
- **捕获率加成**：`capture_rate = base_rate * (1.0 + advisor_iq / 512.0)`（智力 200 的军师约 +39%）。
- **招降率加成**：`persuade_rate = clamp(base_rate + (advisor_iq - target_iq) * 0.002, 0.15, 0.95)`。

这样「带高智军师上阵」同时影响谋略资源与战后收编效率，而不依赖军师站哪一格。

---

## 3. 现有架构基础（可直接复用的部分）

| 机制 | 代码位置 | 可复用点 |
| --- | --- | --- |
| 编成所容量与列表 | `data/story/field_events.json` 的 `office.capacity = 64`；`game/ui/field_ui.gd:476, 1244, 1523, 1546` | 编成所容量 64 人，UI 每页 8 人自动翻页，容量满时走 `office_reply("capacity")` |
| 编所 ↔ 队伍互转 | `game/state/party_roster.gd:156` `transfer(id, joining, replenish_living)` | 从 `reserve` 编入 `order` 时自动补兵，并调用 `army.equip_set(id, true)` 从玩家辎重配装 |
| 自动配装 | `game/state/army.gd:519` `equip_set(id, best)` | 新入队俘虏即使空装备包，编入队伍时也会自动穿辎重里的可用装备 |
| 兵力上限计算 | `game/state/army.gd:169-173` `maximum(id, lv)` | 读取 `officer(id).army`：`<128` 查 `db.soldiers[code]`（固定值），`>=128` 查 `db.growth[code & 127][lv-1]`（成长曲线） |
| 计策系查询 | `game/state/army.gd:807-829` `skills(id, field, level)` → `skills_for_school`（遍历 `db.schools[school]`）；`game/state/spec_data.gd:72-81, 97` `_sparse("schools", 11, "spells")`；`game/battle/battle.gd:388` `tactics()` | 战斗计策表只看**军师的 `school`**，施计者是当前行动武将，不需要本人会该计策；`school` 有效 ID 为 `1..10`（法术数从 50 个递减到 25 个），下标 `0` 槽为空数组 `[]` |
| 全军共享等级经验 | `s.level` / `s.exp` | 俘虏入队无需单独练级 |
| 敌将图鉴记录 | `game/state/enemy_book.gd:36-48` `record(fight, place)` | 内含非正规胜利过滤逻辑（可参考其 `fight.result` / 胜利条件判断），图鉴 `collection` 本身按姓名聚合 |
| 敌方装备来源 | `game/state/enemy_gear.gd:291` `slots(id, chapter)` | 敌方战斗单位装备生成处，**仅作反面边界参考，不可直接复制给俘虏** |
| 跨剧情招募先例 | `game/story/time_rift.gd`；`game/state/deployment.gd:65-73` | 「无限信」已实现招吕布/张辽等非常规角色，并处理了第 5 章平叛时吕布同框冲突（`stationed` 留守保护） |
| 胜利统一收口 | `game/ui/field_ui.gd:2447` `finish_story_victory()`、`2454` `finish_scene()` | 在 `fight.finish()` 结算经验/掉落前执行，适合挂捕获判定 |

---

## 4. 数据模型与接口设计

### 4.1 运行时状态新增字段

**原则：不改 `Records.SCHEMA`（`game/state/records.gd:40` 固定为 `1`）。**
`Records` 对 `SCHEMA` 做硬相等校验，改版本号会导致全部旧存档失效。新增字段一律使用**可选字段**（读取时用 `.get()` 默认值，并在 `army.load_game` / 新开局初始化兜底），同时把新字段纳入 `Records._valid_state` 的可选校验分支。

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `s.prisoners` | `Array`（元素为 `int` 武将 ID） | 未招降俘虏列表，长度 `0..16`。ID 满足 `1 <= id <= 256 and id != 231`（见 §6 雷 2 的 `XuShu.ID` 限制） |
| `s.captive_meta` | `Dictionary`（key 为 `str(id)`） | 俘虏附加信息：`{"captured_chapter": int, "source_group": int}`，用于界面展示「何处擒获」，也可完全省掉以进一步简化 |
| `s.captive_troops` | `Dictionary`（key 为 `str(id)`） | 俘虏入队后的**兵力码覆盖**（`army` 成长码，≥128），供 `army.maximum()` 优先读取，解决固定低兵力问题（见 §4.4） |

### 4.2 成员记录扩展（`s.members[str(id)]`）

经核对 `records.gd:391-414`，`_valid_members` 只要求成员字典含合法整数 `hp`、通过 `valid_inventory(member, id)`、可选 `zero_active` 合法，**允许多余键**。因此可安全添加：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `captive` | `bool`（固定 `true`） | 标记该成员来自俘虏招降，便于剧情换队/清理逻辑识别 |
| `school` | `int`（可选覆盖，有效范围 `1..10`） | 俘虏的计策系覆盖值；`army.skills(id)` 优先读取成员 `school` 覆盖而非 `officer(id).school` |

> **为什么不改 `db.generals[id]` 源表**：`spec` 表有哈希/一致性校验（`check_spec_runtime` 等），直接改 `data/spec/generals.json` 会影响敌方同名单位并触发数据校验失败；在运行时 `army` 层做实例级覆盖最干净。

### 4.3 核心接口伪代码

新建 `game/state/captive_system.gd`（纯静态规则模块，与 `deployment.gd` / `party_roster.gd` 风格一致）：

```gdscript
# 伪代码（接口约定，非最终提交代码）
const MAX_PRISONERS := 16
const LADY_ID := 250 # deployment.LADY = 0xfa

static func can_capture_context(fight, group: int) -> bool:
	# 1. 胜利且敌方全灭（含无撤退/无 timed_exit）
	# 2. 排除单挑、SCRIPTED = [4, 8, 16, 29, 30, 31]、STORY_EXITS 组
	return false

static func is_candidate(s: Dictionary, id: int, blacklist: Dictionary) -> bool:
	# 1. 1 <= id < 256（XuShu.ID=256 保留特殊逻辑，231 神秘将军排除）且 id != 250 夫人
	# 2. officer(id).name 非空；不属于主线 fixed/locked 与无限信黑名单
	# 3. 姓名未出现在 members / order / reserve / prisoners 中
	# 4. s.flags 中无 "captive_dismissed_" + army.who(id)
	return false

static func roll_captures(army, fight, group: int) -> Array:
	# 在 finish_story_victory / finish_scene 中调用
	# 对 s["order"]（战场敌方阵容 ID 来源以 fight 敌方单位快照为准）逐个判定
	# 返回新捕获的姓名数组，由调用方追加到 fight.result，不触发菜单切换
	return []

static func persuade(army, id: int) -> Dictionary:
	# 从 s.prisoners 中尝试招降 id（幂等保护：不在 prisoners 直接返回失败）
	# 成功时:
	#   1. 若 s.members 无 str(id)，创建 {"hp": ..., "bag": [], ...}（参照 army 现有建员默认值）
	#   2. 从 s.prisoners 移除 id，写入 captive_troops 兵力码覆盖与 member.school 覆盖
	#   3. 若 s.reserve.size() >= office.capacity(64)，回滚并报 "capacity"（不可静默塞进 order）
	#   4. s.reserve.append(id) —— 只进编成所，绝不直接进 s.order
	return {"ok": false, "reason": ""}
```

> **注意敌方 ID 来源**：`battle_ids(s, group)` 是我方出阵名单；捕获遍历的必须是 `fight` 战斗中记录的敌方初始出场 ID 列表（如 `fight.sides[1]` 初始快照，需过滤 `252/253` 兵士与盗贼特殊模板）。实现时应在战斗初始化处固化 `enemy_roster_initial: Array[int]`，避免战斗中途增援或变身干扰名单。

### 4.4 两个数值修正的落地方案

#### A. 兵力码修正（重点防「纸糊俘虏」与「超标肉盾」）

由于 `army.maximum(id, lv)` 是全局函数且被 `records.gd:401` 用来校验 `member.hp <= army.maximum(id, state.level)`，**不能只把成员当前 `hp` 写高而不改上限**，否则读档必判失败。

**推荐落点**：`army.maximum()` 本身已经读取了 `state.level`，只需在函数开头加 3 行覆盖判断：

```gdscript
func maximum(id: int, lv := 0) -> int:
	var code: int = state.get("captive_troops", {}).get(str(id), officer(id).army)
	if code < 128:
		return db.soldiers[code]
	return db.growth[code & 127][(lv if lv else state.level) - 1]
```

这样 UI 兵力条、补兵、战斗入场、存档校验全部自动一致，无需改 `records.gd` 的算式。

**兵力码分配建议**：不要沿用原 `officer.army` 中 `<128` 的固定 `soldier` 档；给俘虏统一分配标准 `growth` 成长码（`code = 128 + 档位`），档位参考其 `enemy` 战场强度分三档（例如普通将 / 名将 / 猛将对应成长曲线中低档 / 中档 / 高档），使 30 级约 1800、50 级约 4000 兵力与己方主力处于同一量级。若坚持保留个别「超厚血」特色，也应设等级上限钳制。

#### B. 计策系（`school`）映射

当俘虏智力较高、可能被任命为军师时，若 `school == 0`，`db.schools[0]` 为空表会导致零计策可用。

注意 `db.schools` 由 `SpecData._sparse("schools", 11, "spells")` 生成（`spec_data.gd:97`），按 `schools.json` 里的 `row.id`（`1..10`）填槽，**下标 `0` 被初始化为空数组 `[]`**（`spec_data.gd:72-81`）。因此 `school = 0` 的武将一旦当军师，`tactics()` 取到的就是空表。各 `school` ID 的法术数呈梯度：`1/2` 系 50 个、`3/4` 系 49 个、`5/6` 系 46 个、`7/8` 系 38/37 个、`9` 系 32 个、`10` 系 25 个（参照：诸葛亮 school=1、庞统 school=2、姜维 school=4）。

建议在招降成功时计算覆盖值（仅对俘虏实例生效）：
- 若原 `school` 在 `1..10` 内：可保留原系（保持敌方特色，如黄忠 school=9 有 32 个计策）。
- 若原 `school == 0`（实测荀彧、曹操、田丰、张辽等绝大多数敌将皆如此）：按定位映射到 `1..10` 内的非空系：
  - 智 ≥ 220：映射 1 或 2 系（50 计，强力军师档）；
  - 智 180～219：映射 5 或 6 系（46 计，均衡档）；
  - 智 < 180（一般也不会被任命为军师，仅兜底）：映射 8 系（37 计）。
- 映射常量在代码中写死并在自检脚本中断言「每个映射结果 `skills_for_school` 非空」。

---

## 5. 数值与候选池实测数据

### 5.1 候选池规模（按固定战组 `data/spec/battles.json` 统计）

统计口径：
- 具名判定：`generals.json` 中按 `id` 建索引后存在、`name` 非空、`0 < id < 249`；
- 剔除：特殊编号 `[3, 14, 29, 35, 231]`、夫人（250）、无限信相关角色 ID `[239, 236, 234, 67, 55, 15, 45, 10, 56, 74, 119, 81, 171]`、主线固定入队集合 `ALLY`（刘关张赵诸葛等 37 个 ID）。

| 章节 | 固定战组编号范围 | 候选 ID 数（累计去重） | 本章新增 | 智力 ≥160 可任军师 | 其中 `school=0`（需映射计策系） |
| --- | --- | --- | --- | --- | --- |
| 第 1 章 | 0–5 | 16 | 16 | 3 | 3（全部） |
| 第 2 章 | 6–18 | 15 | 15 | 2 | 2（全部） |
| 第 3 章 | 19–23 | 9 | 7 | 0 | 0 |
| 第 4 章 | 24–31 | 17 | 14 | 4 | 4（全部） |
| 第 5 章 | 33–55 | 20 | 20 | 3 | 2 |
| 第 6 章 | 56–123 | 99 | 94 | 33 | 33（全部） |
| **合计** | — | **166 个 ID** | — | — | 按姓名去重后 **155 人** |

> 另有 `patrols.json` 巡逻编组可补充少量未在固定战组出现的具名敌将；MVP 阶段建议只统计固定战组出现的敌将，便于回归复现。

### 5.2 典型敌将「战场兵力 vs 入队兵力」落差

数据来源：`generals.json` 的 `enemy`（敌方战场兵力码 `&127`）与 `army`（我方兵力码）对照 `system.json` 的 `soldiers` 表：

| 武将（ID） | 战场 HP（`soldiers[enemy & 127]`） | 入队 `army` 码 | 默认入队兵力上限 | 武 / 智 / 速 | 敌方 AP / AC | 计策系 `school` |
| --- | --- | --- | --- | --- | --- | --- |
| 曹操 (135) | 9,800 | 119（固定档） | **9,800（固定）** | 215 / 230 / 155 | 230 / 230 | 0（无计策系） |
| 许褚 (175) | 9,600 | 118（固定档） | **9,600（固定）** | 240 / 50 / 140 | 220 / 220 | 0（无计策系） |
| 典韦 (151) | 9,400 | 117（固定档） | **9,400（固定）** | 230 / 65 / 135 | 220 / 220 | 0（无计策系） |
| 张辽 (171) | 9,400 | 117（固定档） | **9,400（固定）** | 230 / 205 / 175 | 235 / 240 | 0（无计策系） |
| 夏侯惇 (136) | 1,400 | 43（固定档） | **1,400（固定）** | 230 / 155 / 115 | 20 / 250 | 0（无计策系） |
| 纪灵 (25) | 270 | 9（固定档） | **270（固定）** | 155 / 70 / 100 | 20 / 15 | 0（无计策系） |
| 袁术 (19) | 400 | 15（固定档） | **400（固定）** | 190 / 135 / 115 | 20 / 20 | 0（无计策系） |
| 田丰 (34) | 580 | 22（固定档） | **580（固定）** | 155 / 190 / 35 | 25 / 15 | 0（无计策系） |
| 黄忠 (70，成长型代表) | 3,400 | 143（`growth`） | 随等级成长（约 30 级 1,800 / 50 级 4,000 / 99 级 9,500） | 220 / 175 / 150 | 55 / 100 | 9（32 计） |
| 黄忠 (106，弱版本) | 100 | 1（固定档） | **100（固定）** | 220 / 175 / 150 | 55 / 250 | 9（32 计） |

**结论**：候选池中绝大多数纯敌将（约 176/187 的具名出场个体）使用固定 `soldier` 兵力码（`army < 128`），不随等级成长。不处理直接入队会导致前期招到 9,800 血的曹操/许褚碾压全场，或招到 270 血的纪灵、100 血版的黄忠一触即溃；此外敌将 `AP/AC` 是战斗内独立数值，入队后攻击与防御回归玩家装备与武力体系，纸面属性反差会比预期更大。

### 5.3 同名多 ID 风险实例

全战役出场武将中共 **14 组同名多 ID**，典型例子：

| 姓名 | 对应 ID | 差异说明 |
| --- | --- | --- |
| 纪灵 | 25 / 105 | 兵力码与强度档位不同 |
| 黄忠 | 70 / 106 | `70` 为成长兵力、战场 3,400 血；`106` 战场仅 **100 血**（弱版本） |
| 夏侯惇 | 108 / 136 | 不同章节/强度版本 |
| 曹仁 | 107 / 138 | 不同章节/强度版本 |

**处理策略**：
1. 捕获、查重、图鉴统计一律以 `army.who(id)` 姓名为键；
2. 同名多 ID 时，**固定映射一个「标准可招 ID」**（选成长型或最晚/最强代表版本），由配置表 `CAPTIVE_ID_BY_NAME` 显式声明，避免抓到一个 100 血版本的黄忠；
3. 敌方战斗仍按原表生成对应 ID，不影响战斗本身。

---

## 6. 风险与问题清单（代码级硬雷）

以下条目均已在源码中核实，按严重程度排列。

### 雷 1：敌方装备 ID 为 `256+`，直接复制装备会毁档 / 卖店崩溃（严重度：致命）

- **代码位置**：
  - `game/state/enemy_gear.gd`：敌方装备使用 `256+` 编号段；
  - `game/state/records.gd:172-189` `valid_bag()`：强制 `8 <= r[0] <= 127` 且 `r[0] >= 1`、`r[1]`（数量/耐久）在 `1..9`；同时校验 `army.important(r[0]) == false` 与 `army.compatible(id, r[0])`；
  - 敌方装备表 `EnemyGear.ITEMS` 不含玩家商店 `price` 字段，若流入卖店逻辑会读取 `price` 报错。
- **后果**：俘虏带着敌方装备入队后，存档本身合法写入但**读档校验返回 false 直接拒读**（或备份回退）。
- **确定修法**：
  - 招降创建成员时 **`bag`（随身包）一律置空 `[]`**，不复制敌方 `Gear`；
  - 也不往公共辎重 `s.bags` 塞敌方装备；
  - 掉落仍走原有 `loot` 表不受影响；玩家之后从编成所「编入队伍」时，`transfer()` 会自动调 `equip_set(id, true)` 从辎重配装；
  - 若设计上希望「招降赠送一件见面礼」，只能从玩家正常道具池（`8..127`）按章节档次发放普通装备，并保证通过 `valid_bag` 的全部条件（含 `important`、`compatible`、槽位唯一、`TREASURE` 规则）。

### 雷 2：未招俘虏若进 `s.members` 或 ID 越界，触发读档失败（严重度：致命）

- **代码位置**：`game/state/records.gd:391-407` `_valid_members()`：
  - 第 395 行：要求 `id` 为 `int` 且 `1 <= id <= army.XuShu.ID`（`xu_shu.gd` 中 `const ID := 256`），且 `id != 231`（神秘将军）；
  - 第 399 行：`member` 必须是 `Dictionary` 且 `member.hp` 为 `int`；
  - 第 401 行：`0 <= hp <= army.maximum(id, state.level)` 且 `valid_inventory(member, id)`；
  - 第 405 行：至少一名健在成员在 `state.order` 中（`has_survivor`）；
  - 第 407 行：`seen.size() != state.members.size()` 直接判失败——即 `members` 里的键集合必须与 `order + reserve` 的并集**一一对应**。
- **后果**：把「俘虏栏里还没招降的人」放进 `s.members` 或 `s.reserve`，读档 100% 失败。
- **确定修法**：
  - 未招俘虏只存 `s.prisoners`（纯 ID 数组）；
  - 候选 ID 限制在 `1..255`（避开 256 徐庶特殊映射 `army.officer()` 分支）且排除 `231`、`250`；
  - `Records._valid_state` 为 `s.prisoners` 增加可选校验：是 `Array`、长度 ≤ `MAX_PRISONERS`、元素 `int` 且范围合法、无重复 ID、且不与 `order + reserve` 重叠。

### 雷 3：章节 `valid_party` 与剧情换队快照冲突（严重度：高）

- **代码位置**：
  - `game/story/chapter_one.gd:176` `valid_party(state)`：要求队伍 ID 集合与第一章固定名单**严格相等**；
  - `game/story/chapter_two.gd:421`、`chapter_three.gd:296`、`chapter_four.gd:371`、`chapter_five.gd:447`、`chapter_six.gd:939`：各章 `valid_party`（被 `records.gd:407` 调用）含特定视角/特定人数约束（如第二章 `guan` 视角限制刘备等）；
  - `game/story/campaign_runtime.gd:456` `swap_parties()`：第二章投书拆队/合队时按 `chapter_two_liu` 快照恢复刘备方成员，**快照外的额外俘虏会被洗掉**，且 `flags.left_gear`（离队者遗留行李）只认固定成员集合（`records.gd:416-429` `_valid_detached_gear`）。
- **后果**：第一章多招俘虏导致存档读不出；第二章拆队合队后俘虏失踪或残留幽灵背包；特殊章节视角下俘虏违规出现在场上。
- **确定修法（MVP 采用组合策略）**：
  1. **章节开关（最稳妥）**：MVP 首发只在第 3～6 章开放随机俘虏捕获与招降，或先全面放开捕获入栏（俘虏栏不影响 `valid_party`），但**第 1 章与特殊视角章节禁止执行「招降入队」**，提示「当前军情紧急，暂无法收编降将」。
  2. **若要在第 1、2 章也开放招降**，必须同步：
     - 放宽 `chapter_one.valid_party`：允许在固定名单之外多出带 `member.captive == true` 的成员，但固定成员一个不能少；
     - 放宽 `chapter_two.valid_party` 等脚本对队伍集合的硬编码断言；
     - 修改 `swap_parties()`：把俘虏成员（`captive == true`）、`s.prisoners`、`s.captive_troops` 一并纳入拆队保存与合队恢复，避免进入 `left_gear`；
     - 逐章核对所有 `valid_party` 与 `party_roster.gd` 中的 `sync_story()` / `restore_story()` / `muster_story_pair()`（第 193～268 行），确保补人/还原故事队列时不会误删或误挤俘虏。

### 雷 4：固定 `army` 兵力码与 `army.maximum()` 校验联动（严重度：高）

- **代码位置**：`game/state/army.gd:169-173` 与 `records.gd:401`（见 §4.4 A）。
- **后果**：只改当前兵力不改上限会导致读档失败；不改上限直接用敌将模板则兵力失衡（270～9800 两极分化）。
- **确定修法**：通过 `s.captive_troops` 在 `army.maximum()` 内做实例级覆盖，并在招降时同时把当前 `hp` 设为对应上限（满兵进编所，体验最好）。

### 雷 5：高智敌将 `school = 0` 导致当军师零计策（严重度：中高）

- **代码位置**：`game/state/army.gd:807-829` `skills` / `skills_for_school`（直接遍历 `db.schools[school]`）；`game/battle/battle.gd:388-394` `tactics()`；`game/state/spec_data.gd:72-81, 97` `_sparse` 初始化 `db.schools[0]` 为空数组 `[]`。
- **实测**：候选池中智力 ≥160 的准军师人选，绝大多数 `school` 都是 `0`（第 1、2、4、6 章的准军师人选 100% 为 `school=0`，如荀彧、曹操、田丰）。
- **后果**：玩家兴冲冲招了高智谋士任命为军师，结果打仗打开计策列表是空的。
- **确定修法**：按 §4.4 B 在招降时写入 `member.school` 覆盖，并让 `army.skills(id, ...)` 优先查成员覆盖值。注意 `army.skills` 当前签名只有 `(id, field, level)`，内部能访问 `state.members.get(str(id))` 即可无侵入读取覆盖。

### 雷 6：战后剧情回调与菜单状态机脆弱（严重度：中高）

- **代码位置**：`game/ui/field_ui.gd:2447-2460` `finish_story_victory()` 与 `finish_scene()`；`game/state/enemy_book.gd:36-48` `record()` 的胜利类型判断。
- **风险点**：
  - 胜利后紧接剧情对话、入城、地图切换或 `STORY_EXITS` 特殊撤退演出；
  - 部分战斗胜利条件是「回合数到达」「击退敌主将撤退」「护送目标到达」，敌方并未全灭；
  - 单挑组（如金雁桥 group 82 走 `deployment.entry.single`、长沙单挑 group 50）战斗规模特殊。
- **后果**：战后弹出「是否招降 XXX？」阻塞剧情协程或事件队列，出现黑屏/卡键/状态错乱。
- **确定修法**：
  - 捕获判定函数**纯数据运算**，不弹任何菜单、不改 `flags` 剧情进度、不触发场景切换；
  - 战利品式追加文本写入 `fight.result` 末尾（与经验、掉落文本一起显示）；
  - 交互（招降/释放/查看俘虏详情）放在非战斗的城镇「编成所」菜单中新增一项「招降俘虏」（或独立菜单入口）。

### 其他需要规避的剧情与规则细节（严重度：中）

1. **绝不改剧情完成旗标**：招降黄忠不能顺手设 `huangzhong_done`、招降某 Boss 不能改 `done_XX`。否则直接跳关或让后续事件无法触发。人员归属与剧情进度完全解耦。
2. **招降角色后续仍是敌方 Boss 的同框问题**：
   - 敌方生成逻辑不检查 `s.members`，招降某人后，后面某场战役仍可能遇到「敌方夏侯惇」。
   - 本项目对此已有先例：无限信吕布与平叛剧情同框时，`deployment.stationed()`（`deployment.gd:65-73`）会让彩蛋吕布留守以保护剧情战斗正常进行。
   - **MVP 处理**：对「后续章节还会担任主线 Boss 的角色」加入延迟解锁名单——只有击败其**最后一次主线 Boss 出场**后才允许捕获；杂牌与纯路人敌将不受此限。
3. **编成所离队限制**：`deployment.fixed`（来自 `office.fixed = [1,2,3,4,5,6,8,18]`）与 `deployment.locked()` 是针对特定主线武将的离队保护，不应对俘虏生效。同时确认 `party_roster.leave()` 离队路径不会把 `member.captive` 成员误判为剧情离队而写进特殊事件。
4. **编成所容量保护**：64 人容量虽大，但招降时仍须显式检查 `s.reserve.size() < office.capacity`，满员时禁止招降并提示「编成所已满」，绝不能因为编成所满了就兜底塞进 `s.order`。
5. **军师自动卸任联动**：若未来允许俘虏当军师，其阵亡、离队、调出时的自动卸任已有现成逻辑（`army.gd:125`、`party_roster.gd:119/168/230`），无需额外开发，但回归测试要覆盖「俘虏军师离队后 `advisor` 归零」。

---

## 7. 推荐参数表（MVP 初版，可调）

| 参数 | 建议初值 | 说明 |
| --- | --- | --- |
| 普通具名敌将基础捕获率 | 22% | 保证推图过程中有稳定获得感 |
| 名将（武力或智力 ≥210，或指定名将名单）捕获率 | 10% | 强力角色需要多次遭遇或刷遭遇战 |
| 军师智力捕获加成 | `1 + advisor_iq / 512` | 智 200 加成 +39%，智 250 加成 +49% |
| 俘虏栏上限 | 16 | 独立于编成所 64 人容量 |
| 招降基础成功率 | 60% | 按目标强弱微调（名将 45%、普通将 70%） |
| 军师智力差修正 | `(advisor_iq - target_iq) * 0.2%` | 上下限钳制在 `[15%, 95%]` |
| 失败惩罚 | 无（俘虏留在栏内） | 可选加「同一俘虏每次进城限劝降 1 次」防无脑连点刷概率 |
| 主动释放收益 | 返还少量金钱（如目标等级 × 100 金）或无奖励 | MVP 建议不给金钱，防止刷钱漏洞，只做清栏 |
| 兵力成长档位 | 普通将：中低档曲线；名将：中高档曲线 | 具体 `growth` 行号实现时对照 `data/system.json` 的 `growth` 表选值 |

---

## 8. 验证与回归测试方案

新增自包含检查脚本 `tools/battle/check_captives.gd`（**不依赖 `build/fc2-run/` 外部录像数据**，避免像 `check_hazard.gd` 那样因缺外部数据卡死）。

运行环境要求：
- 可执行文件：`D:\Toolkit\Godot\Godot_v4.8-stable_win64_console.exe`（本机已确认路径）
- 命令示例：`godot --headless --path . --script res://tools/battle/check_captives.gd`
- 测试时使用独立用户目录/临时 `APPDATA` 隔离存档，不污染玩家进度（见 `docs/BUILD.md` 说明）。

**必测用例清单：**

1. **候选过滤**：夫人（250）、231、256、`252/253` 均不可捕获；主线固定角色不可捕获；同名不同 ID 只能捕获一个标准 ID。
2. **捕获上下文**：`timed_exit`、`SCRIPTED` 组、单挑组、非全灭胜利均不触发捕获。
3. **概率边界**：`randf` 强制 0 / 强制 0.999 两种种子下结果符合预期；俘虏栏满 16 人后不再新增。
4. **招降去向**：`s.order` 与 `s.advisor` 在招降前后完全不变，新成员只出现在 `s.reserve`。
5. **装备与存档安全**：招降后成员 `bag` 为空或通过 `valid_bag`；连续执行 `Records` 的写入→`parse`→`valid` 全链路返回通过（覆盖 `seen.size() == members.size()`、`member.hp <= army.maximum` 等所有断言）。
6. **兵力与计策覆盖生效**：对纪灵类固定 270 血角色，覆盖后 `army.maximum` 等于预期成长曲线值，且 `member.hp` 不超过上限；对被覆盖 `school` 的文官俘虏任命为军师，`battle.tactics()` 非空。
7. **编成所容量满**：人为填满 `reserve` 至 64 人时，招降返回 `capacity` 失败且不产生任何状态残留。
8. **存读档往返**：包含 `prisoners`、`captive_troops`、俘虏成员的存档写入并重新读取，字段完全一致。
9. **剧情换队与离队**（若开放第 1、2 章）：第一章带俘虏存档读档通过；第二章 `swap_parties()` 拆队再合队后俘虏不丢失、`left_gear` 校验通过；俘虏离队后 `captive_troops` 覆盖被清理（若以后同名标准 ID 还能再次入队则不冲突）。
10. **既有回归全绿**：复跑 `check_system.gd`、`check_spec_runtime.gd`、`check_chapter_one~six.gd`、`story/check_story_party.gd`、`battle/check_jp_battle.gd` 等确认零新增失败（注意避开依赖缺失 `build/fc2-run` 的检查脚本，单脚本设超时）。

---

## 9. 分期实施路线

| 阶段 | 范围 | 交付物 / 验收标准 |
| --- | --- | --- |
| **阶段 1：MVP 核心闭环** | `captive_system.gd` + `s.prisoners` 存取与校验 + 捕获入库与战后文本 + 编成所「招降俘虏」菜单 + `captive_troops` 兵力覆盖 + `school` 计策系覆盖 + 黑名单（纯敌将池） | `check_captives.gd` 全绿；存档读写正常；招降武将 100% 进编所；现有主线回归零新增失败 |
| **阶段 2：剧情章节全面兼容** | 放开第 1、2 章招降限制：`chapter_one.valid_party` 放宽、`swap_parties` 纳入俘虏、逐章核对 `sync_story` / `restore_story` / `valid_party` | `check_chapter_one.gd`、`check_chapter_two.gd` 及新增换队带俘虏用例全绿 |
| **阶段 3：体验与扩展** | 俘虏图鉴/已招标记、释放补偿、更细的兵种或特殊技能继承、同名标准 ID 表精修、玩家自定义捕获概率开关（放进设置菜单） | 平衡性试玩与全周目通关回放验证 |

---

## 10. 待确认决策点（开工前建议拍板）

1. **第 1、2 章开放策略**：MVP 是否接受「第 1 章禁止招降（或只捕获不招降）」，把第 1、2 章特殊阵容兼容放到阶段 2？（强烈建议接受，可避开 `chapter_one.valid_party` 与 `swap_parties` 的高风险改动。）
2. **招降入口位置**：放在城镇「编成所」菜单里新增第 4 项「招降俘虏」，还是放在「役所 / 宿屋」等其他菜单？（推荐编成所，因为招降后直接进编所，动线最短。）
3. **未招俘虏容量与失败规则**：俘虏栏上限定 16 还是 24？招降失败是否允许无限连点重试，还是每次进城限一次？
4. **同名角色标准 ID**：是否采用「同名固定映射一个标准可招 ID（优先成长型代表）」？这决定玩家招到的黄忠是不是那个 100 血的弱版本。
5. **后续 Boss 同框策略**：采用「最后主线 Boss 出场击败后才可捕获」，还是允许像无限信吕布一样共存？
