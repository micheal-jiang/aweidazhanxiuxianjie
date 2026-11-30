extends SceneTree
## 验证多发在时间上依次射出
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui.selected_weapon = &"firestaff"
	a.select_ui._on_pick("sir_oofie")
	for i in range(30): await process_frame

	var ws = a.get_node("WeaponSystem")
	var w = ws.get_child(0)
	var events = a.get_node("CombatEvents")

	# 手动把「聚」点到 3 点 → 弹体 1 + 1.5*? 这里直接 apply 多次
	var by_id := {}
	for u in w.def.upgrades: by_id[String(u.id)] = u
	for n in range(6):
		w.call("apply_roll", by_id["fire_ju"], 1.0)   # 每次 +0.5 弹体 → 6 次 = +3
	print("弹体数 = %d" % int(w.call("count")))

	# 记录每发的帧号
	var frames := [0]
	events.weapon_fired.connect(func(_id, _pos, _dir): frames[0] += 1)
	var shots: Array = []
	var f := [0]
	events.weapon_fired.connect(func(_id, _pos, _dir): shots.append(f[0]))
	for i in range(150):
		f[0] += 1
		await physics_frame

	print("150 帧内共发射 %d 次" % shots.size())
	var diffs: Array = []
	for i in range(1, shots.size()):
		diffs.append(shots[i] - shots[i - 1])
	print("相邻两发的间隔（帧）= %s" % str(diffs.slice(0, 18)))
	print("冷却 0.5s = 30 帧；射击窗口 50%% = 15 帧；4 发均分 → 每 3.75 帧一发")
	quit()
