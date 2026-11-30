extends SceneTree
## 让角色跑起来，从侧面拍头发甩动，同时记录骨架位移做数值验证
func _init():
	_run()

func _run() -> void:
	var a: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(60):
		await process_frame

	var pl: Node3D = a.get_node("Player")
	var sk: Skeleton3D = a.find_child("Skeleton3D", true, false)
	var tip: int = sk.find_bone("spline_13.x")
	var head: int = sk.find_bone("head.x")

	# 独立相机，每帧跟随角色左侧
	var cam := Camera3D.new()
	cam.fov = 42.0
	a.add_child(cam)
	cam.current = true

	var follow := func() -> void:
		var p: Vector3 = pl.global_position
		cam.global_position = p + Vector3(3.2, 1.3, 0.0)
		cam.look_at(p + Vector3(0.0, 1.15, 0.0))

	# 静止基线
	follow.call()
	for i in range(10):
		await process_frame
	var rest_off: Vector3 = sk.get_bone_global_pose(tip).origin - sk.get_bone_global_pose(head).origin

	# 跑起来
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var max_off := 0.0
	var shots := 0
	for i in range(150):
		await process_frame
		follow.call()
		var off: Vector3 = sk.get_bone_global_pose(tip).origin - sk.get_bone_global_pose(head).origin
		max_off = maxf(max_off, rest_off.distance_to(off))
		if i in [40, 90, 140]:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://tools/_run_%d.png" % shots)
			print("[截图] _run_%d.png（第 %d 帧）" % [shots, i])
			shots += 1
	Input.action_release("move_forward")
	Input.action_release("sprint")

	print("静止时 头发末节相对头部 = %.4f 米" % rest_off.length())
	print("跑动中 相对头部最大偏移差 = %.4f 米" % max_off)
	print("判定：%s" % ("头发被甩起来了" if max_off > 0.02 else "头发几乎没动"))
	quit()
