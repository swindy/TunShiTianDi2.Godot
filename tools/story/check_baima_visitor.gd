extends "res://tools/check_chapter_two.gd"
## 非常规取胜、旧档、战前阵亡与连续施计。普通白马坡流程另见 check_baima。
const OUT := "res://build/fc2-run/baima_visitor/"
const LIN := preload("res://game/story/time_rift.gd").LIN
var shots := "--shots" in OS.get_cmdline_user_args()
var cases := 0
var frames := 0


func snap(label: String):
	if not shots:
		return
	f.queue_redraw()
	for i in 3:
		await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUT + label + ".png") == OK, "capture " + label)
	frames += 1


func setup_team(id: int):
	ui.change(ui.Mode.FIELD)
	army.reset(true)
	f.s.level = 10
	f.s.chapter = 2
	f.s.flags = {
		"chapter_one": ChapterOne.Step.COMPLETE,
		"chapter_two": Step.AUDIENCE,
		"chapter_two_view": "liu",
		"yan_joined": true,
		"recovery": 2,
		"baima_south": true,
		"done_6": true,
		"done_7": true
	}
	if id == 33:
		f.s.flags.yan_fallen = true
		f.s.flags.wen_joined = true
	c.roster.join(7)
	c.roster.join(id)
	for i in f.s.order:
		army.replenish(i)
	check(army.maximum(id) == (600 if id == 32 else 680), "fixed troops")
	check(army.maximum(id) == army.maximum(id, 99), "level independent")
	f.update_walk()
	warp("00", 304, 113)
	army.rng.seed = 13972


func enter():
	walk(Vector2i.DOWN)
	check(ui.mode == ui.Mode.ENCOUNTER and ui.wipe.group == 8, "first encounter")
	if failures:
		return
	ui.advance(66. / 60.)
	for tick in 600:
		if f.current.id == "battle_text":
			key(KEY_Z)
		elif f.current.id == "siege":
			ui.advance(1. / 60.)
		else:
			break
	check(f.current.id == "battle" and f.fight.sides[1][0].id == 14, "first foe")


func holdings() -> Dictionary:
	var result := {}
	var handoff: Array = f.s.flags.get("left_gear", {}).get("32", [])
	for rows in [f.s.armory, handoff] + f.s.order.map(func(id): return army.bag(id) + army.loadout(id)):
		for row in rows:
			result[row[0]] = result.get(row[0], 0) + row[1]
	return result


func prefallen(id: int):
	setup_team(id)
	army.set_troops(id, 0)
	f.update_walk()
	enter()
	if failures:
		return
	var b = f.fight
	check(b.sides[0].map(func(u): return u.id) == [1, 7], "guest absent at start")
	for i in 50:
		if f.current.id == "result":
			break
		if f.current.id == "battle":
			f.move_cursor(1 - f.current.pos)
			key(KEY_Z)
		elif f.current.id == "play":
			ui.advance(3.)
		else:
			check(false, "unexpected fallen branch " + str(f.current.id))
			return
	check(f.current.id == "result" and b.ended == "lose", "fallen guest does not trigger scripted retreat")
	key(KEY_Z)
	check(c.code == "16" and cell() == Vector2i(7, 6), "defeat returns to Jizhou")
	check(f.s.members.has(str(id)) and not army.standing(id) and army.standing(1), "guest retained")
	check(not f.s.flags.get("done_8", false), "retry enabled")
	record(10)
	army.replenish(id)
	warp("00", 304, 113)
	enter()
	check(b.sides[0].any(func(u): return u.id == id), "revived guest can retry")
	f.combat = false
	f.close()
	cases += 1


