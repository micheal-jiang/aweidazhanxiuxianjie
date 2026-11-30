extends SceneTree
## 头部特写：用头发 mesh 的 AABB 定位，不靠玩家坐标猜
func _init():
	_run()
func _run():
	var a: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(90):
		await process_frame

	var hair: MeshInstance3D = null
	for c in a.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi != null and String(mi.name) == "头发":
			hair = mi
			break
	if hair == null:
		push_error("找不到头发 mesh"); quit(); return

	var box: AABB = hair.global_transform * hair.get_aabb()
	var center := box.get_center()
	var top := Vector3(center.x, box.position.y + box.size.y, center.z)
	print("头发 AABB 中心 %s  顶部 %s  尺寸 %s" % [center, top, box.size])

	var cam := Camera3D.new()
	cam.fov = 38.0
	a.add_child(cam)
	cam.current = true

	var r := maxf(box.size.x, box.size.z) * 0.5 + 0.45
	var shots := {
		"back": Vector3(0.0, 0.0, -r),
		"front": Vector3(0.0, 0.0, r),
		"side": Vector3(r, 0.0, 0.0),
	}
	for k in shots:
		var off: Vector3 = shots[k]
		cam.global_position = top + off + Vector3(0, -0.05, 0)
		cam.look_at(top + Vector3(0, -0.18, 0))
		for i in range(8): await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://tools/_head_%s.png" % k)
		print("[截图] _head_%s.png" % k)
	quit()
