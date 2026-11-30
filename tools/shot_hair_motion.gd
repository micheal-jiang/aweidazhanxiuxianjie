extends SceneTree
## 隔 40 帧拍两张，对比头发有没有被风吹动
func _init():
	_run()
func _run():
	var a: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	var cam := Camera3D.new()
	cam.fov = 40.0
	a.add_child(cam)
	cam.current = true
	var pl: Node3D = a.get_node("Player")
	for i in range(40):
		await process_frame
	var base: Vector3 = pl.global_position
	cam.global_position = base + Vector3(1.3, 1.25, 2.0)
	cam.look_at(base + Vector3(0.0, 1.05, 0.0))

	for shot in range(2):
		for i in range(40):
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://tools/_hair_%d.png" % shot)
		print("[截图] _hair_%d.png" % shot)
	quit()
