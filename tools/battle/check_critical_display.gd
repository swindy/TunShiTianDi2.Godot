extends "res://tools/check_system.gd"


## 日版 Rev 1 $9DD2–$9E03。用同一武将核对行军、图鉴和战中「部将」，覆盖装备与阵法的组合。
func check_rate(id: int, stats: Dictionary, expected: String, label: String):
	var seed_before = party.rng.state
	var actual: String = field.paint.critical_text(id, stats)
	check(actual == expected, label + " " + actual + " expected " + expected)
	check(party.rng.state == seed_before, label + " RNG untouched")


func equip_spear(weapon: int):
	var i: int = party.state.armory.find_custom(func(row): return row[0] == weapon)
	if i < 0:
		party.stash(weapon)
		i = party.state.armory.size() - 1
	check(i >= 0, "spear in storage")
	party.equip(3, party.loadout(3).size() + i)
	check(party.worn(3, 0) == weapon, "equip spear")


func check_menus(rate: String, tag: String):
	field.open_commands()
	field.dispatch(0)
	choose(party.state.order.find(3))
	check(field.current.id == "officer", "field details")
	check_rate(3, party.stats(3), rate, "field " + tag)
	await snap(tag + "_field")
	field.close()
	ui.home()
	field.open_enemy_book()
	field.current.pos = field.current.rows.find("张飞")
	var page = field.current
	check_rate(3, page.extra.units[page.pos], rate, "book " + tag)
	field.queue_redraw()
	await snap(tag + "_book")
	key(KEY_Z)
	check(field.current.id == "enemy_detail", "book details")
	check_rate(3, field.current.extra.units[field.current.pos], rate, "details " + tag)
	await snap(tag + "_detail")
	field.close()
	ui.resume_game()


func check_equipment():
	party.stash(0x42)
	party.stash(party.RED_HARE)
	field.open_commands()
	choose(2)
	choose(party.state.order.find(3))
	var before: Dictionary = field.paint.equipment_stats(3, party.loadout(3))
	check(
		field.current.id == "equip" and field.paint.critical_percent(before.critical) == "6.25%",
		"equipment rate"
	)
	var saved: Dictionary = party.state.duplicate(true)
	var seed_before = party.rng.state
	choose(2)
	var pick: int = field.current.rows.find("会心枪")
	check(pick >= 0 and field.current.id == "wear", "spear offered")
	field.current.pos = pick
	field.queue_redraw()
	var trial: Dictionary = field.paint.equipment_stats(3, party.replacement(before.gear, 0, 0x42))
	check(field.paint.critical_percent(trial.critical) == "12.50%", "preview uses candidate weapon")
	await snap("equip_spear")
	check(party.state == saved and party.rng.state == seed_before, "preview leaves state intact")
	choose(pick)
	var current: Dictionary = field.paint.equipment_stats(3, party.loadout(3))
	check(current == trial, "actual spear matches preview")
	var normal: Dictionary = field.paint.equipment_stats(3, party.replacement(current.gear, 0, 0))
	check(normal.critical == before.critical, "unequip restores ordinary chance")
	party.state.form = 7
	field.pixel = true
	choose(6)
	field.current.pos = field.current.rows.find("赤兔马")
	field.queue_redraw()
	var horse: Dictionary = field.paint.equipment_stats(3, party.replacement(current.gear, 4, party.RED_HARE))
	check(
		horse.speed == 140 and field.paint.critical_percent(horse.critical) == "14.06%",
		"speed preview, spear and formation share multiplier"
	)
	check(
		field.paint.equipment_stats(3, party.replacement(current.gear, 0, 0)).critical == current.critical,
		"formation remains on unequip"
	)
	await snap("equip_pixel")
	field.close()
	field.pixel = false
	party.state.form = 0


