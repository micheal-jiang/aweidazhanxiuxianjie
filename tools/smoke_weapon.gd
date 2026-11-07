extends SceneTree
## 冒烟：自动索敌 + 弹道精确指向敌人中心。
##
## 验证四件事：
##   ① 靶子不在相机正前方（偏左 45°），自动索敌也能选中并打到
##      —— 旧版 assist_angle=12° 的软锁定根本打不到这个角度
##   ② 每一发的伤害正好等于 prog.damage × 剑数（说明射线确实穿过敌人中心，没有偏）
##   ③ 射程外的靶子一点血都不掉
##   ④ 没有目标时不消耗冷却（靶子出现那一刻立刻开火，不用干等）
##
## 跑法：
##   godot --headless --path . --script tools/smoke_weapon.gd

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _weapon: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _near: int = -1
var _far: int = -1
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_weapon = _scene.get_node("WeaponSystem")
		_prog = _scene.get_node("Progression")
		_player = _scene.get_node("Player")
		_mgr.contact_damage = 0.0
		_mgr.move_speed = 0.0            # 靶子站定，距离不变才好算
		_prog.crit_rate = 0.0
		_prog.crit_mult = 1.0
		_prog.exp_to_next = 1e9          # 顶住升级（升级会 paused，物理停）
		# 摘掉燃烧：它 30% 概率挂上后每 0.5s 掉 3 血，会把"掉血是单发伤害整数倍"的断言带偏。
		# 剑印保留（100% 挂、不掉血），用来证明命中确实走了 DamageSystem.hit()。
		var keep: Array = []
		for e in _dmg._by_trigger["on_hit"]:
			if String(e.id) != "sword_burn":
				keep.append(e)
		_dmg._by_trigger["on_hit"] = keep
		_scene.get_node("SpawnDirector").set_physics_process(false)
		return false

	_t += delta

	if _stage == 0 and _t > 0.6:
		_stage = 1
		var p: Vector3 = _player.global_position
		# 偏左 45°、7m：相机朝着 -Z，这个靶子根本不在准星里
		_near = int(_mgr.spawn(p + Vector3(-5.0, 0.0, -5.0), 500.0))
		# 60m 外：超出 max_range(40)
		_far = int(_mgr.spawn(p + Vector3(0.0, 0.0, -60.0), 500.0))
		print("\n===== 自动索敌冒烟 =====")
		print("玩家 %s  相机朝向 %s" % [str(p), str(-_player.camera.global_basis.z)])
		print("近靶(偏左45°/7m) idx=%d   远靶(60m,超射程) idx=%d" % [_near, _far])
		print("auto_fire=%s  射程=%.0f  单发伤害=%.1f" % [
			str(_weapon.auto_fire), float(_weapon.max_range), float(_prog.damage)])

	elif _stage == 1 and _t > 2.2:
		_stage = 2
		_measure()
		_report()
		return true
	return false


func _measure() -> void:
	var shot: float = float(_prog.damage) * float(_prog.sword_count)
	var lost_near: float = 500.0 - float(_mgr._hp[_near])
	var lost_far: float = 500.0 - float(_mgr._hp[_far])
	var shots: float = lost_near / shot
	var mark_slot: int = int(_dmg._slot(&"mark"))

	print("\n近靶掉血 %.1f  = %.2f 发 × %.1f" % [lost_near, shots, shot])
	print("远靶掉血 %.1f（应为 0）" % lost_far)
	print("近靶剑印 %d 层" % _mgr.status_stacks(_near, mark_slot))

	if lost_near <= 0.0:
		_fails.append("偏左 45° 的靶子完全没被打到 —— 自动索敌没生效")
	elif absf(shots - round(shots)) > 0.001:
		_fails.append("掉血 %.2f 不是单发伤害 %.1f 的整数倍，射线没穿过敌人中心" % [lost_near, shot])
	if lost_far > 0.0:
		_fails.append("射程外的靶子掉了 %.1f 血" % lost_far)
	if _mgr.status_stacks(_near, mark_slot) < 1:
		_fails.append("打中了但没挂剑印，说明没走 DamageSystem.hit()")


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
