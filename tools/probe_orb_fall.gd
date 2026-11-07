extends SceneTree
## 探针：火球随地形起伏时，上坡立即跟随、下坡缓慢下坠（恒定速度，不是重力加速）
##
## 跑法：
##   godot --headless --path . --script tools/probe_orb_fall.gd

var _scene: Node = null
var _mgr: Node = null
var _weapon: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _fails: Array[String] = []
var _y_set: float = 0.0
var _t_set: float = 0.0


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
	var fall: float = float(_weapon.ORB_FALL_SPEED)

	if _stage == 0 and _t > 0.6:
		_stage = 1
		print("\n===== 火球坠地手感 =====")
		print("下坠速度上限 %.1f m/s（恒定，非重力加速）  半径 %.2f" % [fall, radius])
		var p: Vector3 = _player.global_position
		_mgr.spawn(p + Vector3(0.0, 0.0, -18.0), 900.0)

	elif _stage == 1 and _t > 1.2:
		_stage = 2
		_weapon._fire()
		if _weapon._orb_active.is_empty():
			_fails.append("没开火，后面测不了")
			return true

	elif _stage == 2 and _t > 1.30:
		_stage = 3
		# 把火球强行抬到地面之上 6m，看它是一帧掉回去还是慢慢坠
		var o: Dictionary = _weapon._orb_active[0]
		var pos: Vector3 = o["pos"]
		var g: float = float(_mgr._ground_y(pos.x, pos.z))
		pos.y = g + radius + 6.0
		o["pos"] = pos
		_y_set = pos.y
		_t_set = _t
		print("\n① 强行抬到离地 6.00m，观察下坠")

	elif _stage == 3:
		_stage = 4
		var o: Dictionary = _weapon._orb_active[0]
		var pos: Vector3 = o["pos"]
		var dt: float = _t - _t_set
		var drop: float = _y_set - pos.y
		var expect: float = fall * dt
		print("   1 帧后（%.3fs）下坠了 %.3f m（按 %.0f m/s 应为 %.3f m）" % [dt, drop, fall, expect])
		if drop > expect * 2.5 + 0.05:
			_fails.append("下坠 %.3f m 远超上限 %.3f m —— 直接瞬移贴地了" % [drop, expect])
		elif drop < expect * 0.5:
			_fails.append("下坠 %.3f m 明显小于 %.3f m —— 没在坠" % [drop, expect])
		else:
			print("   ✓ 是恒定速度下坠，没有瞬移")

		# 接着把火球按到地面以下 2m，看它是不是立刻弹回地面
		var pos2: Vector3 = o["pos"]
		var g2: float = float(_mgr._ground_y(pos2.x, pos2.z))
		pos2.y = g2 - 2.0
		o["pos"] = pos2
		_y_set = g2
		print("\n② 强行埋到地面以下 2.00m，观察是否立即跟随地形抬升")

	elif _stage == 4:
		_stage = 5
		var o: Dictionary = _weapon._orb_active[0]
		var pos: Vector3 = o["pos"]
		var g: float = float(_mgr._ground_y(pos.x, pos.z))
		var expect: float = g + radius
		print("   1 帧后球心 = %.3f，贴地应为 %.3f（差 %.3f）" % [pos.y, expect, pos.y - expect])
		if absf(pos.y - expect) > 0.02:
			_fails.append("没立即跟上地形，还埋在地里 %.3f m" % (expect - pos.y))
		else:
			print("   ✓ 立即跟随抬升，不会穿进山体")
		_report()
		return true
	return false


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
