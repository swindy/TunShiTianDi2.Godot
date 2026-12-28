extends "res://tools/battle/check_battle_tactics.gd"
## 一套模拟器输入，经过实际菜单、战斗队列、绘制和 Godot 图像纹理。
const Probe = preload("res://tools/battle/check_combat_probes.gd")
const Army = preload("res://game/state/army.gd")
var visual_count := 0
var saved := 0
var observed := {}
var every := false


func initialize_battle():
	b.active = false
	setup(58)
	ui.rush = false
	ui.fast = false
	ui.stopping_rush = false
	army.state.order = [8, 2, 3, 87, 11]
	army.state.advisor = 0
	army.state.tp = 250
	for id in army.state.order:
		army.state.members[str(id)] = {"hp": 7200, "bag": [], "wear": []}
	b.start(army, 58, 7)
	army.state.advisor = 8
	for u in b.sides[0]:
		u.max_hp = 7968
	b.sides[1][4].max_hp = 220
	b.sides[1][4].hp = 220
	b.jp_orders = true


func capture_frame(label: String, tick: int):
	if output.is_empty():
		return
	var file := output.path_join(label + "-" + str(tick + 1) + ".png")
	check(root.get_texture().get_image().save_png(file) == OK, "save " + file)
	saved += 1


func display(tick: int):
	ui.timer = (b.playback.ticks - tick) / 60.
	ui.clock = (tick + 1) / 60.
	ui.queue_redraw()
	await RenderingServer.frame_post_draw
	visual_count += 1
	check(
		ui.playback_tick() == tick,
		(
			"timer "
			+ str(
				[
					tick,
					ui.playback_tick(),
					b.playback.ticks,
					ui.timer,
					ui.clock,
					ui.current.id,
					ui.fast,
					ui.on_front_line
				]
			)
		)
	)


func frames(v: Array):
	initialize_battle()
	var side: int = v[0]
	var form: int = v[2]
	var caster: Dictionary = b.sides[side][0]
	b.buffs[side].form = v[1]
	var cmd: Dictionary = b.choice("spell", caster, 21 + form)
	cmd.prepaid = true
	b.queue = [{"unit": caster, "cmd": cmd}]
	check(ui.play_action() and b.playback.ticks == v[3], "start formation %s" % [v.slice(0, 4)])
	var events: Array = v[4]
	var at := 0
	var raw: Array = observed["veil-enemy" if side else "veil"].shown
	var step := 0
	for t in range(v[3]):
		if at + 1 < events.size() and events[at + 1][0] <= t + 1:
			at += 1
		if step + 1 < raw.size() and raw[step + 1][0] <= t:
			step += 1
		if (
			not every
			and (
				t
				not in [
					0, 15, 16, 22, 23, 24, 72, 73, 74, 77, 80, 81, 82, 87, 110, 150, 222, 301, 325, v[3] - 1
				]
			)
		):
			continue
		await display(t)
		var pos: Array = events[at][1]
		for i in 5:
			var n := 5 * side + i
			var heel: Vector2 = stage.units[n].position + Vector2(84, 54)
			var raw_x: int = pos[i] if side == 0 else 240 - pos[i]
			var expected: float = (raw_x - 23) * 3 + 256 + 24
			var span := clampf(720. * root.size.x / root.size.y, 768., 1280.)
			if span < 1280.:
				# FC 按 OAM 左上角记位置，窄屏用原画宽度折算脚点并预留手标。
				var weight := smoothstep(0., 200., 1280. - span)
				var fc := 640. + (raw_x + 8 - 128) * span / 256.
				expected = (
					roundi(lerpf(expected, fc, weight)) - roundi(weight * clampf(60. - span / 16., 4., 12.))
				)
			if side:
				expected = 1280 - expected
			var target := Vector2(expected, 165 + 84 * i if span >= 1280. else stage.row_y(i) + 48)
			var shadow: Vector2 = (
				stage.contacts[n].position + stage.contacts[n].size * .5 - Vector2(7.5, -1.5)
			)
			check(heel == target and shadow == heel, "heel %s" % [[side, form, n, t, heel, target, shadow]])
			var flag: bool = form != 8 or bool(raw[step][1] & (1 << n))
			check(
				stage.units[n].visible == flag and stage.contacts[n].visible == flag,
				"display %s" % [[side, form, i, t, flag]]
			)
		if t == 110 or (form == 8 and t in [87, 150, 222, 301]):
			capture_frame("form" + str(form) + ("-enemy" if side else ""), t)


