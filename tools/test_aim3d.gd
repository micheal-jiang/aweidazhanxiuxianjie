extends SceneTree
## 验证投射物是否按 3D 方向发射（y 分量非 0）
func _init():
	_run()
func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui.selected_weapon = &"firestaff"
	a.select_ui._on_pick("sir_oofie")
	for i in range(60): await process_frame

	var ws: Node = a.get_node("WeaponSystem")
	var w = ws.get_child(0)
	var pl: Node3D = a.get_node("Player")
	var ctx = w.get("ctx")

	# 找最近敌人，对比瞄准点和发射点的高度
	var origin: Vector3 = pl.global_position + Vector3(0, 1.0, 0)
	var t: int = int(ctx.nearest(origin, 25.0))
	if t < 0:
		print("附近没敌人"); quit(); return
	var aim: Vector3 = ctx.aim_pos(t)
	var dir: Vector3 = w.call("dir_to", t, origin)
	var flat: Vector3 = w.call("dir_flat_to", t, origin)
	print("发射点 y = %.3f" % origin.y)
	print("瞄准点 y = %.3f  （高差 %.3f）" % [aim.y, aim.y - origin.y])
	print("dir_to      = %s   y 分量 %.4f" % [dir, dir.y])
	print("dir_flat_to = %s   y 分量 %.4f" % [flat, flat.y])
	print("判定：%s" % ("3D 瞄准生效" if absf(dir.y) > 0.0001 else "!! 还是水平发射"))

	# 直接看武器打出的弹的实际 dir
	for i in range(30): await process_frame
	var shots: Array = w.get("_shots")
	if shots.size() > 0:
		var d: Vector3 = shots[0]["dir"]
		print("实际弹道 dir = %s  y=%.4f" % [d, d.y])
	quit()
