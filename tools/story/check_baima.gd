extends "res://tools/check_chapter_two.gd"


## 白马渡船、军师共享计策及原版会心。带 --shots 可导出实机画面。
func shot(tag: String):
	if "--shots" not in OS.get_cmdline_user_args():
		return
	f.queue_redraw()
	for i in 3:
		await RenderingServer.frame_post_draw
	var path := "res://build/baima_fix/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))
	check(root.get_texture().get_image().save_png(path + tag + ".png") == OK, tag)


func sail_path(legs: Array, shore: Vector2i, snap := false):
	var expect: Vector2 = app.pos
	walk(legs[0][0])
	check(c.ferry.sailing and c.ferry.embarking and app.bgm.current_track != 0x12, "walk to ship")
	if failures:
		return
	var ticks := 0
	for frame in 48:
		ui.advance(1. / 60.)
		if frame < 16:
			expect += Vector2(legs[0][0])
		check(app.pos == expect and c.ferry.visible, "boarding frame " + str(frame + 1))
		check(app.party_member_visible(0) == (frame < 15), "leader disappears on arrival")
		check((app.bgm.current_track == 0x12) == (frame == 47), "start boat track")
		ticks += 1
	for leg in legs:
		for i in leg[1] * 8:
			if ticks == 48 and i < 8:
				continue
			ui.advance(1. / 60.)
			ticks += 1
			expect += Vector2(leg[0]) * 2
			check(app.pos == expect and c.ferry.visible, "boat frame " + str(ticks))
			if ticks >= 8:
				check(app.grid.get_pixelv(cell()).g8 == 10, "water " + str(cell()))
			if failures:
				return
			if snap and ticks == 104:
				await shot("river")
	check(c.ferry.waiting, "docked")
	if snap:
		await shot("dock")
	var input := "ui_down" if shore.y == 86 else "ui_up"
	check(not app.get_node("Overlay/Caption").visible, "no landing hint")
	key(KEY_DOWN if shore.y == 86 else KEY_UP)
	check(c.ferry.waiting, "no dedicated landing key")
	Input.action_press("ui_up" if shore.y == 86 else "ui_down")
	ui.advance(1. / 60.)
	Input.action_release("ui_up" if shore.y == 86 else "ui_down")
	check(c.ferry.waiting, "wrong landing direction blocked")
	Input.action_press(input)
	for i in 28:
		ui.advance(1. / 60.)
		if i >= 12:
			expect += c.ferry.ashore
		check(app.pos == expect and app.party_member_visible(0), "step off " + str(i))
	Input.action_release(input)
	check(not c.ferry.sailing and cell() == shore and app.bgm.current_track != 0x12, "land")
	print("SAIL ", ticks, " frames to ", cell())


func spell_test():
	f.s.advisor = 0
	f.open_commands()
	f.dispatch(1)
	f.team(1)
	f.current.pos = 0
	key(KEY_Z)
	check(f.s.advisor == 1, "appoint Liu Bei")
	f.close()
	f.begin_combat(6)
	for i in 12:
		if f.current.id != "battle_text":
			break
		key(KEY_Z)
	var b = f.fight
	var yan = b.sides[0].filter(func(u): return u.id == 32).front()
	check(b.sides[0][0].id == 1, "Liu Bei keeps his queue slot as adviser")
	for slot in yan.slot:
		b.plans[slot] = b.choice("guard")
	f.choose_turn()
	check(f.chosen.id == 32 and army.skills(32).is_empty(), "Yan without personal skills")
	f.s.advisor = 0
	f.combat_command(2)
	check(f.info == "尚未任命军师", "missing")
	f.s.advisor = 1
	var hp = army.member(1).hp
	army.member(1).hp = 0
	f.combat_command(2)
	check(f.info == "军师已阵亡", "dead")
	army.member(1).hp = hp
	f.current.pos = 2
	key(KEY_Z)
	check(f.current.id == "spell", "open tactics")
	if failures:
		return
	var spells = f.current.extra.spells
	check(
		spells.filter(func(k): return k > 0) == army.skills(1).filter(func(k): return k <= 20), "advisor list"
	)
	var k: int = (
		spells
		. filter(func(n): return n and army.spell(n).cost > 0 and b.eligible(n) and army.spell(n).kind < 4)
		. front()
	)
	f.current.pos = spells.find(k)
	b.plans[0] = b.choice("spell", {}, k)
	check(b.available_tp() == army.available() - army.spell(k).cost, "reserved TP")
	b.plans[0] = b.choice("guard")
	f.s.spent = army.capacity()
	key(KEY_Z)
	check(f.current.id == "spell" and f.info == "谋略值不足", "TP warning")
	f.s.spent = 0
	f.info = ""
	await shot("yan_spell")
	key(KEY_Z)
	if f.current.id == "target":
		key(KEY_Z)
	for i in b.sides[0].size():
		if f.current.id != "action":
			break
		f.combat_command(6)
	var row = b.queue.filter(func(r): return r.get("unit", {}).get("id") == 32)
	check(row.size() == 1 and row[0].cmd.k == k, "command queued")
	if failures:
		return
	b.queue.assign(row)
	b.step()
	print("CAST ", b.message, " TP ", f.s.spent)
	f.timer = f.action_duration() * .5
	await shot("yan_cast")
	check(b.actor.id == 32 and b.tactic == k and f.s.spent == army.spell(k).cost, "cast and pay once")


