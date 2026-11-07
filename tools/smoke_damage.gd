extends SceneTree
## 冒烟：验证「命中 -> 上状态 -> 满层触发 -> 燃烧掉血 -> 减速 -> 消费」整条链路。
## 无头即可（不依赖渲染）。
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script tools/smoke_damage.gd

var _scene: Node = null
var _mgr: Node = null
var _dmg: Node = null
var _t: float = 0.0
var _stage: int = 0
var _idx: int = -1
var _hp0: float = 0.0


func _mark_slot() -> int:
	return int(_dmg._slot(&"mark"))


func _burn_slot() -> int:
	return int(_dmg._slot(&"burn"))


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_mgr = _scene.get_node("EnemyManager")
		_dmg = _scene.get_node("DamageSystem")
		# 别让接触伤害把玩家打死（会触发暂停/结算面板）
		_mgr.contact_damage = 0.0
		# 关掉自动攻击：否则御剑会在我测量之前把靶子打掉，数字全乱
		_scene.get_node("WeaponSystem").auto_fire = false
		return false

	_t += delta

	# 1.0s：生成一只血厚的测试靶子
	if _stage == 0 and _t > 1.0:
		_stage = 1
		var o: Vector3 = (_scene.get_node("Player") as Node3D).global_position
		_idx = _mgr.spawn(o + Vector3(3.0, 0.0, 0.0), 500.0)
		print("\n===== 冒烟开始 =====")
		print("生成敌人 idx=%d hp=%.0f" % [_idx, _mgr._hp[_idx]])
		print("状态槽位=%d  效果条数=%d" % [_mgr._slot_count, _dmg._count_effects()])
		return false

	# 1.6s：现形期(0.4s)已过，连打 6 剑
	if _stage == 1 and _t > 1.7:
		_stage = 2
		print("\n-- 连打 6 剑（剑印 5 层满即爆裂并清空）--")
		for n in range(6):
			var before: int = _mgr.status_stacks(_idx, _mark_slot())
			_dmg.hit(_idx, 10.0)
			var after: int = _mgr.status_stacks(_idx, _mark_slot())
			print("  第%d剑  剑印 %d -> %d   hp=%.1f" % [n + 1, before, after, _mgr._hp[_idx]])
		print("  减速倍率=%.2f  燃烧层数=%d" % [
			_mgr._speed_factor(_idx), _mgr.status_stacks(_idx, _burn_slot())])
		return false

	# 2.4s：手动挂 5 层燃烧，看 DoT
	if _stage == 2 and _t > 2.4:
		_stage = 3
		_mgr.apply_status(_idx, _burn_slot(), 5)
		_hp0 = _mgr._hp[_idx]
		print("\n-- 挂 5 层燃烧（实际 %d 层）hp=%.1f，等 1.5s --" % [
			_mgr.status_stacks(_idx, _burn_slot()), _hp0])
		return false

	if _stage == 3 and _t > 3.9:
		_stage = 4
		print("  1.5s 后 hp=%.1f  掉血=%.1f  剩余燃烧=%d" % [
			_mgr._hp[_idx], _hp0 - _mgr._hp[_idx], _mgr.status_stacks(_idx, _burn_slot())])
		var s: int = _mark_slot()
		_mgr.apply_status(_idx, s, 3)
		var n: int = _mgr.consume_status(_idx, s)
		print("-- 消费剑印：清掉 %d 层，之后层数=%d --" % [n, _mgr.status_stacks(_idx, s)])
		print("===== 冒烟结束 =====")
		return true
	return false
