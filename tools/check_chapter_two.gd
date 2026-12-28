extends SceneTree
## 第二章「河北·关羽脱曹」规则层回归：投书换队、五关连战、收将、合队、复归。
## 关羽房起按真实行军输入走到关定村并返回冀州。用独立存档复现旧档迁移。
const ChapterOne = preload("res://game/story/chapter_one.gd")
const Two = preload("res://game/story/chapter_two.gd")
const Step = Two.Step
const DIRS = [Vector2i.DOWN, Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT]
const ZHOU_BAG := [[14, 1, false], [37, 1, false], [45, 1, false], [50, 1, false]]
var app
var ui
var c
var f
var army
var failures := 0
var checks := 0
var messenger_frames := 0
var baima_defeat := "--baima-defeat" in OS.get_cmdline_user_args()
var low_level := "--baima" in OS.get_cmdline_user_args()


func _initialize():
	call_deferred("run")


func check(value: bool, label: String):
	checks += 1
	if not value:
		failures += 1
		printerr(
			"FAIL ", label, " ", c.code, " ", cell(), " stage=", c.step, " view=", c.view, " mode=", ui.mode
		)


func cell() -> Vector2i:
	return Vector2i(app.pos / 16)


func key(code: Key):
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	app._input(ev)


func warp(map_code: String, x: int, y: int):
	app.open_map(app.by_code[map_code])
	app.pos = Vector2(x, y) * 16 + Vector2(8, 8)
	app.form_up(Vector2.UP)
	c.arrived("", false)


func walk(d: Vector2i):
	app.gate_delay = 0.
	app.walk(Vector2(d), app.step_seconds(), 1)


func route(to: Vector2i, beside := false) -> Array:
	var start := cell()
	var queue := [start]
	var prev := {start: start}
	var head := 0
	var origin := Vector2i(app.people.origin)
	while head < queue.size():
		var p: Vector2i = queue[head]
		head += 1
		if (p == to and not beside) or (beside and p.distance_squared_to(to) == 1):
			var out := []
			while p != start:
				out.push_front(p - prev[p])
				p = prev[p]
			return out
		for d: Vector2i in DIRS:
			var q := p + d
			if prev.has(q):
				continue
			if q != to or beside:
				var point := Vector2(q) * 16 + Vector2(8, 8)
				if not app.valid(point) or app.people.occupied(point):
					continue
				if app.grid.get_pixelv(q).g8 >= 8 or app.doors.has(q + origin):
					continue
			prev[q] = p
			queue.append(q)
	check(false, "no route " + str(to))
	return []


func go(x: int, y: int, beside := false):
	if failures:
		return
	var dest := Vector2i(x, y)
	var code: String = c.code
	for d in route(dest, beside):
		if ui.busy():
			break
		var before := cell()
		walk(d)
		if code != c.code or ui.busy():
			break
		if before == cell():
			check(false, "blocked " + str(d) + " toward " + str(dest))
			break
	if beside and not ui.busy():
		check(cell().distance_squared_to(dest) == 1, "stand beside " + str(dest))
		app.facing[0] = Vector2(dest - cell())


func talk(x: int, y: int):
	if failures:
		return
	# 直接贴到武将邻格朝向交谈：室内通路连通已由第一章回归覆盖。
	var target := Vector2i(x, y)
	var placed := false
	for d in DIRS:
		var q: Vector2i = target + Vector2i(d)
		var point := Vector2(q) * 16 + Vector2(8, 8)
		if app.valid(point) and not app.people.occupied(point):
			app.pos = point
			app.dest = point
			# 玩家落在 target+d，朝向取反对准武将。
			app.facing[0] = -Vector2(d)
			placed = true
			break
	check(placed, "stand beside npc " + str(target))
	if failures:
		return
	key(KEY_Z)
	# 首条指令是 ask 时直接进 COMMAND 选择框。
	check(ui.mode in [ui.Mode.TALK, ui.Mode.COMMAND], "talk " + c.code + " " + str(Vector2i(x, y)))
	if ui.mode == ui.Mode.TALK:
		pages()


func approach():
	for tick in 1100:
		if ui.mode != ui.Mode.APPROACH:
			return
		if c.code == "20" and c.step == Step.REUNION:
			# 冀州房内淡入 80 帧，关平再上行 40 帧、右行 8 帧。不能先站在刘备旁边。
			var n := maxi(0, messenger_frames - 80)
			var expected := Vector2(88 + maxi(0, n - 40) * 2, 152 - mini(40, n) * 2)
			var actor = app.people.by_role(9)
			check(
				actor != null and actor.at == expected and f.s.order == [1],
				"messenger frame %d" % messenger_frames
			)
			messenger_frames += 1
		ui.advance(1. / 60.)
	check(false, "actor approached")


func pages():
	approach()
	for i in 60:
		if ui.mode == ui.Mode.APPROACH:
			approach()
		if ui.mode == ui.Mode.ENCOUNTER and ui.wipe.group == 16:
			ui.advance(135. / 60.)
		if f.inn.line == f.inn.LODGING:
			for tick in 210:
				if not f.inn.active:
					break
				ui.advance(1. / 60.)
			check(not f.inn.active, "free lodging returns to story")
			continue
		if ui.mode != ui.Mode.TALK:
			return
		key(KEY_Z)
	if ui.mode == ui.Mode.TALK:
		print(
			"DBG stall id=",
			f.current.get("id", "?"),
			" page=",
			f.current.get("page", -1),
			" pages=",
			f.pages.size(),
			" talking=",
			ui.talking,
			" mode=",
			ui.mode,
			" steps=",
			f.s.flags.get("chapter_two", -1)
		)
	check(false, "dialogue loop")


func yes():
	if failures:
		return
	pages()
	check(f.current.get("id", "") == "confirm", "yes/no")
	key(KEY_Z)
	pages()


