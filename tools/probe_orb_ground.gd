extends SceneTree
## 探针：火球贴地飞行 + 超过射程自动消失
##
## 跑法：
##   godot --headless --path . --script tools/probe_orb_ground.gd

var _scene: Node = null
var _mgr: Node = null
var _weapon: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _tgt: int = -1
var _samples: Array[String] = []
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_weapon = _scene.get_node("WeaponSystem")
		_prog = _scene.get_node("Progression")
		_player = _scene.get_node("Player")
		_mgr.move_speed = 0.0
		_mgr.contact_damage = 0.0
		_weapon.auto_fire = false
		_prog.crit_rate = 0.0
		_prog.crit_mult = 1.0
		_prog.exp_to_next = 1e9
		_scene.get_node("SpawnDirector").set_physics_process(false)
		_prog.take_perk("fireball")
		return false

	_t += delta
	var radius: float = float(_prog.fireball_radius)

	if _stage == 0 and _t > 0.6:
		_stage = 1
		print("\n===== 火球贴地飞行 =====")
		print("半径 %.2f  速度 %.0f m/s  射程 %.0f m" % [
			radius, float(_prog.fireball_speed), float(_prog.fireball_range)])
		var p: Vector3 = _player.global_position
		_tgt = int(_mgr.spawn(p + Vector3(0.0, 0.0, -18.0), 900.0))

	# 靶子 18m，飞 1.1s，中途采样高度
	elif _stage == 1 and _t > 1.2:
		_stage = 2
		_weapon._fire()
		print("已开火，弹道数 = %d" % _weapon._orb_active.size())

	elif _stage == 2 and _t > 1.35:
		_stage = 3
		_sample(radius, "起飞 0.15s")

	elif _stage == 3 and _t > 1.6:
		_stage = 4
		_sample(radius, "飞行 0.40s")

	elif _stage == 4 and _t > 1.9:
		_stage = 5
		_sample(radius, "飞行 0.70s")

	elif _stage == 5 and _t > 3.2:
		_stage = 6
		# 靶子已经吃到火球消失了。再打一发，然后立刻清场，看它飞满 22m 会不会自己回收
		_mgr.kill(_tgt)
		var p: Vector3 = _player.global_position
		_tgt = int(_mgr.spawn(p + Vector3(0.0, 0.0, -18.0), 900.0))

	elif _stage == 6 and _t > 3.8:
		_stage = 7
		_weapon._fire()
		print("\n===== 超过射程自动消失 =====")
		print("开火后立刻清场，火球应飞满 %.0fm 自行回收" % float(_prog.fireball_range))
		_clear_all()
		print("清场后在场弹道数 = %d" % _weapon._orb_active.size())

	elif _stage == 7 and _t > 4.9:
		_stage = 8
		# 22m / 16m/s = 1.38s，4.9-3.8 = 1.1s 还没到，先看还在不在
		print("飞行 1.10s（未到射程）弹道数 = %d  %s" % [
			_weapon._orb_active.size(), "（应仍 >0）" if _weapon._orb_active.size() > 0 else "✗ 提前消失了"])
		if _weapon._orb_active.is_empty():
			_fails.append("火球在到达射程之前就消失了")

	elif _stage == 8 and _t > 5.6:
		_stage = 9
		print("飞行 1.80s（已超射程 1.38s）弹道数 = %d  %s" % [
			_weapon._orb_active.size(), "✓ 已回收" if _weapon._orb_active.is_empty() else "✗ 还在飞"])
		if not _weapon._orb_active.is_empty():
			_fails.append("火球飞过射程没有消失")
		_report()
		return true
	return false


func _sample(radius: float, tag: String) -> void:
	if _weapon._orb_active.is_empty():
		print("  %s：弹道已结束（提前命中）" % tag)
		return
	var o: Dictionary = _weapon._orb_active[0]
	var pos: Vector3 = o["pos"]
	var g: float = float(_mgr._ground_y(pos.x, pos.z))
	var h: float = pos.y - g
	print("  %s：球心离地 %.3f m（应 = 半径 %.3f）" % [tag, h, radius])
	if absf(h - radius) > 0.02:
		_fails.append("%s 时球心离地 %.3f ≠ 半径 %.3f，没有贴地" % [tag, h, radius])


func _clear_all() -> void:
	for i in _mgr._active.duplicate():
		_mgr.kill(int(i))


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
