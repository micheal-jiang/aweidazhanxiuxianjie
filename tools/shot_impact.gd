extends SceneTree
## 截图：验证「击杀碎片 + 集中线」这两层视觉效果。
## 跑法（**不能加 --headless**，headless 下没有渲染）：
##   godot --path . --script tools/shot_impact.gd
## 产物：tools/_shot_impact.png

func _init() -> void:
	_run()


func _run() -> void:
	var arena: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(arena)
	await process_frame
	# 走真实点击路径：它负责隐藏选角界面再放出 picked 信号
	arena.select_ui._on_pick("sir_oofie")
	for i in range(20):
		await process_frame

	var mgr: Node3D = arena.get_node("EnemyManager")
	var p: Vector3 = arena.get_node("Player").global_position
	var fwd: Vector3 = -arena.get_node("Player").camera.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()

	# 正前方撒一排，模拟"刚从怪堆里炸开"
	for i in range(9):
		var off: Vector3 = fwd * (5.0 + float(i) * 1.2) + arena.get_node("Player").camera.global_basis.x * (float(i) - 4.0) * 0.7
		var pos := p + off
		pos.y = float(arena.get_node("Player").ground_height_at(pos.x, pos.z)) + 0.4
		mgr.spawn_elite(pos, 80.0)

	for i in range(40):
		await process_frame

	var g: Node3D = arena.get_node("VFX")
	var mid: Vector3 = p + fwd * 7.0

	# 第一张：常规战斗，什么都不触发
	for i in range(2):
		await process_frame
	await RenderingServer.frame_post_draw
	_save("res://tools/_shot_plain.png")

	# 第二张：精英碎片 + 集中线
	for k in range(5):
		g.death_burst(mid + Vector3(float(k) * 0.9 - 1.8, 0.2, float(k) * 0.4), true)
	arena.impact.flash(1.0, 5.0)
	for i in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	_save("res://tools/_shot_impact.png")
	quit()


func _save(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		push_error("[截图] 取不到画面: %s" % path)
		return
	img.save_png(path)
	print("[截图] %s  %dx%d" % [path, img.get_width(), img.get_height()])
