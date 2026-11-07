extends SceneTree
## 冒烟 3：验证四张原本"死掉"的词条真的生效
##   move_speed / dash_cd / skill_cd / aura
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script tools/smoke_perks.gd

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _weapon: Node = null
var _skill: Node = null
var _prog: Node = null
var _player: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _p0: Vector3 = Vector3.ZERO
var _d_base: float = 0.0
var _enemy: int = -1
var _hp_before: float = 0.0
var _volley_targets: Array = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_weapon = _scene.get_node("WeaponSystem")
		_skill = _scene.get_node("SkillSystem")
		_prog = _scene.get_node("Progression")
		_player = _scene.get_node("Player")
		_mgr.contact_damage = 0.0
		# 关掉自动攻击：否则御剑会在我测量之前把靶子打掉，数字全乱
		_weapon.auto_fire = false
		_scene.get_node("SpawnDirector").set_physics_process(false)
		return false

	_t += delta

	# 1) 词条数值是否真的算出来了
	if _stage == 0 and _t > 0.2:
		_stage = 1
		print("\n===== 词条纸面数值 =====")
		print("初始  移速=%.2f 冲刺=%.2f 闪现CD=%.2f 神通CD=%.2f 光环=%d" % [
			float(_prog.move_speed), float(_prog.sprint_speed), float(_prog.dash_cd),
			float(_prog.skill_cd), int(_prog.aura_level)])
		for i in range(5):
			_prog.take_perk("move_speed")
			_prog.take_perk("dash_cd")
			_prog.take_perk("skill_cd")
		_prog.take_perk("aura")
		print("满层后 移速=%.2f 冲刺=%.2f 闪现CD=%.2f 神通CD=%.2f 光环=%d" % [
			float(_prog.move_speed), float(_prog.sprint_speed), float(_prog.dash_cd),
			float(_prog.skill_cd), int(_prog.aura_level)])
		return false

	# 2) 落地后测实际位移（验证 player 真的读了 Progression.move_speed）
	if _stage == 1 and _t > 2.4:
		_stage = 2
		_p0 = _player.global_position
		Input.action_press("move_forward")
		return false

	if _stage == 2 and _t > 3.0:
		_stage = 3
		Input.action_release("move_forward")
		_d_base = Vector2(_player.global_position.x - _p0.x, _player.global_position.z - _p0.z).length()
		print("\n===== 实测 =====")
		print("0.6s 位移 = %.2f m（移速 %.2f，理论上限 %.2f）" % [
			_d_base, float(_prog.move_speed), float(_prog.move_speed) * 0.6])
		# 光环：先确认没点卡时不掉血
		_enemy = _mgr.spawn(_player.global_position + Vector3(2.0, 0.0, 0.0), 900.0)
		_hp_before = float(_mgr._hp[_enemy])
		return false

	# 3) 光环：aura 已点满 1 层（上面点过），等 1.2s 应该掉血
	if _stage == 3 and _t > 4.4:
		_stage = 4
		var lost: float = _hp_before - float(_mgr._hp[_enemy])
		print("1.2~1.4s 内光环掉血 = %.1f（半径 4.5m，每 0.5s 一跳）" % lost)
		# 4) 神通：正前方摆 3 只（等现形 0.4s 过后再按 Q）
		var cam: Camera3D = _player.camera
		var origin: Vector3 = cam.global_position
		var dir: Vector3 = -cam.global_basis.z
		for k in range(3):
			var idx: int = _mgr.spawn(origin + dir * 10.0 + Vector3(float(k) * 1.5, 0.0, 0.0), 900.0)
			_volley_targets.append([idx, float(_mgr._hp[idx])])
		return false

	if _stage == 4 and _t > 5.2:
		_stage = 5
		Input.action_press("skill")
		return false

	if _stage == 5 and _t > 5.35:
		_stage = 6
		Input.action_release("skill")
		return false

	if _stage == 6 and _t > 5.9:
		_stage = 7
		var total: float = 0.0
		for pair in _volley_targets:
			total += float(pair[1]) - float(_mgr._hp[int(pair[0])])
		print("神通齐射（Q 键）对 3 只靶子总伤害 = %.1f" % total)
		print("神通剩余冷却 = %.2f / %.2f" % [float(_skill.cooldown_left()), float(_prog.skill_cd)])
		print("===== 结束 =====")
		return true
	return false
