extends SceneTree
## 验证掷骰牌：分布、数值、8 级封顶
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui.selected_weapon = &"firestaff"
	a.select_ui._on_pick("sir_oofie")
	for i in range(10): await process_frame

	var prog = a.get_node("Progression")
	var ws = a.get_node("WeaponSystem")
	var w = ws.get_child(0)

	print("初始：等级 %d  伤害 %.2f  弹体 %d  爆炸 %.2f  弹速 %.1f" % [
		int(w.get("level")), float(w.call("damage")), int(w.call("count")),
		float(w.call("blast_value")), float(w.call("speed_value"))])

	var white := 0; var blue := 0; var red := 0
	var no_up := 0; var with_up := 0
	var shown := 0
	for round_i in range(40):
		if int(w.get("level")) >= 8:
			break
		var picks: Array = prog.roll_choices(3)
		var wc: CardDef = null
		for c in picks:
			if c.kind == "weapon_up":
				wc = c
				break
		if wc == null:
			print("  第 %d 轮没有武器牌（池子：%s）" % [round_i,
				str(picks.map(func(x): return x.kind))])
			continue
		if shown < 6:
			print("  [%s] %s  ->  %s" % [wc.rarity, wc.title, wc.desc.replace("\n", " / ")])
			shown += 1
		if wc.roll_mult >= 3.0: red += 1
		elif wc.roll_mult >= 2.0: blue += 1
		else: white += 1
		if wc.roll_upgrade_id == &"": no_up += 1
		else: with_up += 1
		prog.take_card(wc)

	print("=== 分布（%d 次升级）===" % (white + blue + red))
	print("  白 1~2 倍 %d / 蓝 2~3 倍 %d / 红 3~4 倍 %d" % [white, blue, red])
	print("  有词条 %d / 无词条 %d" % [with_up, no_up])
	print("=== 最终 ===")
	print("  等级 %d/8  伤害 %.2f  弹体 %d  爆炸 %.2f  弹速 %.1f" % [
		int(w.get("level")), float(w.call("damage")), int(w.call("count")),
		float(w.call("blast_value")), float(w.call("speed_value"))])
	for u in w.def.upgrades:
		print("  %s %d/%d" % [u.title, int(w.call("upgrade_level", u.id)), u.max_level])
	quit()