func crit_test():
	var b = f.fight
	for group in [6, 7]:
		b.start(army, group, 0)
		var yan = b.sides[0].filter(func(u): return u.id == 32).front()
		var v = b.sides[1][0]
		var hits := 0
		var missed := 0
		for i in 100:
			v.hp = v.max_hp
			b.queue = [{"unit": yan, "cmd": b.choice("hit", v)}]
			b.step()
			var blow = b.strikes[0]
			if blow.x == 0x3d:
				missed += 1
				check(v.hp == v.max_hp, "miss")
				continue
			hits += 1
			check(yan.crit == 5 and blow.x == 0x21 and b.message.contains("会心一击"), "Yan critical")
			check(
				(
					v.max_hp - v.hp == blow.y
					and range(32).any(func(n): return mini(v.max_hp, b.physical(yan, v, n, 5)) == blow.y)
				),
				"tier 5 damage"
			)
			if hits == 1:
				print("HIT ", group, " ", b.message)
				f.timer = 21. / 60.
				await shot("yan_critical" + str(group))
				if "--shots" in OS.get_cmdline_user_args():
					var fx = ui.battlefield.strike
					check(
						fx.visible and fx.region_rect.position == Vector2(fx.source(257, 0)),
						"critical impact"
					)
		check(hits > 0 and missed > 0, "hits and dodges")
		print("GROUP ", group, " critical hits ", hits, " misses ", missed)
		check(not b.forced_critical(33, 0) and not b.is_critical(0x20), "Wen Chou and enemy normal")
	b.start(army, 8, 0)
	check(not b.forced_critical(32, 0) and b.forced_critical(14, 1), "scripted duel")


func run():
	AudioServer.set_bus_mute(0, true)
	app = load("res://game/main.tscn").instantiate()
	app.get_node("Music").settings_path = ""
	root.add_child(app)
	app.set_process(false)
	ui = app.front
	c = ui.campaign
	f = ui.field
	# 导出包的 res:// 只读。与玩家进度及并行测试分开，检查开局图鉴确实落盘。
	f.records.folder = "user://baima_sailing_test"
	army = f.army
	f.fast_text = true
	f.encounters = false
	await process_frame
	ui.change(ui.Mode.FIELD)
	army.reset(true)
	check(
		not f.records.shared.dirty and not f.records.parse(f.records.collection_path(), true).is_empty(),
		"write and verify shared book"
	)
	army.rng.seed = 1224
	f.s.level = 8
	f.s.chapter = 2
	f.s.flags = {
		"chapter_one": ChapterOne.Step.COMPLETE,
		"chapter_two": Step.AUDIENCE,
		"chapter_two_view": "liu",
		"yan_joined": true
	}
	f.s.order = [1, 7, 32]
	for id in f.s.order:
		f.s.members[str(id)] = {"hp": army.maximum(id), "bag": []}
	f.update_walk()
	warp("00", 286, 72)
	await sail_path([[Vector2i.DOWN, 2], [Vector2i.RIGHT, 21], [Vector2i.DOWN, 11]], Vector2i(307, 86), true)
	check(not c.board_if_ready(Vector2.UP), "Baima has no return script")
	if not failures:
		f.s.flags.chapter_two = Step.FERRY
		f.s.flags.chapter_two_view = "guan"
		warp("00", 280, 91)
		await sail_path([[Vector2i.UP, 8], [Vector2i.RIGHT, 6], [Vector2i.UP, 10]], Vector2i(286, 72))
		check(f.s.flags.get("mengjin_crossed", false), "Mengjin flag")
	if not failures:
		f.s.flags.chapter_two = Step.AUDIENCE
		f.s.flags.chapter_two_view = "liu"
		warp("00", 306, 95)
		await spell_test()
		await crit_test()
	print("BAIMA ", checks, " checks, ", failures, " failures")
	app.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))
