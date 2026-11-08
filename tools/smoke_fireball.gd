extends SceneTree
## 冒烟：火球（武器替换）
##
## 验证六件事：
##   ① 拿卡前是飞剑：开火瞬间就掉血，伤害 = damage × 剑数
##   ② 拿卡后火球生效：fireball_level > 0，且开火瞬间**不掉血**（球还在飞）
##   ③ 火球飞到后掉血，伤害 = damage × fireball_damage_mult
##   ④ 范围伤害：并排的敌人被一颗球全部命中
##   ⑤ 预判有效：敌人在移动，火球仍然打得到（不预判必空）
##   ⑥ Lv5 的体积/爆炸/伤害曲线，以及 22m 射程外打不到
##
## ⚠️ 敌人刷出来有 0.4s 现形期，期间 is_valid() 为 false，射线和球体查询都打不到。
##    每一组靶子必须等满 0.5s 再开火。
##
## 跑法：
##   godot --headless --path . --script tools/smoke_fireball.gd

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _weapon: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _fails: Array[String] = []

var _a: int = -1             # 测试 A 靶子
var _b: int = -1             # 测试 B 靶子
var _grp: Array = []         # 测试 C 并排靶子
var _d: int = -1             # 测试 D 移动靶
var _far: int = -1           # 测试 F 超射程靶
var _vfx: Node3D = null
var _vfx_cursor0: int = 0