func revealing(label: String):
	initialize_battle()
	var v: Dictionary = observed[label]
	for side in 2:
		b.buffs[side] = {"form": v.forms[side], "until": v.until[side]}
		for k in v.initial[side][0]:
			b.buffs[side][k] = true
		for u in b.sides[side]:
			u.hp = v.hp[u.slot + side * 5]
	b.inputs = v.rng.duplicate()
	b.active = true
	if v.kind != "expire":
		var actor: Dictionary = b.sides[v.caster / 5][v.caster % 5]
		actor.sp = 100
		var target: Dictionary = b.sides[v.target / 5][v.target % 5]
		if v.item:
			army.give(army.bag(actor.id), v.item)
		var cmd: Dictionary = b.choice("item" if v.item else "spell", target, v.item if v.item else v.spell)
		cmd.prepaid = true
		b.queue = [{"unit": actor, "cmd": cmd}]
	check(ui.play_action() and absi(b.playback.ticks - v.ticks) <= 1, "veil start " + label)
	var segment := 0
	for t in range(mini(v.ticks, b.playback.ticks)):
		if segment + 1 < v.shown.size() and v.shown[segment + 1][0] <= t:
			segment += 1
		if (
			not every
			and (
				t
				not in [
					0,
					11,
					12,
					16,
					23,
					25,
					57,
					73,
					87,
					110,
					150,
					170,
					222,
					243,
					301,
					325,
					357,
					423,
					525,
					531,
					v.ticks - 1
				]
			)
			and v.shown[segment][0] != t
		):
			continue
		await display(t)
		for n in 10:
			var show: bool = bool(v.shown[segment][1] & (1 << n))
			check(
				stage.units[n].visible == show and stage.contacts[n].visible == show,
				"%s frame %d slot %d" % [label, t, n]
			)
		if t in [23, 87, 110, 150, 222, 301, 325, 423, 531]:
			capture_frame(label, t)
	if v.kind == "expire":
		check(not b.step() and b.round_no == 2, "expiry counts once " + label)
	if label == "veil":
		ui.battle_root()
		await draw()
		check(not stage.units[0].visible, "menu keeps actor hidden")
		ui.current.pos = 3
		ui.accept()
		ui.current.pos = 1
		await draw()
		check(
			ui.current.id == "target" and not stage.units[1].visible and not stage.contacts[1].visible,
			"inspect keeps veil"
		)
		var enemy: Dictionary = b.sides[1][0]
		var receiver: Dictionary = b.sides[0][1]
		enemy.sp = 60
		enemy.iq = 255
		receiver.iq = 1
		b.inputs = [[16, 0], [16, 7]]
		b.queue = [{"unit": enemy, "cmd": b.choice("spell", receiver, 1)}]
		ui.pages.clear()
		ui.go("play", "", [], Callable())
		check(ui.play_action() and b.spell_success, "hit within veil")
		await display(b.playback.effect_begin + 10)
		check(
			(
				not stage.units[1].visible
				and not stage.contacts[1].visible
				and stage.fire.visible
				and stage.fire.flames[1].visible
			),
			"hit doesn't show unit"
		)
		capture_frame("veil-hit", b.playback.effect_begin + 10)


