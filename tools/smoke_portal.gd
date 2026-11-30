extends SceneTree
## 传送门冒烟：把玩家挪到门口，看是不是真的换关、清场、回血、门挪走。
##
## 跑法：godot --headless --path . --script tools/smoke_portal.gd

var _a: Node = null
var _f: int = 0
var _fail: int = 0
var _stage_before: int = 0
var _portal_before: Vector3 = Vector3.ZERO


func _init() -> void:
	_a = load("res://scenes/levels/天宫.tscn").instantiate()
	root.add_child(_a)


func _ok(name: String, cond: bool, detail: String = "") -> void:
	if not cond:
		_fail += 1
	print("%s %s %s" % ["PASS" if cond else "FAIL", name, detail])


func _process(_d: float) -> bool:
	_f += 1
	match _f:
		30:
			_stage_before = int(_a.progression.stage)
			_portal_before = _a.portal.global_position
			print("初始 关=%d 门=%s 同屏=%d hp=%.0f" % [
				_stage_before, _portal_before, int(_a.mgr.alive_count()),
				float(_a.progression.hp)])
			_a.progression.hp = 40.0
			# 站到门里
			_a.player.global_position = _portal_before
		60:
			print("进门后 关=%d 门=%s 同屏=%d hp=%.0f t=%.1f" % [
				int(_a.progression.stage), _a.portal.global_position,
				int(_a.mgr.alive_count()), float(_a.progression.hp),
				float(_a.progression.stage_time)])
			_ok("关数 +1", int(_a.progression.stage) == _stage_before + 1,
				"(%d → %d)" % [_stage_before, int(_a.progression.stage)])
			_ok("敌人清空", int(_a.mgr.alive_count()) == 0)
			_ok("生命回满", absf(float(_a.progression.hp) - float(_a.progression.max_hp)) < 0.01,
				"(%.0f/%.0f)" % [float(_a.progression.hp), float(_a.progression.max_hp)])
			_ok("本关计时归零", float(_a.progression.stage_time) < 0.5)
			_ok("门已挪走", _a.portal.global_position.distance_to(_portal_before) > 20.0,
				"(%.1f m)" % _a.portal.global_position.distance_to(_portal_before))
			_ok("只进了一关（没有连环触发）", int(_a.progression.stage) == _stage_before + 1)
			# 敌人基线：进 1 关 = hp_mult × 1.5（r 还≈0，关内曲线基本没起来）
			_ok("敌人血量基线 ×1.5", absf(float(_a.director.hp_mult) - 1.5) < 0.05,
				"(hp_mult=%.3f)" % float(_a.director.hp_mult))
		90:
			# 再站一次，验证不是一次性机关
			_a.player.global_position = _a.portal.global_position
		120:
			_ok("第二关也能进", int(_a.progression.stage) == _stage_before + 2,
				"(关=%d)" % int(_a.progression.stage))
			print("========================================")
			print("失败 %d 项" % _fail)
			print("========================================")
			quit()
	return false