const HP: float = 900.0


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_weapon = _scene.get_node("WeaponSystem")
		_prog = _scene.get_node("Progression")
		_player = _scene.get_node("Player")
		_vfx = _scene.get_node("VFX")
		_vfx_cursor0 = int(_vfx._burst_cursor)
		_mgr.contact_damage = 0.0
		_mgr.move_speed = 0.0            # 前几组靶子站定，距离可控
		# 关掉所有 on_hit / on_kill 效果：燃烧和剑印会持续掉血，没法精确断言伤害
		_dmg._by_trigger["on_hit"] = []
		_dmg._by_trigger["on_kill"] = []
		_dmg._by_trigger["on_status_full"] = []
		_weapon.auto_fire = false        # 手动控制开火时机
		_prog.crit_rate = 0.0
		_prog.crit_mult = 1.0
		_prog.exp_to_next = 1e9          # 顶住升级（升级会 paused）
		_scene.get_node("SpawnDirector").set_physics_process(false)
		var comfort := root.get_node_or_null("MotionComfort")
		if comfort != null:
			comfort.hitstop_scale = 0.0  # 关掉顿帧，否则时间轴不好掐
		return false

	_t += delta

	# ---- ① 飞剑基准 ----
	if _stage == 0 and _t > 0.6:
		_stage = 1
		print("\n===== 火球冒烟 =====")
		print("拿卡前 fireball_level=%d  radius=%.2f  blast=%.2f  dmg×%.2f" % [
			int(_prog.fireball_level), float(_prog.fireball_radius),
			float(_prog.fireball_blast), float(_prog.fireball_damage_mult)])
		if int(_prog.fireball_level) != 0:
			_fails.append("没拿卡 fireball_level 就不是 0")
		var p: Vector3 = _player.global_position
		_a = int(_mgr.spawn(p + Vector3(0.0, 0.0, -7.0), HP))
		print("靶子 %d 已刷出，等 0.6s 现形" % _a)

	elif _stage == 1 and _t > 1.2:
		_stage = 2
		_weapon._fire()
		var lost: float = HP - float(_mgr._hp[_a])
		var want: float = float(_prog.damage) * float(_prog.sword_count)
		print("① 飞剑：开火瞬间掉血 %.1f（应 %.1f，瞬时结算）" % [lost, want])
		if absf(lost - want) > 0.01:
			_fails.append("飞剑基准伤害 %.1f ≠ %.1f" % [lost, want])

	# ---- ② 拿卡 ----
	elif _stage == 2 and _t > 1.5:
		_stage = 3
		_prog.take_perk("fireball")
		_prog.crit_rate = 0.0        # recalc 会把暴击率重置回 5%
		_prog.crit_mult = 1.0
		print("\n拿卡后 fireball_level=%d  radius=%.2f  blast=%.2f  dmg×%.2f  speed=%.0f  range=%.0f" % [
			int(_prog.fireball_level), float(_prog.fireball_radius),
			float(_prog.fireball_blast), float(_prog.fireball_damage_mult),
			float(_prog.fireball_speed), float(_prog.fireball_range)])
		if int(_prog.fireball_level) != 1:
			_fails.append("take_perk 后 fireball_level = %d，不是 1" % int(_prog.fireball_level))
		_clear_all()
		var p: Vector3 = _player.global_position
		_b = int(_mgr.spawn(p + Vector3(0.0, 0.0, -7.0), HP))

	# ---- ③ 火球开火：瞬间不掉血 ----
	elif _stage == 3 and _t > 2.1:
		_stage = 4
		_weapon._fire()
		var lost_now: float = HP - float(_mgr._hp[_b])
		print("② 火球：开火瞬间掉血 %.1f（应 0，球还在飞）" % lost_now)
		if lost_now > 0.001:
			_fails.append("火球开火瞬间就掉血了，说明还是走瞬时射线")

	elif _stage == 4 and _t > 3.3:
		_stage = 5
		var lost: float = HP - float(_mgr._hp[_b])
		var base: float = float(_prog.damage)
		var want: float = base * float(_prog.fireball_damage_mult)
		print("③ 火球飞到后掉血 %.1f（应 %.1f = %.1f × %.2f）" % [
			lost, want, base, float(_prog.fireball_damage_mult)])
		if absf(lost - want) > 0.01:
			_fails.append("火球伤害 %.1f ≠ %.1f" % [lost, want])

		# ---- ④ 范围伤害 ----
		_clear_all()
		var p: Vector3 = _player.global_position
		_grp.clear()
		_grp.append(int(_mgr.spawn(p + Vector3(-1.3, 0.0, -7.0), HP)))
		_grp.append(int(_mgr.spawn(p + Vector3(0.0, 0.0, -7.0), HP)))
		_grp.append(int(_mgr.spawn(p + Vector3(1.3, 0.0, -7.0), HP)))
		print("\n并排 3 只刷出（间距 1.3m，大于分离半径 1.275 所以不互推），等现形")

	elif _stage == 5 and _t > 3.9:
		_stage = 6
		_weapon._fire()

	elif _stage == 6 and _t > 5.1:
		_stage = 7
		var hit_n := 0
		var line := "④ 范围伤害（爆炸半径 %.2f）：" % float(_prog.fireball_blast)
		for i in _grp:
			var lost: float = HP - float(_mgr._hp[int(i)])
			if lost > 0.0:
				hit_n += 1
			line += " [%d]%.1f" % [int(i), lost]
		print(line + "  -> 命中 %d/3" % hit_n)
		if hit_n < 3:
			_fails.append("爆炸只命中 %d/3 个并排敌人" % hit_n)

		# ---- ⑤ 预判 ----
		_clear_all()
		_mgr.move_speed = 2.25
		var p: Vector3 = _player.global_position
		_d = int(_mgr.spawn(p + Vector3(0.0, 0.0, -16.0), HP))

	elif _stage == 7 and _t > 5.7:
		_stage = 8
		_weapon._fire()

	elif _stage == 8 and _t > 7.7:
		_stage = 9
		var lost: float = HP - float(_mgr._hp[_d])
		var dist := -1.0
		if _mgr.is_valid(_d):
			var dx: float = _mgr._px[_d] - _player.global_position.x
			var dz: float = _mgr._pz[_d] - _player.global_position.z
			dist = sqrt(dx * dx + dz * dz)
		print("\n⑤ 移动靶（16m 外朝玩家跑，此刻距玩家 %.1fm）掉血 %.1f" % [dist, lost])
		if lost <= 0.0:
			_fails.append("移动靶没被打到 —— 提前量预判没生效")

		# ---- ⑥ Lv5 + 超射程 ----
		_clear_all()
		_mgr.move_speed = 0.0
		while int(_prog.perk_stacks("fireball")) < 5:
			_prog.take_perk("fireball")
		_prog.crit_rate = 0.0
		_prog.crit_mult = 1.0
		print("\n⑥ Lv5：radius=%.2f  blast=%.2f  dmg×%.2f" % [
			float(_prog.fireball_radius), float(_prog.fireball_blast),
			float(_prog.fireball_damage_mult)])
		var p: Vector3 = _player.global_position
		_far = int(_mgr.spawn(p + Vector3(0.0, 0.0, -30.0), HP))

	elif _stage == 9 and _t > 8.3:
		_stage = 10
		var fired: bool = bool(_weapon._fire())
		print("   30m 外开火返回 %s（射程 %.0f，应 false）" % [str(fired), float(_prog.fireball_range)])
		if fired:
			_fails.append("30m 外的靶子仍然触发开火，射程没生效")
		var p: Vector3 = _player.global_position
		_b = int(_mgr.spawn(p + Vector3(0.0, 0.0, -7.0), HP))

	elif _stage == 10 and _t > 8.9:
		_stage = 11
		var lost: float = HP - float(_mgr._hp[_far])
		print("   超射程靶子掉血 %.1f（应 0）" % lost)
		if lost > 0.0:
			_fails.append("射程外的靶子掉了 %.1f 血" % lost)
		_weapon._fire()

	elif _stage == 11 and _t > 10.1:
		_stage = 12
		var lost: float = HP - float(_mgr._hp[_b])
		var want: float = float(_prog.damage) * float(_prog.fireball_damage_mult)
		print("   Lv5 实际伤害 %.1f（应 %.1f）" % [lost, want])
		if absf(lost - want) > 0.01:
			_fails.append("Lv5 实际伤害 %.1f ≠ %.1f" % [lost, want])

		# 火球命中必须触发爆炸特效：总管每次 play 都会推进 cursor
		var played: int = int(_vfx._burst_cursor) - _vfx_cursor0
		print("   本轮共触发爆炸特效 %d 次（应 > 0）" % played)
		if played <= 0:
			_fails.append("火球命中了但一次爆炸特效都没播")
		_report()
		return true
	return false


## ⚠️ 不能用 sphere_overlaps 收集：它跳过现形期的敌人，会漏杀留下残留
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