func challenge(id: int, variant: String):
	setup_team(id)
	var capture := variant == "full"
	f.fast = not capture
	f.chinese.select("hans" if id == 32 else "hant")
	army.stash(67, 2)
	army.stash(43)
	army.equip_set(id, true)
	check(67 in army.gear(id), "guest upgraded spear")
	for i in 3:
		army.give(army.bag(id), 98)
	for k in [84, 85, 86, 87, 88, 89, 90, 91, 93, 94]:
		army.give(army.bag(1), k)
	if variant == "low":
		army.set_troops(id, 1)
	if variant == "only":
		army.set_troops(1, 0)
		army.set_troops(7, 0)
	if variant == "order":
		f.s.order = [id, 7, 1]
		f.s.advisor = id
	if variant in ["down", "legacy_down"]:
		army.set_troops(id, 0)
	f.update_walk()
	var b = f.fight
	var before := [f.s.gold, f.s.xp]
	var items := holdings()
	if variant in ["legacy", "legacy_down"]:
		f.s.flags.done_8 = true
		record(11)
		if variant == "legacy":
			walk(Vector2i.DOWN)
	else:
		enter()
		if failures:
			return
		b.set_hp(b.sides[1][0], 0)
		b._check_defeat()
		f.settle()
		check(f.current.id == "result" and b.ended == "win", "real reward screen")
		check(f.s.gold > before[0] and f.s.xp > before[1], "first reward")
		before = [f.s.gold, f.s.xp]
		items = holdings()
		preload("res://tools/support/result_pages.gd").read_all(f, key, check)
	if failures:
		return
	var label := str(id) + "-"
	var spells := []
	if variant in ["down", "legacy_down"]:
		check(not f.combat and c.code == "00" and cell() == Vector2i(304, 113), "post-win field")
		check(f.s.order == [1, 7, id] and not army.standing(id), "no automatic removal or revival")
		check(
			f.s.flags.get("done_8", false) and f.s.flags.get("baima_guest_down_at_win", false), "remember win"
		)
		check("已击退" in c.goal(), "no misleading revival objective")
		record(11)
		walk(Vector2i.DOWN)
		check(not ui.busy() and cell() == Vector2i(304, 114), "can pass when guest already down")
		walk(Vector2i.DOWN)
		walk(Vector2i.UP)
		walk(Vector2i.UP)
		check(cell() == Vector2i(304, 113) and items == holdings(), "backtrack without replay")
		var donor := 7 if army.standing(7) else 1
		check("阵亡" in army.use_item(id, army.bag_index(id, 98), id, true), "no self revival")
		check(not army.standing(id) and holdings() == items, "failed use kept pill")
		army.transfer(army.bag(id), army.bag_index(id, 98), army.bag(donor))
		army.use_item(donor, army.bag_index(donor, 98), id, true)
		f.update_walk()
		check(army.standing(id) and army.member(id).hp == 400, "manual revival")
		items = holdings()
		record(11)
		walk(Vector2i.DOWN)
		check(not ui.busy() and cell() == Vector2i(304, 114), "cleared even after revival")
		check(items == holdings() and before == [f.s.gold, f.s.xp], "no second reward")
		check(not f.s.flags.get("yan_fallen" if id == 32 else "wen_fallen", false), "no scripted death")
		print("CLEARED ", id, " ", variant, " ", f.s.order, " ", cell())
		cases += 1
		return
	var allies := [army.member(1).hp, army.member(7).hp]
	check(f.combat and f.current.id == "battle_text" and b.sides[1][0].id == LIN, "second battle")
	check(b.sides[1].size() == 1 and b.actor.title == "神秘人", "visitor portrait")
	check(b.sides[1][0].battle_label == "神秘人", "visitor name")
	if capture:
		await snap(label + "0-arrival")
	key(KEY_Z)
	for i in 12:
		if f.current.id != "play":
			break
		check(b.actor.id == LIN and b.victim.id == id, "target")
		check(b.changes.keys() == [b.victim.slot] and b.changes[b.victim.slot] < 0, "single spell")
		check(b.cue == [49, 48, 50][i % 3], "cue")
		check(b.effect_id() in [[8, 9], [1, 2], [6]][i % 3], "water fire stone")
		spells.append(b.tactic)
		if capture:
			ui.advance(f.timer * .58)
			await snap(label + str(i + 1) + "-spell-" + str(b.tactic))
		else:
			key(KEY_X)
			key(KEY_Z)
			key(KEY_Z)
		ui.advance(3.)
	check(b.ended == "baima" and not army.standing(id), "death after spells")
	check(f.current.id == "battle_text" and not "一刀" in b.message, "alternate farewell")
	check(allies == [army.member(1).hp, army.member(7).hp], "no collateral damage")
	if capture:
		check(spells.slice(0, 3) == [6, 1, 13], "three effects")
		await snap(label + "9-exit")
	key(KEY_X)
	check(f.combat and f.current.id == "battle_text", "B keeps the farewell visible")
	key(KEY_Z)
	check([f.s.gold, f.s.xp] == before, "no second reward or penalty")
	check(f.s.order == [1, 7] or f.s.order == [7, 1], "retain Liu and Chen")
	check(not f.s.members.has(str(id)) and not army.active().is_empty(), "guest removed once")
	check(f.s.flags.get("yan_fallen" if id == 32 else "wen_fallen", false), "guest flag")
	check(f.s.flags.get("done_8", false) == (id == 33), "second encounter availability")
	check(not f.combat and c.code == "00" and cell() == Vector2i(319, 21), "retreat")
	check(items == holdings(), "all items conserved")
	record(12)
	check(items == holdings() and [f.s.gold, f.s.xp] == before, "durable guest transfer")
	print("VISITOR ", id, " ", variant, " ", spells, " ", f.s.order, " ", cell())
	cases += 1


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
	f.records.folder = "user://baima_visitor_tests"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	await process_frame
	for id in [32, 33]:
		prefallen(id)
		if failures:
			break
		for variant in ["full", "low", "legacy", "order", "only", "down", "legacy_down"]:
			await challenge(id, variant)
			if failures:
				break
		if failures:
			break
	print("BAIMA VISITOR ", checks, " checks, ", cases, " cases, ", frames, " shots, ", failures, " failures")
	app.queue_free()
	await process_frame
	quit(int(failures > 0))