## 阶段切换自动播放的选择框（如 REUNION 合队）：在场则选是，否则跳过。
func yes_opt():
	if failures:
		return
	pages()
	if f.current.get("id", "") == "confirm":
		key(KEY_Z)
		pages()


func battle(group: int, from_inn := false):
	if failures:
		return
	pages()
	if from_inn:
		check(group == 12 and f.combat and not ui.wipe.visible and f.fight.field_fire, "inn ambush")
	else:
		check(ui.mode == ui.Mode.ENCOUNTER and ui.wipe.group == group, "encounter " + str(group))
		if failures:
			return
		key(KEY_Z)
	for i in 400:
		if (
			f.combat
			and not ui.wipe.visible
			and f.current.get("id", "") in ["battle", "battle_text", "play", "result"]
		):
			break
		ui.advance(1. / 60.)
	check(f.combat and f.fight.fixed == group, "battle " + str(group))
	if failures:
		return
	check(f.fight.sides[0].all(func(u): return u.id != 250), "escort outside battle")
	if group in [6, 7, 8]:
		var guest := 33 if f.s.flags.get("yan_fallen", false) else 32
		var alive: Array = [1, 7, guest].filter(func(id): return army.member(id).hp > 0)
		check(
			f.fight.sides[0].map(func(u): return u.id) == alive,
			"Baima formation " + str(guest) + " " + str(alive)
		)
	var expected: Array = army.db.battles[group].filter(func(id): return id != 0)
	check(f.fight.sides[1].map(func(u): return u.id) == expected, "enemy formation " + str(group))
	print(
		"BATTLE ",
		group,
		" at ",
		c.code,
		cell(),
		" level ",
		f.s.level,
		" allies ",
		f.s.order,
		" enemy ",
		expected
	)
	# 战前对白在战场上逐页播放，翻完才能确认菜单。
	for tick in 900:
		if f.current.id != "battle_text":
			break
		key(KEY_Z)
		f.advance(1. / 60.)
	for tick in 440:
		if f.current.id != "siege":
			break
		ui.advance(1. / 60.)
	# $975D 组 18 在开战对白后必定敌军先攻，演出结束才能向我军下令。
	if group == 18:
		check(f.current.id == "play" and f.fight.round_no == 1, "enemy opening before orders")
	for tick in 32:
		if f.current.id != "play":
			break
		f.advance(3.)
	if group == 18:
		check(f.current.id == "battle" and f.fight.round_no == 2, "orders after enemy turn")
	if f.current.id == "battle":
		f.current.pos = 1
		key(KEY_Z)
		# 白马坡与夏侯惇保留实际兵力，其他战斗缩短至主要验证阶段和招募。
		if group > 8 and group not in [14, 15]:
			for u in f.fight.sides[1]:
				u.hp = 1
	var special := []
	for i in 8000:
		if not f.combat or f.current.id in ["result", "confirm"]:
			break
		if f.current.id == "battle_text":
			special.append(f.fight.message)
			key(KEY_Z)
		elif f.current.id == "battle":
			f.current.pos = 1
			key(KEY_Z)
		if f.combat:
			f.advance(3.)
	if group == 8 and baima_defeat:
		check(
			f.current.get("id") == "result" and f.fight.ended == "lose" and special.is_empty(),
			"regular Baima defeat"
		)
	elif group == 8:
		check(
			(
				not f.combat
				and f.fight.ended == "baima"
				and (
					special.size()
					== (
						3
						if f.s.flags.get("yan_fallen", false) and not f.s.flags.get("wen_fallen", false)
						else 2
					)
				)
			),
			"scripted Baima retreat " + str(special)
		)
	elif group == 14 and f.fight.ended == "passage":
		check(
			not f.combat and special.size() == 11 and special[0].contains("士兵") and special[4].contains("张辽"),
			"first dispatch then Zhang Liao " + str(special)
		)
	elif group == 15:
		check(
			f.fight.ended == "petition" and f.current.id == "confirm" and special.size() == 7,
			"petition on second round " + str(special)
		)
	else:
		check(f.current.id == "result" and f.fight.ended == "win", "fight outcome " + str(group))
	if f.combat and f.current.id == "result":
		preload("res://tools/support/result_pages.gd").read_all(f, key, check)
	pages()
	if group == 15:
		check(f.current.get("id", "") == "confirm", "immediate recruitment after " + str(group))
	else:
		check(not ui.busy(), "return to field after " + str(group))


func answer_zhou(accept: bool):
	check(f.combat and f.current.id == "confirm", "choose at mountain battlefield")
	f.current.pos = 0 if accept else 1
	key(KEY_Z)
	var expected := "周仓：多谢关将军！" if accept else "周仓：这样啊，真遗憾。"
	check(
		f.current.id == "battle_text" and f.fight.message == expected,
		"Zhou response, expected %s, got %s" % [expected, f.fight.message]
	)
	key(KEY_Z)
	check(not f.combat and f.s.flags.get("beat_zhou_cang", false), "camp opens after response")


func lose_battle(group: int):
	if failures:
		return
	pages()
	key(KEY_Z)
	for i in 400:
		if f.combat and not ui.wipe.visible and f.current.get("id", "") in ["battle", "battle_text"]:
			break
		ui.advance(1. / 60.)
	check(f.combat and f.fight.fixed == group, "battle " + str(group))
	# 全排队列清空后强制判负：让敌我差距自然失败，最长等待回合结算。
	f.current.pos = 1
	key(KEY_Z)
	# 战前对白在战场上逐页播放，翻完才能确认菜单。
	for tick in 900:
		if f.current.id != "battle_text":
			break
		key(KEY_Z)
		f.advance(1. / 60.)
	f.current.pos = 1
	key(KEY_Z)
	for i in 8000:
		if f.current.get("id", "") == "battle":
			f.current.pos = 0 if f.fight.duel() else 1
			key(KEY_Z)
			if f.current.id == "target":
				key(KEY_Z)
		if f.current.id == "result":
			break
		if f.current.id == "battle_text":
			key(KEY_Z)
		f.advance(3.)
	check(f.fight.ended == "lose", "defeat " + str(group))
	if f.current.id == "result":
		key(KEY_Z)


