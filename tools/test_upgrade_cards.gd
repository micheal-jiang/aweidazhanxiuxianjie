extends SceneTree
## 验证词条卡：进池子、能抽到、能生效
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

	# 池子里的词条卡
	var up_cards := []
	for c in prog._cards:
		if c.kind == "weapon_up" and c.weapon_id == &"firestaff":
			up_cards.append("%s(%s)" % [c.title, c.upgrade_id])
	print("火球杖的词条卡：%s" % str(up_cards))
	var all_up := 0
	for c in prog._cards:
		if c.kind == "weapon_up": all_up += 1
	print("全池 weapon_up 卡数 = %d（只有火球杖配了词条，应为 4）" % all_up)

	# 抽 20 次，看能抽到什么类型
	var got := {}
	for round_i in range(20):
		var picks: Array = prog.roll_choices(3)
		if picks.is_empty(): break
		var c = picks[0]
		prog.take_card(c)
		var k: String = c.kind
		if c.kind == "weapon_up":
			k = "up:" + String(c.upgrade_id)
		got[k] = int(got.get(k, 0)) + 1
	print("20 轮抽到的类型分布：%s" % str(got))

	print("火球杖最终：等级 %d  弹体 %d  伤害 %.1f  爆炸 %.2f  弹速 %.1f  槽位 %d/%d 书卷 %d/%d" % [
		int(w.get("level")), int(w.call("count")), float(w.call("damage")),
		float(w.call("blast_value")), float(w.call("speed_value")),
		ws.owned().size(), 4, int(prog.tome_count()), 4])
	quit()
