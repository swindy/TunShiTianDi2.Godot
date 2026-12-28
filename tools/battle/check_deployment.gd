extends "res://tools/story/check_story_party.gd"
## 核对出阵战位，含 $E1F0 隐藏关羽和 $A6F5 使用锦囊。
## 本作自定义规则：军师任命不再把本人挪到队列末尾；日版 $96A2 对照记录中
## 有军师在场时会与本作出阵顺序不同，其余战斗指令与剧情分支仍沿用日版。
const DIR = "res://build/fc2-run/jp/deployment/"
const CASES = "siege-wounded three fallen reserve alone bowang bowang-default boat boat-field hail thunder fan fan-away fan-fallen fan-alone fan-advisor jinyan changsha fushui lure hidden hidden-middle relief relief-late"


func configure(row: Dictionary):
	army.reset(true)
	f.s.chapter = 5
	f.s.flags.chapter_five = Five.Step.JINNANG
	f.s.flags.done_41 = true
	f.s.level = 32
	var ids := Array(PackedInt32Array(row.team))
	for id in ids:
		if not f.s.members.has(str(id)):
			c.roster.join(id)
	f.s.order = ids
	f.s.reserve.clear()
	f.s.advisor = int(row.advisor)
	var fallen := PackedInt32Array(row.dead)
	for id in ids:
		army.member(id).hp = 0 if id in fallen else army.maximum(id)
	f.update_walk()


func front_slots() -> Array:
	var cells := [0, 0, 0, 0, 0]
	for u in f.fight.sides[0]:
		cells[u.slot] = u.id
	return cells


func test_bag(row: Dictionary):
	var index: String = row.text.back()  # $D297 记录值
	var id: int = army.Deployment.battle_ids(f.s, 42).front()
	check(army.give(army.bag(id), 0x77), "supply item")
	var initial := cell()
	# 用第五章通关用例的开局种子单验锦囊，不让随机突袭抢在下令前击倒持有者。
	army.rng.seed = 0xFC200 + 42
	f.begin_combat(42)
	var turns := {}
	for roll in 64:
		turns[f.fight.opening(roll)] = true
	check(
		turns.has(f.Battle.Opening.ENEMIES) and turns.has(f.Battle.Opening.NORMAL),
		"Fan allows ambush and regular turns"
	)
	for n in 10:
		if f.current.id != "battle_text":
			break
		key(KEY_Z)
	check(f.current.id == "battle" and f.chosen.id == id, "42 starts with normal orders")
	if failures:
		return
	f.current.pos = 4
	key(KEY_Z)
	check(f.current.id == "consume" and f.current.extra.items == army.bag(id), "choose bag from carrier")
	if failures:
		return
	f.current.pos = army.bag_index(id, 0x77)
	key(KEY_Z)
	for i in 5:
		if f.current.id != "action":
			break
		f.current.pos = 4
		key(KEY_Z)
	# 这里单验日版的出阵分支，避免孤军先被敌将打倒。完整回合在第五章和剧情分支中实跑。
	f.fight.queue = f.fight.queue.filter(func(row): return row.unit.side == 0 and row.unit.id == id)
	check(f.fight.queue.size() == 1 and f.fight.queue[0].cmd.k == 0x77, "carrier queued the bag")
	for tick in 100:
		if f.current.id != "play":
			break
		f.advance(2.)
	check(
		f.current.id == "battle_text", "stratagem activated on turn " + f.current.id + " " + f.fight.message
	)
	if failures:
		return
	var lines := []
	for n in 12:
		if f.current.get("id", "") != "battle_text":
			break
		check(f.current.extra.event == index, "$A6E4 -> " + index)
		lines.append(f.fight.message.replace("　", "\n"))
		key(KEY_Z)
		if not f.combat:
			break
	check(
		not f.combat and f.fight.ended == "withdraw" and not ui.busy() and cell() == initial,
		"withdrawal on same tile"
	)
	check(c.roster.carries(0x77) and not f.s.flags.get("fan_taken", false), "retry")
	var raw: Array = c.battle_record(index, 67)
	check(lines == raw.map(func(q): return q.line.replace("　", "\n")), "all pages " + index)
	print("WITNESS ", JSON.stringify([index, lines]))


func adviser_menu(id: int, spoken: String, value: int):
	f.open_commands()
	f.dispatch(1)
	f.team(1)
	f.current.pos = f.s.order.find(id)
	key(KEY_Z)
	check(
		f.s.advisor == value and f.info == c.text_all[spoken].replace("{actor}", army.who(id)),
		"adviser " + str(id) + " #" + spoken + " " + f.info
	)
	f.close()