func choose_items():
	for k in [0x3f, 0x54, 0x58, 0x59, 0x5b, 0x5e, 0x5f, 0x60, 0x61, 0x62, 0x66, 0x67, 0x68, 0x69]:
		initialize_battle()
		if k == 0x62:
			b.set_hp(b.sides[0][2], 0)
		ui.battle_root()
		var owner: Dictionary = ui.chosen
		check(army.give(army.bag(owner.id), k), "give %d" % k)
		ui.current.pos = 4
		ui.accept()
		check(ui.current.id == "consume", "bag %d" % k)
		ui.accept()
		if k in [0x54, 0x58, 0x59, 0x5b, 0x62]:
			check(ui.current.id == "target", "pick %d" % k)
			var expected: int = 1 if k in [0x58, 0x5b] else 0
			check(ui.current.extra.units.all(func(u): return u.side == expected), "valid side " + str(k))
			if k == 0x62:
				check(
					ui.current.pos == 0 and ui.current.extra.units.size() == 5,
					"revive starts on first living slot"
				)
				ui.move_cursor(1)
				ui.move_cursor(1)
				check(not b.fielded(ui.current.extra.units[ui.current.pos]), "select fallen ally")
			ui.accept()
		check(
			ui.current.id == "action" and b.plans.has(owner.slot) and b.plans[owner.slot].k == k,
			"item plan %d" % k
		)
		check(army.bag(owner.id).size() == 1, "no use before battle")


# 逐槽检查同一帧的可见性和原版纹理。命中名单来自日版兵力差，含策返与落空。
func picture_effect(fx: int, age: int, v: Dictionary):
	var label: String = v.name
	check(
		stage.fire.visible == (fx in [1, 2]) and stage.tactics.visible == (fx >= 3), "active effect " + label
	)
	if not fx:
		return
	var targets := []
	if Probe.group_command(v):
		for n in 10:
			if fx == 5:
				if n / 5 == v.caster / 5 and v.hp[n] > 0:
					targets.append(n)
			elif v.hp[n] > v.expected_hp[n]:
				targets.append(n)
	else:
		targets.append(b.victim.side * 5 + b.victim.slot)
	var sprites: Array = stage.fire.flames if fx <= 2 else stage.tactics.sprites
	check(not targets.is_empty() and sprites.size() == 10, "effect targets " + label)
	for n in 10:
		check(sprites[n].visible == targets.has(n), "affected slots " + str([label, age, n, targets]))
		if not targets.has(n):
			continue
		if fx <= 2:
			var img: int = (10 if fx == 2 else 0) + (age + 1) / 5
			check(sprites[n].texture == stage.fire.frames[img], "original fire " + str([label, age, n, img]))
		else:
			var clip: Dictionary = stage.tactics.clips[fx]
			var frame: int = (age + 1) / int(clip.step)
			check(
				sprites[n].texture == clip.frames[n / 5][frame],
				"original effect " + str([label, age, n, fx, frame])
			)


