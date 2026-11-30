extends SceneTree
## 近距离拍女人模型，看头发
func _init():
	_run()
func _run():
	var a: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(90):
		await process_frame

	var pl: Node3D = a.get_node("Player")
	# 玩家自带的相机每帧被 player.gd 重置，另开一台独立相机
	var cam := Camera3D.new()
	cam.fov = 45.0
	a.add_child(cam)
	cam.current = true

	# 正面：角色正前方 2.5 米，平视胸口
	var base: Vector3 = pl.global_position
	cam.global_position = base + Vector3(1.6, 1.15, 2.4)
	cam.look_at(base + Vector3(0.0, 0.95, 0.0))
	for i in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://tools/_woman_front.png")
	print("[截图] 正面特写已存")

	# 背面：身后 2.6 米（Godot 的 -Z 是前方）
	cam.global_position = base + Vector3(1.6, 1.15, -2.4)
	cam.look_at(base + Vector3(0.0, 0.95, 0.0))
	for i in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://tools/_woman_back.png")
	print("[截图] 背面特写已存")
	quit()