func check_jizhou(wen_fallen: bool, gate_open: bool):
	# 对照 $AA26/$AA31/$AA52。两个路口人物和普通居民共用 323，不能只查人物编号。
	var expected := [0x691da, 0x691e3, 0x691f5, 0x691fe]
	if wen_fallen:
		expected.append_array([0x691ec, 0x69207])
	if gate_open:
		expected.append_array([0x691c8, 0x691d1])
	var seen := []
	for a in app.people.active:
		seen.append(int(a.data.rom))
	expected.sort()
	seen.sort()
	print("JIZHOU ch=", c.chapter, " step=", c.step, " residents=", seen, " expected=", expected)
	check(c.code == "10" and seen == expected, "Jizhou street cast")


# 在与袁绍谈话前的独立存档分支中，实际经过离队、继承、存读档和退还。
func handover_check():
	var roster = c.roster
	var kit := [[19, 1, true], [37, 1, true], [45, 1, true], [51, 1, true], [78, 1, true, 5]]
	var pack := [[84, 9, false], [84, 4, false], [94, 2, false], [18, 1, false], [36, 1, false]]
	roster.join(240)
	check(army.bag(240) == army.db.bags["240"], "Lu Zhao carries slot 3 before equipping")
	army.bag(240).assign(pack.duplicate(true))
	army.loadout(240).assign(kit.duplicate(true))
	f.s.armory.clear()
	army.bag(1).assign(
		[[84, 8, false], [85, 1, false], [86, 1, false], [87, 1, false], [88, 1, false], [89, 1, false]]
	)
	for link in [[240, 32], [32, 33]]:
		var source: int = link[0]
		var next_id: int = link[1]
		roster.leave([source])
		if source == 32:
			f.s.flags.yan_fallen = true
		record(8)
		check(
			f.s.flags.left_gear.get(str(source)) == pack + kit and f.s.armory.is_empty(),
			"slot 3 stays sealed after departure"
		)
		roster.join(next_id, source)
		record(8)
		check(not f.s.flags.left_gear.has(str(source)) and not f.s.armory, "handover once")
		check(
			army.bag(next_id) == pack and army.gear(next_id) == [19, 37, 45, 51, 0, 78],
			"gear, second treasure, spares and split stacks"
		)
		check(army.stats(next_id).ap == 20 and army.stats(next_id).ac == 35, "slot 3 exact stats")
	roster.return_guest(33)
	f.s.flags.wen_fallen = true
	record(8)
	var stock := {}
	for row in f.s.armory:
		stock[row[0]] = row[1]
	check(
		stock == {19: 1, 37: 1, 45: 1, 51: 1, 78: 1, 84: 12, 94: 2, 18: 1, 36: 1},
		"return equipment and overflow only after Wen"
	)
	check(army.bag(1)[0][1] == 9 and not f.s.flags.left_gear.has("33"), "last free stack and no duplicate")
	check(f.records.restore(9), "resume before handover")
	# 旧档中途换过武器，手里还留着一份路昭物品。第二次读档不得重复返还。
	for id in [32, 33]:
		f.s.flags.left_gear["240"] = (pack + kit).duplicate(true)
		f.s.armory.clear()
		if id == 33:
			f.s.flags.yan_fallen = true
			f.s.flags.wen_joined = true
		roster.join(id)
		army.loadout(id).assign([[20, 1, true]])
		army.bag(id).assign([[85, 1, false], [86, 1, false]])
		record(8)
		record(8)
		check(
			not f.s.flags.left_gear.has("240") and army.gear(id) == [20, 37, 45, 51, 0, 0],
			"keep newer gear on old save"
		)
		check(
			army.bag(id).size() == 6 and f.s.armory == [[36, 1, false], [19, 1, false], [78, 1, false]],
			"legacy overflow once"
		)
		check(f.records.restore(9), "resume before legacy join")
	f.s.flags.left_gear["240"] = (pack + kit).duplicate(true)
	f.s.flags.yan_fallen = true
	record(8)
	check(
		not f.s.flags.left_gear.has("240") and f.s.flags.left_gear.get("32") == pack + kit,
		"reserve legacy slot for Wen"
	)
	check(f.records.restore(9), "restore original campaign")
	f.s.flags.left_gear["240"] = [[37, 1, true], [94, 3, false]]
	f.s.flags.yan_fallen = true
	f.s.flags.wen_fallen = true
	f.s.armory.clear()
	record(8)
	record(8)
	check(
		not f.s.flags.left_gear.has("240") and f.s.armory == [[37, 1, false], [94, 3, false]],
		"late legacy deposit once"
	)
	check(f.records.restore(9), "continue at Yuan")


func check_zhou_at_gate():
	# 战场接受后按旧档的空行囊保存，读档不应重新发放。再回到战前走拒收路线。
	check(f.records.write(8), "save before Zhou Cang")
	go(296, 48)
	battle(15)
	var stock: Array = f.s.armory.duplicate(true)
	answer_zhou(true)
	pages()
	check(12 in f.s.order, "Zhou Cang accepts at the gate")
	if failures:
		return
	check(army.bag(12) == ZHOU_BAG and army.loadout(12).is_empty(), "Zhou Cang carries his kit at the gate")
	check(f.s.armory == stock, "no shared gear from surrender")
	if failures:
		return
	record(9)
	check(army.bag(12) == ZHOU_BAG and f.s.armory == stock, "keep Zhou Cang's bag on reload")
	army.bag(12).clear()
	record(9)
	c.roster.join(12)
	check(army.bag(12).is_empty() and army.loadout(12).is_empty() and f.s.armory == stock, "no retroactive kit")
	check(f.records.restore(8), "restore before surrender")


