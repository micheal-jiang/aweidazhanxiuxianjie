extends SceneTree
## 验证元素染色：把五种元素的弹体并排摆出来渲染一张。
## 跑法（不带 --headless）：godot --path . --script tools/shot_elements.gd

func _init() -> void:
	_run()


func _run() -> void:
	var arena: Node = load("res://scenes/levels/天宫.tscn").instantiate()
	root.add_child(arena)
	await process_frame
	arena.select_ui._on_pick("sir_oofie")
	for i in range(20):
		await process_frame

	var pl: Node3D = arena.get_node("Player")
	var vfx: Node3D = arena.get_node("VFX")
	var fwd: Vector3 = -pl.camera.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = pl.camera.global_basis.x

	var names: Array = ["火", "冰", "雷", "毒", "中性"]
	for e in range(5):
		var p: Vector3 = pl.global_position + fwd * 4.0 + right * (float(e) - 2.0) * 1.6
		p.y = float(pl.ground_height_at(p.x, p.z)) + 1.2
		vfx.orb_spawn(e, p, 0.55, fwd)
	# 爆炸也各来一发
	for e in range(5):
		var p2: Vector3 = pl.global_position + fwd * 8.0 + right * (float(e) - 2.0) * 1.8
		p2.y = float(pl.ground_height_at(p2.x, p2.z)) + 0.3
		vfx.burst_impact(e, p2, 1.6)

	for i in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://tools/_shot_elements.png")
	print("[截图] tools/_shot_elements.png  顺序：%s" % " / ".join(names))
	quit()
