extends SceneTree
## 冒烟 2：走真实开火路径（auto_fire），验证 命中 -> 状态 -> 犁地痕迹 全链路。
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script tools/smoke_weapon.gd

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _weapon: Node = null
var _scar: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _hp0: float = 0.0


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_weapon = _scene.get_node("WeaponSystem")
		_scar = _scene.get_node("TerrainScar")
		_mgr.contact_damage = 0.0
		_weapon.auto_fire = true
		# 关掉刷怪器，靶子自己摆
		_scene.get_node("SpawnDirector").set_physics_process(false)
		return false

	_t += delta

	if _stage == 0 and _t > 0.6:
		_stage = 1
		var player: Node3D = _scene.get_node("Player")
		var cam: Camera3D = player.camera
		var origin: Vector3 = cam.global_position
		var dir: Vector3 = -cam.global_basis.z
		var right: Vector3 = cam.global_basis.x.normalized()
		# 沿视线 7~12m 摆一排靶子，保证在射程内、且吃得到穿透
		for k in range(6):
			var p: Vector3 = origin + dir * (7.0 + float(k) * 1.2) + right * (float(k) - 2.5) * 0.35
			var idx: int = _mgr.spawn(p, 400.0)
			if k == 0:
				_hp0 = _mgr._hp[idx]
		print("\n===== 开火冒烟 =====")
		print("靶子 6 只，射程 %.0f m，穿透上限 %d" % [float(_weapon.max_range), int(_weapon._penetration())])
		return false

	if _stage == 1 and _t > 3.2:
		_stage = 2
		var alive: int = 0
		var marked: int = 0
		var burning: int = 0
		var slowed: int = 0
		var lost: float = 0.0
		var mark_slot: int = int(_dmg._slot(&"mark"))
		var burn_slot: int = int(_dmg._slot(&"burn"))
		var slow_slot: int = int(_dmg._slot(&"slow"))
		for i in _mgr._active:
			alive += 1
			lost += 400.0 - float(_mgr._hp[i])
			if _mgr.status_stacks(i, mark_slot) > 0:
				marked += 1
			if _mgr.status_stacks(i, burn_slot) > 0:
				burning += 1
			if _mgr.status_stacks(i, slow_slot) > 0:
				slowed += 1
		var scars: int = 0
		for c in _scar.get_children():
			if (c as Node3D).visible:
				scars += 1
		print("存活 %d 只（初始 6）" % alive)
		print("总掉血 %.0f" % lost)
		print("带剑印 %d 只 / 带燃烧 %d 只 / 带减速 %d 只" % [marked, burning, slowed])
		print("地表痕迹（可见）%d / %d 条" % [scars, _scar.get_child_count()])
		print("===== 结束 =====")
		return true
	return false
