extends SceneTree
## 量实际发射频率
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui.selected_weapon = &"firestaff"
	a.select_ui._on_pick("sir_oofie")
	for i in range(60): await process_frame

	var w = a.get_node("WeaponSystem").get_child(0)
	var events = a.get_node("CombatEvents")
	var shots: Array = []
	var f := [0]
	events.weapon_fired.connect(func(_id, _pos, _dir): shots.append(f[0]))
	for i in range(480):
		f[0] += 1
		await physics_frame
	print("冷却 %.2f 秒，引擎实测 %.3f 秒" % [float(w.call("cooldown")), float(w.call("cooldown"))])
	print("480 帧（8 秒）内发射 %d 次" % shots.size())
	if shots.size() >= 2:
		var gap: int = shots[1] - shots[0]
		print("相邻两发间隔 = %d 帧 = %.2f 秒" % [gap, float(gap) / 60.0])
	if shots.size() >= 3:
		print("前几发的帧号 = %s" % str(shots.slice(0, 5)))
	quit()