func appearance(label: String):
	initialize_battle()
	var v: Dictionary = observed[label]
	var u: Dictionary = b.sides[0][0]
	for side in 2:
		for unit in b.sides[side]:
			var n: int = unit.side * 5 + unit.slot
			unit.iq = v.iq[n]
			unit.strength = v.strength[n]
			unit.hp = v.hp[n]
			unit.max_hp = v.maximum[n]
			if not side:
				army.set_troops(unit.id, unit.hp)
	b.inputs = v.rng.duplicate()
	b.active = true
	check(army.give(army.bag(u.id), v.item), "adding " + label)
	b.queue = [{"unit": u, "cmd": b.choice("item", b.sides[v.target / 5][v.target % 5], v.item)}]
	check(ui.play_action(), "action " + label)
	var at: int = b.playback.ticks
	check(b.queue.is_empty(), "single action " + label)
	var fx: int = b.effect_id()
	var first: int = b.playback.effect_begin
	var last: int = b.playback.effect_end
	var points := [15, 72, 97, 150, 170, 210, 222, 243, 301, b.playback.change_at + 5]
	if first >= 0:
		points.append_array([first - 1, first, first + 3, first + 4, last - 1, last])
	points.sort()
	var shown := {}
	for tick in points:
		if tick < 0 or tick >= at or shown.has(tick):
			continue
		shown[tick] = true
		await display(tick)
		var visible: bool = first >= 0 and tick >= first and tick < last
		picture_effect(fx if visible else 0, tick - first, v)
		if tick in [150, 170, 210, 222, 243, 301, b.playback.change_at + 5]:
			capture_frame(label, tick)
	if label == "crossbow":
		check(first == -1 and fx == 0, "crossbow without fire")
	check(b.inputs.is_empty() and b.errors.is_empty(), "all rolls " + label)
	check((b.sides[0] + b.sides[1]).map(func(x): return x.hp) == v.expected_hp, "displayed results " + label)
	check(absi(at - Probe.presentation(v).ticks) <= 5, "duration " + label)


func physical_attack(label: String):
	initialize_battle()
	var v: Dictionary = observed[label]
	army.state.level = v.level
	b.terrain = v.terrain
	for side in 2:
		b.buffs[side] = {"form": v.forms[side], "until": v.until[side], "gate": v.gate[side]}
		for u in b.sides[side]:
			var n: int = u.slot + 5 * side
			u.hp = v.hp[n]
			u.ac = v.ac[n]
			u.strength = v.strength[n]
			u.iq = v.iq[n]
			u.max_hp = v.maximum[n]
			if side == 0:
				army.set_troops(u.id, u.hp)
	var actor: Dictionary = b.sides[v.caster / 5][v.caster % 5]
	var target: Dictionary = b.sides[v.target / 5][v.target % 5]
	actor.ap = v.ap
	if actor.side == 0:
		actor.weaponId = v.weapon
	b.inputs = v.rng.duplicate()
	b.active = true
	if v.item:
		army.give(army.bag(actor.id), v.item)
	b.queue = [{"unit": actor, "cmd": b.choice(v.kind, target, v.item)}]
	var sfx = host.sfx
	for part in 2:
		if b.queue.is_empty():
			break
		sfx.stop_all()
		var start: int = sfx._turn
		check(ui.play_action(), "start attack " + label)
		var ticks: int = b.playback.ticks
		var cues := 0
		var visible := 0
		var check_ticks := [0, 15, 64, 75, 87, 110, 150, 170, 210, 222, 243, 301, ticks - 1]
		for event in b.playback.swings:
			check_ticks.append_array([event[0] + 2, event[1], event[1] + 1, event[2] - 1, event[2]])
		for time in ticks:
			if time:
				ui.advance(1. / 60.)
			while cues < b.playback.sounds.size() and b.playback.sounds[cues][0] <= time:
				var slot: int = (start + cues) % sfx.VOICES
				check(
					sfx.players[slot].stream == sfx.clip(b.playback.sounds[cues][1]),
					"clip in mixer " + str([label, time, cues])
				)
				cues += 1
			check(
				sfx._turn == (start + cues) % sfx.VOICES, "sound scheduled once " + str([label, time, cues])
			)
			if not every and not time in check_ticks:
				continue
			ui.queue_redraw()
			await RenderingServer.frame_post_draw
			visual_count += 1
			var damage := 0
			var hit := false
			var fx = stage.strike
			for i in b.playback.swings.size():
				var e: Array = b.playback.swings[i]
				if time >= e[1] and time < e[1] + 14:
					hit = true
				if time < e[2]:
					damage += b.strikes[i].y
			check(fx.pending_loss == damage, "pending " + str([label, time, fx.pending_loss, damage]))
			check(fx.visible == hit, "impact " + str([label, time, hit]))
			if label == "blow-renew":
				while visible + 1 < v.shown.size() and v.shown[visible + 1][0] <= time:
					visible += 1
				check(
					(
						stage.units[6].visible == bool(v.shown[visible][1] & 64)
						and stage.contacts[6].visible == stage.units[6].visible
					),
					"physical reveal " + str(time)
				)
			if time in [87, 110, 150, 210, 222, 301] and not part:
				capture_frame(label, time)
		check(cues == b.playback.sounds.size(), "all attack sounds " + label)
		check(ui.playback_tick() == ticks - 1, "last tick " + label)
	check(b.queue.is_empty() and b.inputs.is_empty() and b.errors.is_empty(), "strike end " + label)
	check((b.sides[0] + b.sides[1]).map(func(x): return x.hp) == v.expected_hp, "physical hp " + label)


