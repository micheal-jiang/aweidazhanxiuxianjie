extends SceneTree
func _init():
	_run()
func _run():
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(90): await process_frame

	var lan = a.get_node("Landscape")
	var mi_all: Array = lan.find_children("*", "MeshInstance3D", true, false)
	var no_col: Array = []
	for mi in mi_all:
		if mi.find_child("*_Col", false, false) == null:
			no_col.append(mi.name)
	print("MeshInstance3D 总数 %d" % mi_all.size())
	print("仍然没有碰撞的 %d 个：%s" % [no_col.size(), str(no_col.slice(0, 6))])

	var bodies: Array = lan.find_children("*", "StaticBody3D", true, false)
	print("StaticBody3D 总数 %d" % bodies.size())
	var f := 0.0
	for i in range(120):
		await process_frame
		f += Engine.get_frames_per_second()
	print("FPS 平均 %.1f" % (f / 120.0))
	quit()