func flow():
	# —— 开局注入：第一章完，队伍随刘备入冀州 ——
	f.army.reset(true)
	# 前哨战按正常顺序进行。全灭分支到白马坡前再明确参战阵容，避免依赖之前的伤害掷点。
	if low_level:
		f.army.rng.seed = 1224 if baima_defeat else 2
	else:
		f.army.rng.seed = 15 if baima_defeat else 1224
	f.s.level = 8 if low_level else 99
	if low_level:
		f.army.equip_set(1, true)
		f.army.rest()
		f.army.give(f.army.bag(1), 0x5c)
	f.army.give(f.army.bag(1), ChapterOne.LETTER)
	f.s.flags.chapter_one = ChapterOne.Step.COMPLETE
	for id in [2, 3, 7]:
		f.s.order.append(id)
		f.s.members[str(id)] = {"hp": f.army.maximum(id), "bag": []}
	f.s.flags.chapter_two_liu = {"order": [1], "reserve": [], "members": {}}
	warp("00", 319, 21)
	go(319, 20)
	check(not f.s.flags.has("chapter_two"), "chapter two not armed on the street")
	check_jizhou(false, false)
	if failures:
		return
	# 步行进冀州大殿（门格 (96,23) 绝对 = 街内 (16,8)），到殿触发 init。
	go(16, 8)
	check(c.code == "16", "entered Jizhou hall")
	check(c.step == Step.AUDIENCE and f.s.chapter == 2, "init_chapter_two")
	check(f.s.order == [1, 7] and f.s.flags.get("chapter_two_view") == "liu", "Liu Bei retains Chen Deng")
	check(f.s.flags.has("left_gear"), "parting gear stored")
	record(9)
	if not low_level and not baima_defeat:
		handover_check()
	check(not app.people.by_role(33), "Wen waits for Yan")
	visit(7, 5)
	check(
		not ui.busy() and c.roster.carries(ChapterOne.LETTER) and not f.s.members.has("32"),
		"Yuan's greeting ends before presenting the letter"
	)
	record(9)
	visit(7, 5)
	check(f.current.get("extra", {}).get("items", []) == [ChapterOne.LETTER], "present Zheng Xuan letter")
	key(KEY_X)
	check(
		not ui.busy() and c.roster.carries(ChapterOne.LETTER) and not f.s.members.has("32"),
		"cancel letter to Yuan"
	)
	visit(7, 5)
	yes()
	check(f.s.order == [1, 7, 32] and c.view == "liu", "Yuan sends Yan Liang")
	check(army.bag(32) == army.db.bags["240"] and not army.loadout(32), "slot 3 unused Lu Zhao gear")
	check(army.stats(32).ap == 0 and army.stats(32).ac == 0, "Yan has no enemy stats")
	army.equip_set(32, true)
	check(army.gear(32).slice(0, 4) == [18, 36, 44, 49], "equip starting gear")
	if low_level:
		# Lv8 走冀州军械店的装备路线，不能用敌将的数据表替代我方装备。
		f.s.gold = 3500
		var offers: Array = army.db.shops[army.db.town[0x10].arms]
		for id in f.s.order:
			for k in [19 if id == 32 else 9, 37, 45, 51]:
				var bought: String = army.buy(id, k, army.Delivery.WEAR, army.slot(k))
				check(k in offers and bought.begins_with("购得"), "Jizhou arms purchase")
		check(army.stats(32).ap == 20 and army.stats(32).ac == 35, "JP $8E04 Yan equipped")
		f.s.advisor = 7
		f.update_walk()
	var outgoing: Array = army.gear(32)
	check(not c.roster.carries(ChapterOne.LETTER), "Zheng Xuan letter delivered")
	record(9)
	visit(7, 5)
	check(f.s.order == [1, 7, 32] and not ui.busy(), "no early letter or duplicate Yan")
	for guest in [32, 33]:
		if failures:
			return
		go(7, 30)
		check(c.code == "10", "left court")
		check_jizhou(false, false)
		go(15, 29)
		check(c.code == "00", "left city")
		go(320, 29)
		check(c.code == "09" and cell() == Vector2i(7, 29), "enter village from Jizhou")
		go(7, 30)
		check(cell() == Vector2i(320, 29), "leave village via gate tile")
		go(286, 72)
		crossing(Vector2i.DOWN, Vector2i(307, 86))
		if guest == 32:
			go(306, 95)
			battle(6)
			if low_level:
				var camp: int = f.army.bag(1).find([0x5c, 1, false])
				check(camp >= 0 and f.army.use_item(1, camp, 1, true).contains("扎营"), "camp between fights")
			go(304, 106)
			battle(7)
			record(9)
		if baima_defeat:
			f.army.set_troops(1, 0 if low_level else 350)
			f.army.set_troops(7, 0 if low_level else 350)
			f.army.set_troops(guest, f.army.maximum(guest) if low_level else 0)
			f.update_walk()
			check(f.army.active() == ([guest] if low_level else [1, 7]), "defeat setup")
			record(9)
		go(304, 114)
		var before: int = f.s.gold
		battle(8)
		if baima_defeat:
			check(
				c.code == "16" and cell() == Vector2i(7, 6) and c.step == Step.AUDIENCE,
				"recover in Jizhou hall"
			)
			check(
				not f.s.flags.get("yan_fallen", false) and not f.s.flags.get("done_8", false),
				"no scripted retreat flags"
			)
			return
		check(f.s.gold == before and not f.s.members.has(str(guest)), "scripted retreat, no defeat penalty")
		check(
			c.code == "00" and cell() == Vector2i(319, 21) and f.s.order == [1, 7],
			"retreat after " + str(guest)
		)
		record(9)
		go(319, 20)
		check_jizhou(guest == 33, false)
		record(9)
		check_jizhou(guest == 33, false)
		go(16, 8)
		check(c.code == "16", "return to Yuan")
		if guest == 32:
			visit(7, 5)
			check(app.people.by_role(33) != null, "Wen available")
			visit(9, 5)
			if failures:
				return
			f.current.pos = 1
			key(KEY_Z)
			pages()
			check(
				f.s.order == [1, 7] and app.people.by_role(33) != null and f.current.id == "confirm",
				"Wen asks again"
			)
			yes()
			check(f.s.order == [1, 7, 33] and not app.people.by_role(33), "Wen joins")
			check(
				army.gear(33) == outgoing and not f.s.flags.left_gear.has("32"), "Wen inherits Yan gear once"
			)
			record(9)
	# —— 投书换队 ——
	visit(7, 5)
	pages()  # 140 投书
	check(c.view == "guan" and c.step == Step.GUAN_LEAVE, "letter swaps to Guan Yu party")
	check(c.code == "19" and cell() == Vector2i(5, 7) and f.s.order == [2], "Guan room from $819F")
	check(not app.get_node("Overlay/Caption").visible, "no field caption")
	check(f.s.flags.chapter_two_liu.members.has("1"), "Liu Bei snapshot kept")
	check(
		app.people.by_role(250) != null and app.people.by_role(250).cell == Vector2(56, 56), "lady at $69330"
	)
	record(9)
	check(not f.s.flags.has("red_hare_received"), "no premature horse")
	if low_level:
		return
	# 旧档投书后被送进胡华村，读档时补齐两层出口。
	f.s.flags.erase("guan_room_started")
	warp("0B", 24, 29)
	check(f.records.write(8) and f.records.restore(8), "migrate wrong village save")
	check(c.code == "19" and cell() == Vector2i(5, 7) and app.history.size() == 2, "migration repairs room")
	go(9, 15)
	check(c.code == "19" and ui.mode == ui.Mode.TALK, "cannot abandon the lady")
	pages()
	visit(3, 3)
	check(
		f.s.order == [2, 250] and app.walk_count == 2 and not app.people.by_role(250),
		"escort joins and original removed"
	)
	check(
		f.s.armory.has([0x50, 1, false]) and not army.riding_red_hare(), "lady grants one unequipped Red Hare"
	)
	f.s.armory.erase([0x50, 1, false])
	f.s.flags.erase("red_hare_received")
	record(8)
	check(f.s.armory.has([0x50, 1, false]), "legacy Guan save restored missing horse")
	check(
		not army.riding_red_hare() and app.step_seconds() == 8. / 60.,
		"legacy save uses Red Hare pace before equipping"
	)
	army.equip_set(2, true)
	check(army.riding_red_hare() and app.step_seconds() == 8. / 60., "mounted party speed")
	record(9)
	check(
		army.riding_red_hare() and not f.s.armory.has([0x50, 1, false]),
		"mounted after reload without duplicate"
	)
	go(9, 15)
	check(c.code == "17" and cell() == Vector2i(25, 5), "returned to street")
	visit(15, 27)
	for pass_check in 2:
		check(
			(
				app.people.active.size() == 2
				and app.people.occupied(Vector2(13.5, 29.5) * 16)
				and app.people.occupied(Vector2(16.5, 29.5) * 16)
			),
			"guards moved aside"
		)
		check(not app.people.occupied(Vector2(15.5, 27.5) * 16), "passage clear")
		if pass_check == 0:
			record(9)
	go(15, 29)
	check(c.code == "00" and cell() == Vector2i(253, 86), "left Guan's town")
	check(
		not f.s.flags.get("guan_gate_open", false) and app.people.cue.is_empty(),
		"leaving town resets the passage"
	)
	go(258, 86)
	go(23, 19)
	check(c.code == "R45-20", "Hu Hua's room")
	var cash: int = f.s.gold
	army.member(2).hp = 1
	visit(6, 3)
	check(
		f.s.gold == cash and army.member(2).hp == army.maximum(2) and not c.roster.carries(0x70),
		"first visit free lodging"
	)
	record(9)
	visit(6, 3)
	check(c.roster.carries(0x70), "letter from Hu Hua")
	go(9, 15)
	go(24, 30)
	check(c.code == "00", "returned via village")
	go(255, 103)
	battle(9)
	check(c.step == Step.DONG_LING, "Sishui won")
	var settled := cell()
	f.s.flags.erase("guan_room_started")
	f.s.order.erase(250)
	f.s.members.erase("250")
	check(f.records.write(8) and f.records.restore(8), "late legacy save")
	check(
		c.step == Step.DONG_LING and cell() == settled and f.s.order == [2, 250],
		"late escort repair without losing progress"
	)
	go(257, 118)
	battle(10)
	check(c.step == Step.LUO_PASS, "Dongling won")
	go(274, 123)
	check(
		c.code == "P37-5" and ui.mode == ui.Mode.TALK and ui.pages[0].begins_with("卞喜"),
		"automatic temple invitation"
	)
	pages()
	check(
		c.code == "1A" and cell() == Vector2i(6, 5) and app.people.by_role(158).at == Vector2(9.5, 5.5) * 16,
		"Bian Xi leads to banquet"
	)
	var troops: int = army.member(2).hp
	yes()
	check(army.member(2).hp == troops / 2 and f.current.id == "confirm", "one drink and repeat")
	f.current.pos = 1
	key(KEY_Z)
	battle(11)
	check(c.step == Step.XINGYANG, "Bian Xi won")
	go(7, 15)
	go(23, 29)
	check(c.code == "00" and cell() == Vector2i(274, 123), "temple gate")
	go(279, 108)
	check(c.code == "1B" and ui.mode == ui.Mode.TALK, "Hu Ban at south gate")
	pages()
	check(
		cell() == Vector2i(5, 5) and app.people.by_role(270).cell == Vector2(6.5, 5.5) * 16,
		"Hu Ban leads to the inn"
	)
	check(
		not ui.busy() and c.actions.is_empty() and app.facing[0] == Vector2.UP,
		"Hu Ban ends #153 facing the party"
	)
	record(9)
	visit(6, 5)
	check(f.current.get("extra", {}).get("items", []) == [0x70], "letter prompt")
	f.current.pos = 1
	key(KEY_Z)
	check(c.roster.carries(0x70) and not ui.busy(), "letter kept after refusal")
	record(9)
	visit(6, 5)
	yes()
	check(
		(
			not ui.busy()
			and not c.roster.carries(0x70)
			and f.s.flags.get("hu_letter_used", false)
			and c.step == Step.XINGYANG
			and c.battle_allowed(12)
			and not Two.won(f.s.flags, 12)
		),
		"letter opens gate without resolving Wang Zhi"
	)
	record(9)
	visit(6, 5)
	check(not ui.busy() and "\f".join(ui.pages) == c.text_for("155"), "Hu warns once per talk after delivery")
	go(5, 23)
	check(
		(
			c.code == "00"
			and cell() == Vector2i(279, 108)
			and c.step == Step.QIN_QI
			and not Two.won(f.s.flags, 12)
		),
		"Xingyang gate without staying"
	)
	go(280, 93)
	battle(13)
	check(c.step == Step.FERRY, "Qin Qi won")
	go(280, 91)
	walk(Vector2i.UP)
	check(c.ferry.sailing and c.ferry.embarking, "Mengjin boarding")
	if failures:
		return
	for i in 600:
		if c.ferry.waiting:
			break
		c.advance_ferry(1. / 60.)
	check(c.ferry.waiting and app.bgm.current_track == 0x12, "ship before Hebei landed")
	for i in 28:
		c.advance_ferry(1. / 60., c.ferry.ashore)
	check(
		cell() == Vector2i(286, 72) and not c.ferry.sailing and app.bgm.current_track != 0x12, "Hebei landed"
	)
	go(296, 48)
	battle(14)
	check(c.step == Step.BANDITS, "Xiahou Dun won")
	if not low_level:
		retry_ferry()
		check_zhou_at_gate()
		if failures:
			return
	go(296, 48)
	battle(15)
	check(c.step == Step.BANDITS, "Zhou Cang fight")
	var stock_before_zhou: Array = f.s.armory.duplicate(true)
	answer_zhou(false)
	pages()
	check(not f.s.members.has("12") and not ui.busy(), "decline now, recruit later")
	check(f.s.armory == stock_before_zhou, "no gear on refusal")
	walk(Vector2i.UP)
	check(c.code == "06" and app.people.active.size() == 4, "three bandits plus leader after refusal")
	record(9)
	check(app.people.active.size() == 4, "reloaded camp")
	visit(22, 24)
	yes()
	check(12 in f.s.order and c.step == Step.GUCHENG, "Zhou Cang joins")
	if failures:
		return
	check(army.bag(12) == ZHOU_BAG and f.s.armory == stock_before_zhou, "personal kit in camp")
	check(army.stats(12).ap == 0 and army.stats(12).ac == 0, "carried gear adds no stats")
	if failures:
		return
	for row in ZHOU_BAG:
		army.equip(12, army.equipment_options(12).rfind(row))
	check(army.gear(12) == [14, 37, 45, 50, 0, 0] and army.bag(12).is_empty(), "equip the four personal items")
	check(army.stats(12).ap == 20 and army.stats(12).ac == 30, "Zhou Cang equipped stats")
	check(f.s.armory == stock_before_zhou, "equipping uses only the personal kit")
	check(app.people.active.size() == 3 and not app.people.by_role(12), "only recruits leave")
	for a in app.people.active:
		check(
			int(a.data.id) == 254 and Two.speak(c.step, c.view, c.code, 254, c.roster) == [["say", "16f"]],
			"bandit greeting"
		)
	go(23, 26)
	check(cell() == Vector2i(296, 48), "exit at camp gate")
	walk(Vector2i.DOWN)
	go(296, 48)
	check(app.people.active.size() == 3 and not ui.busy(), "camp on revisit")
	go(23, 26)
	# 青州：张飞拦门，蔡阳在城西出现。城内分开交谈。
	check(not app.people.by_role(248), "no Cai Yang before duel")
	go(353, 35)
	check(ui.mode == ui.Mode.ENCOUNTER and ui.wipe.group == 16 and not f.combat, "Gucheng entrance")
	ui.advance(110. / 60.)
	check(
		ui.battlefield.visible and ui.battlefield.kind == ui.battlefield.CITY and not ui.box.visible,
		"city panorama before dialogue"
	)
	ui.advance(25. / 60.)
	check(
		ui.mode == ui.Mode.TALK and ui.pages.size() == 7 and ui.pages[0].begins_with("张飞") and not f.combat,
		"Zhang Fei dialogue without combat"
	)
	key(KEY_X)
	check(
		ui.mode == ui.Mode.TALK and ui.page == 0 and not f.s.flags.get("done_16", false),
		"B keeps Zhang Fei at the gate"
	)
	pages()
	check(c.code == "00" and app.people.by_role(248) != null, "Cai Yang appears immediately")
	record(9)
	visit(350, 36)
	battle(17)
	check(not 3 in f.s.order and not app.people.by_role(248), "Cai Yang removed without recruitment")
	go(353, 35)
	check(
		c.code == "18" and app.people.by_role(3) and app.people.by_role(11) != null, "both generals in city"
	)
	visit(26, 13)
	yes()
	check(not 3 in f.s.order and 11 in f.s.order and not app.people.by_role(11), "Zhao first")
	visit(27, 13)
	yes()
	check(11 in f.s.order and c.step == Step.GUANDING, "Zhao Yun joins")
	record(9)
	# 关定村向关定辞行，随后切冀州刘备房。
	go(26, 21)
	go(320, 29)
	go(7, 21)
	check(c.code == "13", "Guan Ding home")
	check(army.give(army.bag(250), 0x54), "escort inventory")
	visit(3, 2)
	check(messenger_frames == 128, "continuous entrance from doorway to Liu Bei")
	check(
		(
			9 in f.s.order
			and army.bag(9).has([0x54, 1, false])
			and not f.s.flags.get("guan_ping_adopted", false)
		),
		"Guan Ping carries items before adoption"
	)
	check(f.s.order == [1, 7, 9], "Liu, Chen and messenger")
	check(c.view == "liu" and not app.people.by_role(9), "view back to Liu Bei")
	check(c.step == Step.ESCAPE and 2 in f.s.reserve and 1 in f.s.order, "Guan Yu remains at Guan Ding manor")
	check(7 in f.s.order, "Chen Deng back")
	check(
		c.code == "20" and cell() == Vector2i(7, 4) and not f.s.members.has("250"), "Liu room, escort ended"
	)
	go(5, 10)
	check(c.code == "10" and cell() == Vector2i(23, 22), "Liu home exit")
	check_jizhou(true, true)
	visit(15, 27)
	check(
		app.people.occupied(Vector2(15.5, 27.5) * 16) and not f.s.flags.get("ji_gate_open", false),
		"guards wait for permission"
	)
	go(16, 8)
	check(c.code == "16", "back in Jizhou hall")
	visit(7, 5)
	check(
		c.code == "16" and not ui.busy() and f.s.flags.get("yuan_permission", false),
		"permission without indoor battle"
	)
	go(7, 30)
	visit(15, 27)
	check(
		app.people.occupied(Vector2(13.5, 29.5) * 16) and app.people.occupied(Vector2(16.5, 29.5) * 16),
		"both guards moved"
	)
	record(9)
	if not low_level:
		guo_defeat()
	go(15, 29)
	check(c.code == "00" and cell() == Vector2i(319, 20), "intercept outside city")
	battle(18)
	check(c.step == Step.COMPLETE and c.view == "liu", "chapter two complete")
	check(Two.valid_party(f.s), "valid final party")
	go(320, 29)
	go(7, 21)
	visit(3, 2)
	check(ui.pages[ui.page].replace("\n", "").contains("关将军在里面等候多时"), "wait upstairs")
	go(6, 2)
	check(
		c.code == "S45-4" and app.people.by_role(2) != null and app.people.by_role(3) != null,
		"brothers waiting through real door"
	)
	visit(11, 8)
	yes()
	check(
		2 in f.s.order and 12 in f.s.order and not app.people.by_role(2) and app.people.by_role(3) != null,
		"Guan and Zhou rejoin"
	)
	record(9)
	check(army.gear(12) == [14, 37, 45, 50, 0, 0] and army.bag(12).is_empty(), "keep Zhou Cang gear through reunion")
	visit(13, 8)
	yes()
	check(3 in f.s.order and 11 in f.s.order and app.people.active.is_empty(), "Zhang and Zhao rejoin")
	check(army.bag(9).has([0x54, 1, false]), "escort inventory preserved through reunion")
	record(9)
	go(14, 10)
	visit(3, 2)
	var before := Vector2i(army.stats(9).strength, army.stats(9).iq)
	yes()
	check(
		(
			f.s.flags.get("guan_ping_adopted", false)
			and Vector2i(army.stats(9).strength, army.stats(9).iq) == before + Vector2i(10, 10)
		),
		"Guan Ping adoption"
	)
	record(9)
	visit(3, 2)
	check(Vector2i(army.stats(9).strength, army.stats(9).iq) == before + Vector2i(10, 10), "one bonus only")
	go(8, 14)
	go(7, 30)
	pages()
	check(c.chapter == 3 and c.code == "21" and cell() == Vector2i(23, 6), "to Jingzhou after reunion")
	for slot in [8, 9]:
		f.records.erase(slot)


