extends SceneTree
## 冒烟：第二张新卡「饮血」（击杀回血）。
##
## 验证五件事：
##   ① 0 层完全不回血（scale_by_perk 的"0 层 = 整条不生效"）
##   ② 1 层每杀回 1 点
##   ③ 5 层每杀回 5 点（线性放大）
##   ④ 满血时不溢出（99.5 + 5 应该正好 100，不是 104.5）
##   ⑤ 纯治疗卡没有任何伤害，靠的是 _exec 里"治疗结算在 extra<=0 return 之前"
##
## 跑法：
##   godot --headless --path . --script tools/smoke_blood_drink.gd
##
## ⚠️ 两个必须压掉的干扰项：
##   - 升级会 +4 血（BASE_HP_PER_LEVEL），经验 ×10 后一杀就升级 -> 把 exp_to_next 顶到 1e9
##   - 敌人接触伤害会边测边扣血 -> contact_damage = 0

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _prog: Node = null
var _t: float = 0.0
var _stage: int = 0
var _a: int = -1
var _hp_before: float = 0.0
var _expect_add: float = 0.0
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		_prog = _scene.get_node("Progression")
		# 关掉自动攻击：否则御剑会先把我摆的靶子打掉，伤害全算错
		_scene.get_node("WeaponSystem").auto_fire = false
		return false

	_t += delta

	match _stage:
		0:
			if _t > 1.0:
				_stage = 1
				_mgr.move_speed = 0.0
				_mgr.contact_damage = 0.0
				_prog.exp_to_next = 1e9          # 禁止升级（升级会 +4 血，污染测量）
				print("\n===== 「饮血」冒烟 =====")
				print("max_hp=%.1f  基础伤害=%.1f" % [float(_prog.max_hp), float(_prog.damage)])
				_run_case("0 层（未点卡）", 50.0, 0.0)
		1:
			if _t > 1.9:
				_stage = 2
				_measure()
				_prog.take_perk("blood_drink")
				_run_case("1 层", 50.0, 1.0)
		2:
			if _t > 2.7:
				_stage = 3
				_measure()
				for n in range(4):
					_prog.take_perk("blood_drink")
				_run_case("5 层", 50.0, 5.0)
		3:
			if _t > 3.5:
				_stage = 4
				_measure()
				_run_case("5 层 / 满血封顶", 99.5, 0.5)
		4:
			if _t > 4.3:
				_stage = 5
				_measure()
				_report()
				return true
	return false


func _run_case(tag: String, hp_start: float, expect_add: float) -> void:
	_prog.hp = hp_start
	_expect_add = expect_add
	var origin: Vector3 = (_scene.get_node("Player") as Node3D).global_position
	# A 放在 8m 外，且血 = 一次普攻，保证"一剑打死"且摸不到玩家
	_a = int(_mgr.spawn(origin + Vector3(8.0, 0.0, 0.0), float(_prog.damage)))
	_hp_before = float(_prog.hp)
	print("\n-- [%s] 杀之前 hp=%.2f，预期 +%.2f --" % [tag, _hp_before, expect_add])


func _measure() -> void:
	_prog.crit_rate = 0.0
	_prog.crit_mult = 1.0
	_prog.hp = _hp_before          # 重置到本组的起始值（上组可能残留）
	var killed: bool = bool(_dmg.hit(_a, float(_prog.damage)))
	if not killed:
		_fails.append("A 没被打死")
		print("  ✗ A 没被打死")
		return
	var after: float = float(_prog.hp)
	var got: float = after - _hp_before
	var ok: bool = absf(got - _expect_add) < 0.01
	if not ok:
		_fails.append("hp %.2f -> %.2f，涨了 %.2f，应为 %.2f" % [_hp_before, after, got, _expect_add])
	print("  %s hp %.2f -> %.2f   涨了 %.2f（应 %.2f）  max_hp=%.1f" % [
		"✓" if ok else "✗", _hp_before, after, got, _expect_add, float(_prog.max_hp)])


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
