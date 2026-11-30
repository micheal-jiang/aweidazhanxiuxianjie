extends SceneTree
## 验证词条加成是否作用在武器实例上
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui.selected_weapon = &"firestaff"
	a.select_ui._on_pick("sir_oofie")
	for i in range(10): await process_frame

	var w = a.get_node("WeaponSystem").get_child(0)
	var d: WeaponDef = w.get("def")
	print("=== 词条表 ===")
	for u in d.upgrades:
		print("  %s(%s) %s %s %.2f 上限%d" % [u.title, u.id, u.field, u.op, u.value, u.max_level])

	print("=== 初始数值 ===")
	print("  等级 %d  伤害 %.2f  爆炸 %.2f  弹体 %d  弹速 %.2f" % [
		int(w.get("level")), float(w.call("damage")), float(w.call("blast_value")),
		int(w.call("count")), float(w.call("speed_value"))])

	var by_id := {}
	for u in d.upgrades:
		by_id[String(u.id)] = u

	print("=== 加词条 ===")
	for n in range(3):
		var ok: bool = w.call("apply_upgrade", by_id["fire_ju"])
		print("  聚 第%d次 -> %s  弹体=%d  等级=%d" % [n + 1, "成功" if ok else "满级拒绝",
			int(w.call("count")), int(w.get("level"))])
	for n in range(2):
		w.call("apply_upgrade", by_id["fire_liao"])
	for n in range(3):
		w.call("apply_upgrade", by_id["fire_ran"])
	for n in range(2):
		w.call("apply_upgrade", by_id["fire_xun"])

	print("=== 加成后 ===")
	print("  等级 %d / %d" % [int(w.get("level")), d.max_level])
	print("  伤害 %.2f（10 + 2.5×3 = 17.5）" % float(w.call("damage")))
	print("  爆炸 %.2f（2.0 × 1.16^2 = %.2f）" % [float(w.call("blast_value")), 2.0 * pow(1.16, 2)])
	print("  弹体 %d（1 + 3 = 4）" % int(w.call("count")))
	print("  弹速 %.2f（16 × 1.20^2 = %.2f）" % [float(w.call("speed_value")), 16.0 * pow(1.20, 2)])

	# 满级拒绝
	print("=== 满级检查 ===")
	for n in range(3):
		var ok: bool = w.call("apply_upgrade", by_id["fire_ju"])
		if not ok:
			print("  聚 已满级，第 %d 次被拒绝" % (n + 1)); break
	quit()