func run():
	shots = DisplayServer.get_name() != "headless" and "--shots" in OS.get_cmdline_user_args()
	out_folder = "res://build/crit_display/"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			out_folder = arg.trim_prefix("--output=")
	if shots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_folder))
	AudioServer.set_bus_mute(0, true)
	load_game()
	await process_frame
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	party.reset()
	party.state.level = 30
	party.state.tp = 150
	party.state.advisor = 1
	ui.campaign.roster.join(7)
	ui.campaign.roster.join(11)
	party.rest()
	field.pixel = false
	for speed in [0, 7, 8, 70, 95, 120, 160, 255]:
		for weapon in [0x41, 0x42]:
			for form in [0, 7]:
				var passing := 0
				for roll in 256:
					var r: int = roll >> 1 if weapon == 0x42 or form == 7 else roll
					if (speed >> 3) >= r:
						passing += 1
				check(field.Battle.critical_rolls(speed, weapon, form) == passing, "original threshold")
	equip_spear(0x41)
	await check_menus("6.25%", "normal")
	await check_equipment()
	await check_menus("12.50%", "spear")
	var b = field.fight
	for w in [0x42, 0x41]:
		if w == 0x41:
			equip_spear(w)
		field.pixel = w == 0x41
		field.begin_combat(6)
		for i in 10:
			if field.current.id != "battle_text":
				break
			key(KEY_Z)
		# 本作自定义：出阵按行军队列顺序，军师刘备不后移。直接按武将号查战位。
		var slot: int = b.sides[0].find_custom(func(u): return u.id == 3)
		check(slot == 2 and b.sides[0][0].id == 1, "Zhang Fei keeps his queue slot beside the adviser")
		var z = b.sides[0][slot]
		var enemy = b.sides[1][0]
		# 直接依据日版门槛计算期望值，独立于界面的格式化方法和攻击代码。
		var initial_rate: float = ((int(enemy.speed) >> 3) + 1) * 100. / 256.
		var enemy_rate := ("%.2f" % (initial_rate * 2.)).trim_suffix(".00") + "%"
		check_rate(
			enemy.id, enemy, ("%.2f" % initial_rate).trim_suffix(".00") + "%", "enemy before formation"
		)
		check_rate(3, z, "12.50%" if w == 0x42 else "6.25%", "before formation")
		b.near_water = true
		check(b.eligible(28), "formation usable")
		b.magic(b.sides[0][0], {}, 28)
		check(b.buffs[0].form == 7 and party.state.form == 7, "formation applied")
		check_rate(3, field.EnemyBook.collection(party)[2], "12.50%", "book under current formation")
		field.combat_command(3)
		choose(slot)
		check(
			field.current.id == "inspect" and field.current.extra.units[field.current.pos].id == 3,
			"inspect Zhang Fei"
		)
		check_rate(3, z, "12.50%", "formation")
		check_rate(enemy.id, enemy, enemy_rate, "opposing side")
		await snap("both" if w == 0x42 else "formation")
		for stage in range(1, 6):
			z.crit = stage
			check_rate(3, z, ["", "50%", "25%", "12.50%", "12.50%", "100%"][stage], "chain")
		z.crit = 0
		if w == 0x42:
			b.magic(b.sides[0][0], {}, 21)
			check_rate(3, z, "12.50%", "formation removed, spear remains")
		else:
			b.set_hp(b.sides[0][4], 0)
			check_rate(3, z, "12.50%", "four survivors keep formation")
			b.set_hp(b.sides[0][3], 0)
			check_rate(3, z, "6.25%", "broken formation")
		field.close()
		field.combat = false
		check_rate(
			3,
			field.EnemyBook.collection(party)[2],
			"12.50%" if w == 0x42 else "6.25%",
			"book after formation"
		)
		party.rest()
	equip_spear(0x42)
	ui.campaign.roster.join(32)
	ui.campaign.roster.join(33)
	check_rate(32, party.stats(32), "100%", "Yan forced")
	check_rate(33, party.stats(33), "3.52%", "Wen ordinary")
	ui.campaign.roster.leave([3])
	var former = field.EnemyBook.collection(party)[2]
	check_rate(3, former, "12.50%", "former member equipped spear")
	print("CRITICAL DISPLAY ", checks, " checks, ", failed, " failures")
	app.queue_free()
	await process_frame
	quit(int(failed > 0))
