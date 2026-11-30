extends SceneTree
## 验证武器槽 4、书卷槽 4
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(10): await process_frame

	var ws = a.get_node("WeaponSystem")
	var prog = a.get_node("Progression")

	# --- 武器槽 ---
	print("=== 武器槽 ===")
	var ids := [&"firestaff", &"bow", &"katana", &"mines", &"aegis"]
	for id in ids:
		var def = prog.weapon_def(id)
		var ok: bool = ws.equip(def)
		print("  装 %-12s -> %s   当前 %d 把" % [id, "成功" if ok else "拒绝", ws.owned().size()])

	# --- 书卷槽 ---
	print("=== 书卷槽（模拟真实抽卡拿牌 30 轮）===")
	var stat_owned := {}
	for round_i in range(30):
		var picks: Array = prog.roll_choices(3)
		if picks.is_empty():
			print("  第 %d 轮池子空了" % round_i); break
		# 模拟玩家总选第一张
		var c = picks[0]
		prog.take_card(c)
		if c.kind == "stat":
			stat_owned[String(c.id)] = int(stat_owned.get(String(c.id), 0)) + 1
	print("  拿到 %d 本不同书卷：%s" % [stat_owned.size(), str(stat_owned.keys())])
	print("  tome_count() = %d / %d" % [int(prog.tome_count()), 4])
	print("  判定：%s" % ("槽位正确" if stat_owned.size() <= 4 else "!! 超过 4 本"))

	# 武器和书卷的 kind 分布
	print("=== 抽卡池构成 ===")
	var kinds := {}
	for c in prog._cards:
		kinds[c.kind] = int(kinds.get(c.kind, 0)) + 1
	print("  %s" % str(kinds))
	quit()