func retry_ferry():
	if failures:
		return
	record(9)
	check(f.s.flags.recovery == 3, "without visiting Luoyang Hu Hua is still the checkpoint")
	army.member(2).hp = 0
	c.after_battle(-1, "lose")
	check(
		c.code == "R45-20" and cell() == Vector2i(6, 4) and not f.s.flags.has("mengjin_crossed"),
		"return south of Mengjin"
	)
	go(9, 15)
	check(c.code == "0B" and cell() == Vector2i(23, 19), "Hu Hua door")
	go(24, 30)
	check(c.code == "00" and cell() == Vector2i(259, 86), "Hu Hua village gate")
	go(274, 123)
	go(23, 29)
	go(279, 108)
	go(5, 23)
	go(280, 91)
	crossing(Vector2i.UP, c.ferry.HEBEI)
	check(c.step == Step.BANDITS and f.s.flags.done_14, "cross again after wipeout")
	go(296, 48)
	check(ui.mode == ui.Mode.ENCOUNTER and ui.wipe.group == 15, "no replay of Xiahou Dun")
	if failures:
		return
	lose_battle_for_test(15)
	check(c.code == "R45-20" and not f.s.flags.has("done_15"), "Zhou Cang still pending")
	if failures:
		return
	check(f.records.restore(9), "back to last Northern shore save")
	warp("8C", 23, 41)
	record(8)
	check(f.s.flags.recovery == 4, "Luoyang checkpoint survives reload")
	army.member(2).hp = 0
	c.after_battle(-1, "lose")
	check(c.code == "9A" and cell() == Vector2i(7, 6), "Luoyang differs only by visit")
	go(7, 30)
	check(c.code == "8C" and cell() == Vector2i(23, 9), "Luoyang palace door")
	go(23, 44)
	check(c.code == "00" and cell() == Vector2i(287, 121), "Luoyang gate")
	check(f.records.restore(9), "restore Northern shore for victory path")


