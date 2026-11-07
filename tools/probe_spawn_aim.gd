extends SceneTree
## 探针：① 刷怪不再在旧位置闪一帧　② 弹道瞄准头部而不是腹部
##
## 跑法：
##   godot --headless --path . --script tools/probe_spawn_aim.gd

var _scene: Node = null
var _mgr: Node = null
var _weapon: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _b: int = -1


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_weapon = _scene.get_node("WeaponSystem")
		_player = _scene.get_node("Player")
		_mgr.move_speed = 0.0
		_mgr.contact_damage = 0.0
		_weapon.auto_fire = false
		_scene.get_node("SpawnDirector").set_physics_process(false)
		return false

	_t += delta

	if _stage == 0 and _t > 0.6:
		_stage = 1
		print("\n===== ① 刷怪位置同步 =====")
		# A 刷在 (10, ?, 10)，杀掉后立刻把 B 刷到 (-10, ?, -10)
		var a: int = int(_mgr.spawn(Vector3(10.0, 0.0, 10.0), 100.0))
		var pa: Vector3 = _mgr._nodes[a].position
		print("A 槽位 %d 刷在 (10,10)，节点位置 = (%.2f, %.2f, %.2f)" % [a, pa.x, pa.y, pa.z])
		_mgr.kill(a)
		var b: int = int(_mgr.spawn(Vector3(-10.0, 0.0, -10.0), 100.0))
		_b = b
		var pb: Vector3 = _mgr._nodes[b].position
		var vis: bool = _mgr._nodes[b].visible
		print("B 复用槽位 %d 刷到 (-10,-10)，**同一帧**节点位置 = (%.2f, %.2f, %.2f)  可见=%s" % [
			b, pb.x, pb.y, pb.z, str(vis)])
		if absf(pb.x - (-10.0)) > 0.01 or absf(pb.z - (-10.0)) > 0.01:
			print("  ✗ 节点还停在 A 的位置 —— 会在旧地方闪一帧")
		else:
			print("  ✓ 位置已经同步到新刷点")

		var g: float = float(_mgr._ground_y(-10.0, -10.0))
		var py: float = float(_mgr._py[b])
		print("B 的 _py - 地面 = %.2f（应为 -0.14 = 0.76 - 0.90 现形起点，在地面之下）" % (py - g))
		if absf((py - g) - (-0.14)) > 0.02:
			print("  ✗ 起始高度不对，刷出来那一帧会先出现在地面上再掉下去")
		else:
			print("  ✓ 直接现形起点，不会高度跳变")

	elif _stage == 1 and _t > 1.2:
		_stage = 2
		var p: Vector3 = _player.global_position
		_b = int(_mgr.spawn(p + Vector3(0.0, 0.0, -7.0), 100.0))

	elif _stage == 2 and _t > 1.8:
		_stage = 3
		print("\n===== ② 弹道瞄准高度 =====")
		var cam: Camera3D = _player.camera
		var cam_dir: Vector3 = -cam.global_basis.z
		var muzzle: Vector3 = _weapon._muzzle_position(cam_dir)
		var head: Vector3 = _mgr.aim_position(_b)
		var body: Vector3 = _mgr.position_of(_b)
		var d_head: Vector3 = (head - muzzle).normalized()
		var d_body: Vector3 = (body - muzzle).normalized()
		print("玩家 %s" % str(_player.global_position))
		print("出招点 y=%.2f   腰(y=%.2f)   头(y=%.2f)" % [muzzle.y, body.y, head.y])
		print("朝腰部飞：dir.y = %+.4f（负数 = 往地下扎）" % d_body.y)
		print("朝头部飞：dir.y = %+.4f（应为正，略微上扬）" % d_head.y)
		if d_head.y <= 0.0:
			print("  ✗ 朝头部飞仍然是向下的")
		elif d_body.y > 0.0:
			print("  ✗ 朝腰部飞居然是向上的，说明出招点比腰部还低，数据反了")
		else:
			print("  ✓ 改动生效：以前往地下扎，现在抬头打头部")
		return true
	return false