func adviser_tests():
	var refs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "advisers.json"))
	check(refs.size() == 7, "adviser samples")
	for name in refs:
		var data: Dictionary = refs[name]
		var team: Array = data.initial.map(func(v): return int(v[0]))
		var holder = func(rows):
			for row in rows:
				if int(row[2]) & 64:
					return int(row[0])
			return 0
		configure({"team": team, "advisor": holder.call(data.initial), "dead": []})
		f.s.chapter = 6
		f.s.flags = {}
		if name == "shu":
			f.s.flags.chapter_six = Six.Step.PANGTONG
			army.member(3).hp = 0
			army.member(15).hp = 1
			c.run([["shu_dispatch"]])
			for id in [15, 3]:
				check(army.member(id).hp == army.maximum(id), "rejoin at full strength " + str(id))
		elif name.begins_with("relief"):
			f.s.flags.chapter_six = Six.Step.LUOFENG
			c.roster.fushui_relief()
		else:
			f.s.flags.north_done = true
			f.s.flags.mother_done = true
			if name.begins_with("jiang"):
				f.s.flags.chapter_six = Six.Step.BEIFA
				c.run([["join", 18], ["flag", "jiangwei_done"], ["stage", Six.Step.JIETING]])
			else:
				f.s.flags.jiangwei_done = true
				f.s.flags.chapter_six = Six.Step.JIETING
				c.run([["jiang_stays"], ["return_from_tianshui"]])
		var expected: Array = data.final.map(func(v): return int(v[0]))
		var commander: int = holder.call(data.final)
		check(
			f.s.order == expected and f.s.advisor == commander,
			name + " JP order " + str(f.s.order) + " adviser " + str(f.s.advisor)
		)
		check(front(57) == expected.slice(0, 5), name + " five seats")
		if failures:
			return
	configure({"team": [3, 9, 87, 123, 15, 18, 8], "advisor": 87, "dead": [8]})
	adviser_menu(3, "a", 87)
	adviser_menu(8, "c", 87)
	adviser_menu(123, "a", 87)
	army.loadout(123).append(army.wear_row(0x4e, army.TREASURE))
	check(army.stats(123).iq == 160 and army.skills(123).is_empty(), "book reaches 160, empty strategy table")
	adviser_menu(123, "9", 123)
	army.loadout(123).pop_back()
	adviser_menu(123, "b", 0)
	adviser_menu(18, "9", 18)
	adviser_menu(15, "9", 15)
	adviser_menu(15, "b", 0)
	f.s.flags.guan_ping_adopted = true
	army.loadout(9).append(army.wear_row(0x4e, army.TREASURE))
	check(army.stats(9).iq == 120 and army.stats(9).strength == 170, "Guan Ping after $E961")


func flow():
	adviser_tests()
	if failures:
		return
	var order := [2, 3, 11, 8, 12, 9, 13]
	configure({"team": order, "advisor": 0, "dead": []})
	for mask in 128:
		for i in order.size():
			army.member(order[i]).hp = 100 if mask & (1 << i) else 0
		for adviser in [0] + order:
			f.s.advisor = adviser
			var expected: Array = army.active()
			# 金雁桥 $A43D 按行军顺序选首位健在者。军师也能领战，不按普通五人阵容后移。
			if mask:
				var champion: int = order[0]
				for seat in order.size():
					if mask & (1 << seat):
						champion = order[seat]
						break
				check(
					front(82) == [champion] and f.fight.sides[1].size() == 1 and f.fight.sides[1][0].id == 81,
					"Jinyan duel mask %d adviser %d" % [mask, adviser]
				)
				check(
					army.speaker_name() == army.who(champion) and army.marching()[0] == champion,
					"Jinyan speaker and march leader"
				)
			check(front(57) == expected.slice(0, 5), "mask %d adviser %d" % [mask, adviser])
			if failures:
				return
	for name in CASES.split(" "):
		var row: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + name + ".json"))
		configure(row)
		# $309 的 F9 在编队前就已开始第 44 战。
		var group := int(row.group) if row.group != 43 else 44
		front(group)
		check(front_slots() == Array(PackedInt32Array(row.visible)), name + " slots " + str(front_slots()))
		if name.begins_with("relief"):
			army.member(3).hp = 0
			var speaker: String = army.who(int(row.names[1][2]))
			var dialog: Array = c.BattleDialogue.record("476", army, 81, true, 0, f.fight.opening_name)
			check(
				dialog[1].line.contains(speaker + "将军") and dialog[2].actor.id == int(row.reply),
				"name and portrait " + name
			)
		if group == 44:
			var seat: int = Array(PackedInt32Array(row.front)).find(2)
			check(f.fight.reinforce(2, 1), "Guan Yu attacks")
			check(
				(
					f.fight.sides[0].map(func(u): return u.id) == Array(PackedInt32Array(row.front))
					and f.fight.sides[0][seat].slot == seat
				),
				"returned " + name
			)
		if group == 42:
			check(Rules.stratagem(f.fight.live(0)) == row.text.back(), "stratagem " + name)
			if row.text.back() != "307":
				test_bag(row)
		if failures:
			return
	var formations: Array = JSON.parse_string(FileAccess.get_file_as_string(DIR + "formations.json"))
	check(formations.size() == 11, "all formation entry traces")
	for row in formations:
		configure(row)
		f.s.form = int(row.before)
		front(int(row.group))
		check(
			f.fight.live(0).size() == row.present and front_slots() == Array(PackedInt32Array(row.visible)),
			row.key + " actual participants"
		)
		check(
			f.fight.buffs[0].form == row.after and f.s.form == row.after and f.s.advisor == row.advisor,
			row.key + " formation and office"
		)
	print(
		"DEPLOYMENT (adviser-independent slots) states=1024 encounters=",
		CASES.split(" ").size(),
		" checks=",
		checks,
		" errors=",
		failures
	)