func lose_battle_for_test(group: int):
	f.s.level = 1
	for id in f.s.reserve:
		army.member(id).hp = army.maximum(id)
	for id in f.s.order:
		army.member(id).hp = 1
	lose_battle(group)


func guo_defeat():
	if failures:
		return
	go(15, 29)
	check(c.code == "00" and f.s.flags.recovery == 5, "Guo Tu checkpoint is set on leaving the gate")
	lose_battle_for_test(18)
	check(
		c.code == "13" and cell() == Vector2i(3, 3) and ui.mode == ui.Mode.TALK, "rescued in Guan Ding home"
	)
	check(
		c.step == Step.COMPLETE and f.s.flags.get("guo_survived", false) and not f.s.flags.has("done_18"),
		"story continues without credit for winning"
	)
	check(
		army.active() == [1] and army.member(7).hp == 0 and army.member(9).hp == 0,
		"only Liu recovers in this group"
	)
	pages()
	check(ui.pages[ui.page].replace("\n", "").contains("正在隔壁等着您"), "rescue dialogue")
	record(8)
	go(6, 2)
	visit(11, 8)
	yes()
	visit(13, 8)
	yes()
	check(
		2 in f.s.order and 3 in f.s.order and 11 in f.s.order and 12 in f.s.order,
		"can still reunite after defeat"
	)
	go(14, 10)
	go(8, 14)
	check(c.code == "09" and cell() == Vector2i(7, 21), "Guan Ding house door")
	go(7, 30)
	pages()
	check(c.chapter == 3 and c.code == "21", "can leave Guan Ding for Jingzhou after defeat")
	check(f.records.restore(9), "restore gate for Guo Tu victory path")


