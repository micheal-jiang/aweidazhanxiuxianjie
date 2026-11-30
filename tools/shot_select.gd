extends SceneTree
## 截选角界面：验证银币余额、未解锁卡面、可购买状态。
## godot --path . --script tools/shot_select.gd

func _init() -> void:
	_run()

func _run() -> void:
	var arena: Node = load("res://scenes/levels/天宫.tscn").instantiate()
	root.add_child(arena)
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://tools/_shot_select.png")
	print("[截图] tools/_shot_select.png")
	quit()
