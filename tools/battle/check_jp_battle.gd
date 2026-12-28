extends "res://tools/check_system.gd"
## 日版分支的整轮回归，逐项数值见 check_fc_math.gd。
var b


func setup(group := 7):
	# 军师按队列顺序出阵，倒下时解除任命，补满兵力不会恢复头衔。
	for id in party.state.order:
		party.replenish(id)
	if not party.state.advisor:
		check(party.Deployment.appoint(party, 8) == "9", "appoint a living adviser for the next case")
	check(party.state.advisor == 8, "independent battle setup")
	party.rest()
	party.state.form = 0
	b.start(party, group, 0)
	b.near_water = true


func run():
	AudioServer.set_bus_mute(0, true)
	load_game()
	await process_frame
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	party.reset()
	party.state.level = 55
	party.state.tp = 240
	for id in [8, 7]:
		ui.campaign.roster.join(id)
	party.state.advisor = 8
	party.rest()
	b = field.fight
	field.begin_combat(7)
	for i in 10:
		if field.current.id != "battle_text":
			break
		key(KEY_Z)
	check(50 in b.tactics() and not 49 in b.tactics() and not 51 in b.tactics(), "battle smoke")
	field.combat_command(2)
	choose(4)
	choose(5)
	var index: int = field.current.extra.spells.find(30)
	check(index >= 0, "learned bagua")
	if index >= 0:
		choose(index)
		check(field.current.id == "target" and field.current.rows.size() == 5, "choose gate")
		choose(4)
		check(b.plans[0].target.slot == 4, "stored gate")
		b.queue = [{"unit": b.sides[0][0], "cmd": b.plans[0]}]
		b.step()
		check(b.buffs[0].form == 9 and b.buffs[0].gate == 4 and party.state.spent == 48, "bagua cost")
		check(
			(
				b.gate_result(b.sides[0][4]) == 0
				and b.gate_result(b.sides[0][0]) == 1
				and b.gate_result(b.sides[0][1]) == -1
			),
			"three gate results"
		)
		b.set_hp(b.sides[0][3], 0)
		check(b.buffs[0].form == 0, "four cannot keep bagua")
	field.close()
	field.combat = false
	for form in range(1, 10):
		setup()
		var u = b.sides[0][0]
		b.magic(u, u, 21 + form)
		check(b.buffs[0].form == form, "cast form " + str(form))
		var adviser_slot: int = -1
		for fighter in b.sides[0]:
			if fighter.id == 8:
				adviser_slot = fighter.slot
		check(adviser_slot >= 0, "adviser fights in queue order")
		b.set_hp(b.sides[0][adviser_slot], 0)
		check(b.buffs[0].form == (0 if form == 9 else form), "4 survive")
		check(
			b.sides[0][adviser_slot].id == 8 and not party.state.advisor and not party.available(),
			"fallen adviser releases command"
		)
		var second: int = 3 if b.sides[0][3].hp > 0 else 4
		b.set_hp(b.sides[0][second], 0)
		check(not b.buffs[0].form and not party.state.form, "3 survive")
	setup()
	var a = b.sides[0][0]
	var e = b.sides[1][0]
	b.set_form(0, 8)
	var expiry: int = b.buffs[0].until
	check(expiry >= 2 and expiry <= 7, "veil range")
	b.set_hp(a, 1)
	b.magic(a, a, 20)
	check(a.hp == 1, "veil stops heal")
	b.set_form(1, 8)
	b.magic(a, a, 20)
	check(a.hp > 1, "opposite veil cancels stop")
	b.round_no = expiry
	b.end_effects()
	check(b.buffs[0].form == 0, "veil expiry")
	b.set_form(1, 3)
	b.set_form(0, 2)
	check(b.hit_count(a) == 2, "white horse counter")
	b.set_form(1, 0)
	check(b.hit_count(a) == 1, "counter removed")
	b.set_form(1, 9, 4)
	var blood: int = e.hp
	var self_hp: int = a.hp
	for i in 12:
		b.strikes.clear()
		b.strike(a, e)
		if a.hp < self_hp:
			break
	check(e.hp == blood and a.hp < self_hp, "reflected weapon")
	setup()
	a = b.sides[0][0]
	e = b.sides[1][0]
	b.magic(e, e, 46, true)
	blood = e.hp
	self_hp = a.hp
	b.magic(a, e, 1, true)
	check(e.hp == blood and a.hp < self_hp and not e.status.has(46), "reflection used once")
	b.magic(a, e, 1, true)
	check(e.hp < blood, "second spell lands")
	b.magic(a, e, 41, true)
	b.magic(a, e, 42, true)
	check(e.status.has(41) and b.buffs[0].has(42), "siege flags")
	b.magic(a, e, 38, true)
	b.magic(a, e, 39, true)
	b.magic(a, a, 50, true)
	check(b.buffs[0].has(50), "smoke applied")
	b.magic(a, a, 31, true)
	b.magic(a, a, 33, true)
	b.magic(e, e, 34, true)
	check(
		(
			e.status.is_empty()
			and not b.buffs[0].has(31)
			and not b.buffs[0].has(42)
			and not b.buffs[0].has(33)
			and not b.buffs[0].has(50)
		),
		"dispel"
	)
	b.magic(a, e, 39, true)
	for i in 10:
		b.end_effects()
	check(e.status.has(39), "persistent bind")
	for enemy in b.sides[1]:
		enemy.status[38] = true
	check(b.defeated(1), "no free defenders")
	setup()
	a = b.sides[0][0]
	e = b.sides[1][0]
	b.set_form(0, 7)
	var spend: int = party.state.spent
	b.magic(a, {"side": 1, "all": true, "hp": 1}, 10)
	check(b.changes.is_empty() and party.state.spent == spend + 10, "blocked group cost once")
	b.set_form(0, 0)
	b.magic(a, {"side": 1, "all": true, "hp": 1}, 10, true)
	check(b.changes.size() == 5, "all-target")
	setup(112)
	for slot in 5:
		check(
			b.step() and b.changes.keys() == [slot] and b.cue == 0x30 and b.effect_id() == 2,
			"round fire " + str(slot)
		)
	b.field_fire = false
	check(not b.step() and not b.step() and b.changes.is_empty(), "rain cancels fire")
	for group in party.db.battles.size():
		if group == 32:
			continue
		setup(group)
		for round_index in 4:
			if b.ended != "":
				break
			b.turn()
			var steps := 0
			while b.ended == "" and b.step():
				steps += 1
				if steps > 80:
					break
			check(steps <= 80, "round exit " + str(group))
			for side in 2:
				check(
					b.live(side).size() <= 5 and (b.buffs[side].form == 0 or b.live(side).size() >= 4),
					"formation " + str(group)
				)
	print("JP BATTLE ", checks, " checks, ", failed, " failures")
	app.queue_free()
	await process_frame
	quit(int(failed > 0))