func defeat_flow():
	if failures:
		return
	f.army.reset(true)
	f.s.level = 2
	f.s.flags.chapter_one = ChapterOne.Step.COMPLETE
	warp("16", 8, 16)
	check(c.step == Step.AUDIENCE, "init again")
	for k in ["yan_joined", "yan_fallen", "wen_joined", "wen_fallen"]:
		f.s.flags[k] = true
	talk(7, 5)
	pages()
	visit(3, 3)
	warp("00", 255, 102)
	walk(Vector2i.DOWN)
	lose_battle(9)
	check(c.code == "R45-20" and c.step == Step.SLUICE, "defeat in Hu Hua's room")
	check(
		f.army.member(2).hp == f.army.maximum(2) and 250 in f.s.order,
		"Guan Yu and escort intact after respawn"
	)
	f.s.level = 30
	for id in f.s.order:
		f.army.member(id).hp = f.army.maximum(id)
	warp("00", 255, 102)
	walk(Vector2i.DOWN)
	battle(9)
	check(c.step == Step.DONG_LING, "retry after respawn")
	check(f.s.flags.get("done_9", false), "done flag kept")
	walk(Vector2i.DOWN)
	check(not ui.busy(), "no re-encounter after done flag")


func crossing(direction: Vector2i, destination: Vector2i):
	if failures:
		return
	walk(direction)
	check(c.ferry.sailing and c.ferry.embarking, "Baima boarding")
	if failures:
		return
	for i in 600:
		if c.ferry.waiting:
			break
		c.advance_ferry(1. / 60.)
	check(c.ferry.waiting and app.bgm.current_track == 0x12, "ship before Baima shore")
	for i in 28:
		c.advance_ferry(1. / 60., c.ferry.ashore)
	check(cell() == destination and not c.ferry.sailing and app.bgm.current_track != 0x12, "Baima shore")


