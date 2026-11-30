extends SceneTree
## 同一角度对比：模拟关 / 模拟开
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
			hair = mi; break
	var box: AABB = hair.global_transform * hair.get_aabb()
	var top := Vector3(box.get_center().x, box.position.y + box.size.y, box.get_center().z)
	var r := maxf(box.size.x, box.size.z) * 0.5 + 0.45

	var cam := Camera3D.new()
	cam.fov = 38.0
	a.add_child(cam)
	cam.current = true
	cam.global_position = top + Vector3(0, -0.05, -r)
	cam.look_at(top + Vector3(0, -0.18, 0))

	var sk: Skeleton3D = a.find_child("Skeleton3D", true, false)
	var sim: Node = sk.get_node_or_null("HairCloth")

	for state in [["off", 0.0], ["on", 1.0]]:
		sim.set("influence", state[1])
		for i in range(20): await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://tools/_cmp_%s.png" % state[0])
		print("[截图] _cmp_%s.png (influence=%s)" % [state[0], state[1]])
	quit()