func validate_fire():
	var verify = preload("res://tools/support/effect_reference.gd")
	var atlas: PackedByteArray = verify.fire(stage.fire)
	check(verify.sha(atlas) == verify.FIRE, "all original fire poses")
	for frame in 26:
		var image: Image = verify.pose(
			stage.fire.frames[frame], stage.fire.moves[frame], stage.fire.flips[frame] != 0
		)
		var ok := true
		for y in 64:
			for x in 64:
				var solid: bool = (
					x >= 24
					and x < 40
					and y >= 16
					and y < 48
					and atlas[frame * 512 + (y - 16) * 16 + x - 24] != 0
				)
				if (image.get_pixel(x, y).a > 0.) != solid:
					ok = false
		check(ok, "original flame silhouette " + str(frame))


func run():
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
		if arg == "--every":
			every = true
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	var cases: Dictionary = Army.integers(
		JSON.parse_string(FileAccess.get_file_as_string("res://tools/fixtures/combat-scenes.json"))
	)
	for v in cases.cases:
		observed[v.name] = v
	var d: Dictionary = Army.integers(
		JSON.parse_string(FileAccess.get_file_as_string("res://tools/fixtures/formations.json"))
	)
	host = load("res://game/main.tscn").instantiate()
	host.get_node("Music").settings_path = ""
	root.add_child(host)
	host.set_process(false)
	# 自动演出只接收用例指定的输入，屏蔽外部按键跳过消息。
	host.set_process_input(false)
	host.front.xuzhou()
	host.front.change(host.front.Mode.FIELD)
	ui = host.front.field
	stage = host.front.battlefield
	ui.fight = Probe.ProbeBattle.new()
	b = ui.fight
	b.jp_orders = true
	army = Probe.ProbeArmy.new()
	army.db = ui.army.db
	army.state = ui.army.state
	ui.army = army
	army.rng.seed = 612
	choose_items()
	for v in d.real:
		await frames(v)
	# 同阵型不可重复布（379c242），旧的重复刷静寂阵样本 veil-renew / veil-short 已移除。
	for key in [
		"veil",
		"unveil",
		"veil-expire",
		"veil-expireboth",
		"veil-expireenemy",
		"veil-expirefour",
		"veil-expirecombo",
		"veil-shortfoe",
		"veil-shortother",
		"veil-shortenemy",
		"manual6",
		"manual6-short",
		"manual6-renew",
		"manual6-existing",
		"unveil-short",
		"skill48-veil"
	]:
		await revealing(key)
	for key in [
		"crit", "crit-double", "crit-closed", "blow-foekill", "blow-dispel", "blow-renew", "blow-double"
	]:
		await physical_attack(key)
	for key in ["fire", "stone", "water", "crossbow", "manual7-rest", "elixir", "revive", "revive-live"]:
		await appearance(key)
	validate_fire()
	print(
		"JP VISUAL checks=",
		checks,
		" failures=",
		errors,
		" sampled_frames=",
		visual_count,
		" captures=",
		saved
	)
	host.queue_free()
	await process_frame
	await process_frame
	quit(int(errors > 0))