func visit(x: int, y: int):
	if failures:
		return
	go(x, y, true)
	if failures:
		return
	key(KEY_Z)
	check(ui.mode in [ui.Mode.TALK, ui.Mode.COMMAND], "walk and talk " + str(Vector2i(x, y)))
	pages()


func record(slot: int):
	if failures:
		return
	var old: int = c.step
	var where := cell()
	var order: Array = f.s.order.duplicate()
	check(f.records.write(slot), "save " + str(slot))
	f.army.reset()
	check(f.records.restore(slot), "load " + str(slot))
	check(c.step == old and cell() == where and order == f.s.order, "restored state")


func run():
	AudioServer.set_bus_mute(0, true)
	app = load("res://game/main.tscn").instantiate()
	app.get_node("Music").settings_path = ""
	root.add_child(app)
	app.set_process(false)
	ui = app.front
	c = ui.campaign
	f = ui.field
	army = f.army
	f.fast_text = true
	f.encounters = false
	f.records.folder = "user://chapter2_test_" + str(Time.get_unix_time_from_system())
	await process_frame
	key(KEY_ENTER)
	await process_frame
	key(KEY_ENTER)
	await process_frame
	preload("res://tools/support/dialogue_steps.gd").opening(ui)
	await process_frame
	pages()
	flow()
	if not failures and not low_level and not baima_defeat:
		defeat_flow()
	for slot in [8, 9]:
		f.records.erase(slot)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(f.records.folder))
	print("CHAPTER TWO ", checks, " checks, ", failures, " failures")
	app.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))
