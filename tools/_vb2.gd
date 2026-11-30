extends SceneTree
func _init():
	_run()
func _run():
	var a: Node = load("res://scenes/levels/沙漠.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(60): await process_frame

	var bm = a.get_node("BossManager")
	var pl: Node3D = a.get_node("Player")
	# 用固定 delta 手动推进 12 秒
	for i in range(120):
		bm._process(0.1)
		await process_frame
	var alive: Array = bm.alive()
	print("12 秒后 Boss 数 = %d" % alive.size())
	if alive.is_empty(): quit(); return

	var b = alive[0]
	print("  Boss 位置 %s  高 %.1f 米（玩家脚下 %.1f）" % [
		str(b.global_position.round()),
		b.global_position.y - float(pl.ground_height_at(b.global_position.x, b.global_position.z)),
		float(pl.ground_height_at(pl.global_position.x, pl.global_position.z))])
	print("  血量 %.0f  碰撞层 %d" % [b.hp, b.collision_layer])
	var t = b.get("_telegraph")
	print("  预警圈 = %s" % ("有" if t != null else "无"))

	# 再推 8 秒看技能是否触发
	for i in range(80):
		b._physics_process(0.1)
		b._process(0.1)
		if t != null: t._process(0.1)
		await process_frame
	print("  8 秒后 技能计时 _skill_t = %.1f" % float(b.get("_skill_t")))
	print("  预警圈 visible = %s" % str(t.visible if t else "无"))
	quit()
