extends SceneTree
## 冒烟：新武器系统 + 属性表能不能跑通。
## 跑法：godot --headless --path . --script tools/smoke_combat.gd
##
## 验七件事：
##   ① 牌池装得下（22 张宝典 + 30 武器 × 2 张武器卡）
##   ② 起始武器装上、属性表初值对
##   ③ 敌人站得住，会被打到
##   ④ 武器升一级，等级 +1（伤害成长全在词条里）
##   ⑤ 宝典牌生效（破妄诀 → damage_mult 上升）
##   ⑥ 多把武器能同时装、各自独立开火
##   ⑦ 属性表 key 白名单挡住了错 key

var _fails: Array = []
## 冒烟会真的写 user://meta.json（死亡结算、解锁都写档）。
## 整个流程前备份、最后还原 —— 测试不能污染玩家存档。
var _meta_backup: String = ""
var _meta_had: bool = false


func _snapshot_meta() -> void:
	var p: String = "user://meta.json"
	_meta_had = FileAccess.file_exists(p)
	if _meta_had:
		var f := FileAccess.open(p, FileAccess.READ)
		_meta_backup = f.get_as_text()
		f.close()


func _restore_meta() -> void:
	var p: String = "user://meta.json"
	if _meta_had:
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(_meta_backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
var _arena: Node = null
var _prog: Node = null
var _mgr: Node3D = null
var _weapons: Node = null


func _init() -> void:
	_run()


func _run() -> void:
	_snapshot_meta()
	_arena = load("res://scenes/levels/天宫.tscn").instantiate()
	root.add_child(_arena)
	await process_frame
	# arena 现在会停在选角界面等你点。冒烟直接选铁卫，等于替玩家点了一下。
	_arena.select_ui._on_pick("sir_oofie")
	await process_frame
	await process_frame

	_prog = _arena.get_node("Progression")
	_mgr = _arena.get_node("EnemyManager")
	_weapons = _arena.get_node("WeaponSystem")

	_check_pool()
	_check_start()
	_check_stats()
	_check_bad_key()
	_add_enemies()
	await _wait(2.5)
	_check_damage()
	_check_upgrade()
	_check_tome()
	_check_multi()
	_check_item_stat()
	_check_item_proc()
	_check_character()
	_check_chest()
	await _check_elite_chest()
	_check_status()
	_check_gold()
	await _check_chest_manager()
	_check_shrine()
	_check_boss()
	_check_jars()
	_check_bloodmark()
	await _check_knockback()
	_check_sfx()
	_check_meta()
	await _check_levelup_flow()
	await _check_multilevel()
	_check_portal_flow()
	await _check_death_flow()

	_restore_meta()

	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("FAIL  ", f)
	quit()


func _wait(sec: float) -> void:
	# ⚠️ 必须等 physics_frame：headless 下 process_frame 的间隔不是 1/60，
	#    用 process_frame 数"秒"会让敌人的现形期永远过不完（spawn_t 停在 0.4）。
	#    所有涉及移动/状态计时的断言都依赖这一条。
	var t: float = 0.0
	while t < sec:
		await physics_frame
		t += 1.0 / 60.0


func _ok(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)


# ----------------------------------------------------------------


func _check_pool() -> void:
	var total: int = 0
	for c in _prog._cards:
		total += 1
	var stats_n: int = 0
	var wnew: int = 0
	for c in _prog._cards:
		if c.kind == "stat":
			stats_n += 1
		elif c.kind == "weapon_new":
			wnew += 1
	print("① 牌池 %d 张（宝典 %d / 新武器 %d）" % [total, stats_n, wnew])
	_ok(stats_n == 22, "宝典应为 22 张，实为 %d" % stats_n)
	_ok(wnew == 30, "武器卡应为 30 张，实为 %d" % wnew)
	# 22 书卷 + 30 新武器。词条牌是升级时掷骰动态生成的，不在静态池里。
	_ok(total == 22 + 30, "总数应为 52，实为 %d" % total)


func _check_start() -> void:
	print("② 起始武器 %d 把" % _weapons.slot_count())
	_ok(_weapons.slot_count() == 1, "起始应只有 1 把武器")
	_ok(_weapons.has(&"sword"), "起始武器不是飞剑")


func _check_stats() -> void:
	var s = _prog.stats
	_eq("max_hp", float(s.value(&"max_hp")), 100.0)
	_eq("move_speed", float(s.value(&"move_speed")), 3.0)
	_eq("damage_mult", float(s.value(&"damage_mult")), 1.0)
	_eq("attack_speed", float(s.value(&"attack_speed")), 1.0)
	_eq("crit_chance", float(s.value(&"crit_chance")), 0.05)
	_eq("projectile_count", float(s.value(&"projectile_count")), 1.0)
	_eq("evasion", float(s.value(&"evasion")), 0.01)
	print("   护甲减伤 %.3f  闪避 %.3f" % [s.armor_reduction(), s.evasion_chance()])


func _check_bad_key() -> void:
	# 写错 key 必须报错并返回 0，不是静默通过。
	# 证据是上面那两条 push_error —— 这里只把返回值打出来，不做假断言。
	_prog.stats.add(&"no_such_key", 1.0, &"smoke")
	print("④ 错 key 返回 %.1f（应为 0.0，且上方应有 ERROR）" % _prog.stat(&"no_such_key"))
	_ok(absf(_prog.stat(&"no_such_key")) < 0.0001, "错 key 没有返回 0")


func _add_enemies() -> void:
	var p: Vector3 = _arena.get_node("Player").global_position
	for i in range(12):
		var a: float = TAU * float(i) / 12.0
		var pos := Vector3(p.x + cos(a) * 4.0, 0.0, p.z + sin(a) * 4.0)
		pos.y = float(_arena.get_node("Player").ground_height_at(pos.x, pos.z)) + 0.5
		_mgr.spawn(pos, 400.0)
	print("③ 投放 %d 只敌人" % _mgr.alive_count())


func _check_damage() -> void:
	var hurt: int = 0
	for i in range(_mgr.SLOTS):
		if not _mgr.is_valid(i):
			continue
		if float(_mgr.hp_ratio(i)) < 0.999:
			hurt += 1
	print("   2.5 秒后受伤敌人数 %d / %d" % [hurt, _mgr.alive_count()])
	_ok(hurt > 0, "飞剑打了 2.5 秒一个敌人都没伤到")


func _check_upgrade() -> void:
	var w = _weapons._by_id[&"sword"]
	var lv0: int = int(w.level)
	w.upgrade()
	var lv1: int = int(w.level)
	print("⑤ 武器等级 %d -> %d（伤害成长只在词条里，等级不再自带加成）" % [lv0, lv1])
	_ok(lv1 == lv0 + 1, "武器升级没加等级")


func _check_tome() -> void:
	var card: CardDef = _prog.card(&"tome_damage")
	_ok(card != null, "找不到破妄诀")
	if card == null:
		return
	var before: float = float(_prog.stat(&"damage_mult"))
	_prog.take_card(card)
	var after: float = float(_prog.stat(&"damage_mult"))
	print("⑥ 破妄诀 1 级：damage_mult %.3f -> %.3f" % [before, after])
	_ok(absf(after - before * 1.08) < 0.001, "破妄诀没生效")


func _check_multi() -> void:
	var ok1: bool = _weapons.equip(load("res://config/weapons/firestaff.tres"))
	var ok2: bool = _weapons.equip(load("res://config/weapons/aura.tres"))
	print("⑦ 再装两把：火球杖=%s 灵压环=%s，共 %d 把" % [ok1, ok2, _weapons.slot_count()])
	_ok(ok1 and ok2, "多武器装载失败")
	_ok(_weapons.slot_count() == 3, "应为 3 把，实为 %d" % _weapons.slot_count())


func _eq(name: String, got: float, want: float) -> void:
	if absf(got - want) > 0.0001:
		_fails.append("%s = %.4f，应为 %.4f" % [name, got, want])
	else:
		print("   %s = %.3f ✓" % [name, got])


# ----------------------------------------------------------------


## 纯数值道具：拿一份，属性必须立刻变，而且线性叠加
func _check_item_stat() -> void:
	var items = _arena.get_node("ItemSystem")
	var before: float = float(_prog.stat(&"max_hp"))
	var ok1: bool = items.add(&"oats", 1)
	_prog.recalc()
	var mid: float = float(_prog.stat(&"max_hp"))
	var ok2: bool = items.add(&"oats", 1)
	_prog.recalc()
	var after: float = float(_prog.stat(&"max_hp"))
	print("⑧ 灵麦 ×2：max_hp %.0f -> %.0f -> %.0f" % [before, mid, after])
	_ok(ok1 and ok2, "灵麦没拿到")
	_ok(absf(mid - (before + 25.0)) < 0.01, "第一份灵麦不是 +25")
	_ok(absf(after - (before + 50.0)) < 0.01, "第二份灵麦不是线性叠加")


## 触发型道具：behavior 必须挂上，且份数上限能拦住
func _check_item_proc() -> void:
	var items = _arena.get_node("ItemSystem")
	var d: ItemDef = items.def_of(&"big_bonk")
	_ok(d != null, "找不到巨力")
	if d == null:
		return
	_ok(d.behavior != null, "巨力没挂 behavior")
	_ok(d.behavior is ItemProc, "巨力的 behavior 类型不对")
	var before: int = items.stacks_of(&"big_bonk")
	items.add(&"big_bonk", 1)
	var after: int = items.stacks_of(&"big_bonk")
	print("⑨ 巨力份数 %d -> %d，behavior=%s" % [before, after, d.behavior.get_script().get_global_name()])
	_ok(after == before + 1, "巨力没叠上")


## 角色被动：每级成长必须随等级重算
func _check_character() -> void:
	var armor0: float = float(_prog.stat(&"armor"))
	var lv0: int = int(_prog.level)
	_prog.level = 10
	_prog.recalc()
	var armor10: float = float(_prog.stat(&"armor"))
	print("⑩ 铁卫护甲：Lv%d %.3f -> Lv10 %.3f" % [lv0, armor0, armor10])
	_ok(armor10 > armor0, "角色每级被动没生效（护甲没涨）")
	_prog.level = lv0
	_prog.recalc()


## 宝箱：滚品质 -> 给一件道具
func _check_chest() -> void:
	var items = _arena.get_node("ItemSystem")
	var n0: int = int(items.owned_count())
	var got: ItemDef = items.grant_from_chest(0.0)
	var n1: int = int(items.owned_count())
	print("⑪ 宝箱（幸运 0%%）：%s -> 持有 %d -> %d" % [
		"空" if got == null else got.display_name, n0, n1])
	_ok(got != null, "宝箱没给出任何道具")
	_ok(n1 == n0 + 1, "宝箱没增加持有数")
	# 高品质权重必须显著低于低品质
	var legend := 0
	for i in range(2000):
		if items.roll_rarity(0.0) == "legendary":
			legend += 1
	print("   幸运 0%% 时传奇占比 %.2f%%（理论 1.62%%）" % (float(legend) / 20.0))
	_ok(legend < 90, "传奇掉率异常偏高")


## 精英死亡 -> 掉宝箱 -> 被吸走 -> 给一件道具。整条链路跑一遍。
func _check_elite_chest() -> void:
	var items = _arena.get_node("ItemSystem")
	var p: Vector3 = _arena.get_node("Player").global_position
	var idx: int = _mgr.spawn_elite(p + Vector3(1.0, 0.0, 0.0), 100.0)
	_ok(idx >= 0, "精英没刷出来")
	var n0: int = int(items.owned_count())
	_mgr.kill(idx)
	await _wait(1.5)
	var n1: int = int(items.owned_count())
	print("⑫ 击杀精英 -> 宝箱：持有 %d -> %d" % [n0, n1])
	_ok(n1 > n0, "精英死了没掉宝箱（或宝箱没被吸走）")


## 状态系统：道具（霉奶酪 / 冰晶）靠它上毒和冰封，必须能叠能读
func _check_status() -> void:
	var dmg = _arena.get_node("DamageSystem")
	var t: int = -1
	for i in range(_mgr.SLOTS):
		if _mgr.is_valid(i):
			t = i
			break
	_ok(t >= 0, "没有活着的敌人可以上状态")
	if t < 0:
		return
	# 先清毒：这只敌人可能已经被之前的攻击叠过几层，
	# 7 层时再 +3 正好叠满，apply_status 会返回 true，断言就假失败了
	dmg.clear_status(t, &"poison")
	var before: int = int(dmg.status_stacks(t, &"poison"))
	var ok1: bool = dmg.apply_status(t, &"poison", 3)
	var n: int = int(dmg.status_stacks(t, &"poison"))
	print("⑬ 中毒 %d + 3 -> 读到 %d 层（叠满=%s）" % [before, n, ok1])
	_ok(n == mini(before + 3, 10), "中毒层数不对：%d -> %d" % [before, n])
	_ok(n < 10 and ok1 == false, "没叠满不该返回 true")
	dmg.apply_status(t, &"ice", 1)
	_ok(int(dmg.status_stacks(t, &"ice")) > 0, "上冰封失败")


## 金币：收益倍率 + 花不超支
func _check_gold() -> void:
	var g0: int = int(_prog.gold)
	_prog.add_gold(100.0)
	var g1: int = int(_prog.gold)
	var spend_ok: bool = _prog.spend_gold(30)
	var g2: int = int(_prog.gold)
	var spend_fail: bool = _prog.spend_gold(999999)
	print("⑭ 金币 %d -> +100 -> %d -> -30 -> %d（超支=%s）" % [g0, g1, g2, spend_fail])
	_ok(g1 > g0, "加金币没反应")
	_ok(spend_ok and g2 == g1 - 30, "花钱不对")
	_ok(not spend_fail, "钱不够还能花出去")
	_ok(int(_prog.gold) == g2, "花失败却扣了钱")


## 宝箱管理器：数量、落位、价格递增
func _check_chest_manager() -> void:
	var cm = _arena.get_node("ChestManager")
	print("⑮ 宝箱 %d 个，第一个价格 %d" % [cm._chests.size(), int(cm._chests[0]["price"])])
	_ok(cm._chests.size() == cm.COUNT, "宝箱数量不对")
	_ok(int(cm._chests[0]["price"]) > 0, "宝箱没有价格")
	# 开一个：价格在它下次重开时重算（_respawn 里），所以这里直接走一遍那个路径
	var p0: int = int(cm._chests[0]["price"])
	_prog.add_gold(1000.0)
	cm._open(cm._chests[0])
	var opened: bool = bool(cm._chests[0]["opened"])
	cm._respawn(cm._chests[0])
	var p1: int = int(cm._chests[0]["price"])
	print("   开箱：已开 %d 次，价格 %d -> %d（opened=%s）" % [int(cm._opened), p0, p1, opened])
	_ok(opened, "开箱没成功（金币不够？）")
	_ok(p1 > p0, "开箱后没涨价")


## 神龛：加成必须进属性表，且 recalc 后不丢
func _check_shrine() -> void:
	var before: float = float(_prog.stat(&"max_hp"))
	_prog.add_shrine_bonus(&"max_hp", "add", 15.0, "生命上限 +15")
	var after: float = float(_prog.stat(&"max_hp"))
	_prog.recalc()
	var again: float = float(_prog.stat(&"max_hp"))
	print("⑯ 神龛 +15 生命：%.2f -> %.2f（recalc 后 %.2f，mul=%.2f）" % [
		before, after, again, _prog.stats.value(&"max_hp") / maxf(1.0, 100.0 + 50.0)])
	# 只断言「涨了」和「重算不丢」：+15 是加在 BASE 上再乘 mul 的，
	# 有降上限的道具时最终差值会被压缩，写死 15 会误报。
	_ok(after > before, "神龛加成没生效")
	_ok(absf(again - after) < 0.01, "recalc 把神龛加成丢了")


## Boss 节拍：到点必须刷出一只大怪
func _check_boss() -> void:
	var gd = _arena.get_node("GameDirector")
	var n0: int = int(_mgr.alive_count())
	for i in range(gd.BOSS_TABLE.size()):
		gd._check_boss(1.0)
	var n1: int = int(_mgr.alive_count())
	print("⑰ 强制触发关底 Boss：敌人 %d -> %d（boss 索引 %d）" % [n0, n1, int(gd._boss_i)])
	_ok(n1 == n0 + gd.BOSS_TABLE.size(), "Boss 没刷出来")
	_ok(int(gd._boss_i) == gd.BOSS_TABLE.size(), "Boss 索引没推进")


## 罐子：踩碎要给金币、经验、计数，并且能重开
func _check_jars() -> void:
	var jm = _arena.get_node("JarManager")
	print("⑱ 罐子 %d 个" % jm._jars.size())
	_ok(jm._jars.size() >= jm.BASE_COUNT, "罐子数量少于基数")
	var g0: int = int(_prog.gold)
	var e0: float = float(_prog.exp_current)
	var c0: int = int(_prog.jars_broken)
	jm._break(jm._jars[0])
	print("   踩碎一个：金币 %d -> %d，经验 %.0f -> %.0f，计数 %d -> %d" % [
		g0, int(_prog.gold), e0, float(_prog.exp_current), c0, int(_prog.jars_broken)])
	_ok(int(_prog.gold) > g0, "罐子没给金币")
	_ok(int(_prog.jars_broken) == c0 + 1, "罐子计数没涨")
	_ok(bool(jm._jars[0]["taken"]), "罐子没标记为已碎")


## 血印：新状态必须注册得上，血符/血刃才有意义
func _check_bloodmark() -> void:
	var dmg = _arena.get_node("DamageSystem")
	var t: int = -1
	for i in range(_mgr.SLOTS):
		if _mgr.is_valid(i):
			t = i
			break
	if t < 0:
		_fails.append("没有活敌人，测不了血印")
		return
	# 先清干净：这只敌人可能已经被之前的攻击叠过血印，
	# 不清的话 apply_status 是在旧层数上累加，读出来会是 5 而不是 4
	dmg.clear_status(t, &"bloodmark")
	dmg.apply_status(t, &"bloodmark", 4)
	var n: int = int(dmg.status_stacks(t, &"bloodmark"))
	print("⑲ 血印叠 4 层 -> 读到 %d 层" % n)
	_ok(n == 4, "血印层数不对：%d" % n)


## 击退：knockback 这条属性从建表起就没人读过，现在必须真的把人推开
func _check_knockback() -> void:
	var pl: Node3D = _arena.get_node("Player")
	var p: Vector3 = pl.global_position
	var idx: int = _mgr.spawn(p + Vector3(3.0, 0.0, 0.0), 9999.0)
	if idx < 0:
		_fails.append("击退测试：敌人没刷出来")
		return
	# 等现形期真正结束。不能用 _wait(秒) 猜 —— headless 的 process_frame 间隔
	# 不是 1/60，猜出来的"0.6 秒"可能只有 0.1 秒，敌人还在现形期里，击退被直接丢掉。
	# 直接手动推进物理：headless 下主循环的 physics tick 和 frame 不同步，
	# 靠 await 数帧不可靠。这里直接调 _physics_process 把现形期推过去。
	for k in range(30):
		_mgr._physics_process(1.0 / 60.0)
	var d0: float = _mgr.position_of(idx).distance_to(pl.global_position)
	_mgr.apply_knockback(idx, Vector3(1.0, 0.0, 0.0), 12.0)
	# 只推进 6 帧（0.1 秒）。推 30 帧的话敌人已经追回来了，
	# 测出来的是"击退 vs 追击"的净值，掩盖击退本身有没有生效。
	for k in range(6):
		_mgr._physics_process(1.0 / 60.0)
	var d1: float = _mgr.position_of(idx).distance_to(pl.global_position)
	print("⑳ 击退：与玩家距离 %.2f -> %.2f（+%.2f）" % [d0, d1, d1 - d0])
	_ok(d1 > d0 + 0.3, "击退没把敌人推开")


## 局外存档：结算公式、解锁扣款、读回来一致。
## ⚠️ 会真的写 user://meta.json，所以先备份、测完还原 —— 不能污染玩家存档。
func _check_meta() -> void:
	var path: String = "user://meta.json"
	var had: bool = FileAccess.file_exists(path)
	var backup: String = ""
	if had:
		var f := FileAccess.open(path, FileAccess.READ)
		backup = f.get_as_text()
		f.close()

	var m: MetaSave = MetaSave.load_or_new()
	var silver0: int = m.total_silver
	# 100 杀 + 60 秒 + 1 关 = 100×1 + 1×6 + 1×40 = 146
	var gained: int = m.settle(100, 60.0, 1, 1.0)
	print("㉗ 存档：结算 %d 银币（100杀/60秒/1关），累计 %d -> %d" % [
		gained, silver0, m.total_silver])
	_ok(gained == 146, "银币结算公式不对：%d，应为 146" % gained)
	_ok(m.total_silver == silver0 + 146, "累计银币不对")
	_ok(m.runs >= 1, "局数没累加")

	# 读回来必须一致
	var m2: MetaSave = MetaSave.load_or_new()
	_ok(m2.total_silver == m.total_silver, "存档读回来银币对不上")

	# 解锁：给够钱，必须扣款并写进解锁表
	m.total_silver = 1000
	var target: String = "ninja"
	var price: int = m.price_of(target)
	var ok1: bool = m.unlock(target)
	var ok2: bool = m.is_unlocked(target)
	print("   解锁 %s：价格 %d，成功=%s，剩余 %d" % [target, price, str(ok1), m.total_silver])
	_ok(ok1 and ok2, "解锁失败")
	_ok(m.total_silver == 1000 - price, "解锁没扣钱")
	_ok(not m.unlock(target), "重复解锁应该失败")

	# 还原存档
	if had:
		var f2 := FileAccess.open(path, FileAccess.WRITE)
		f2.store_string(backup)
		f2.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## 音效：素材放在 audio/sfx/ 下。目录不存在时跳过（素材还没找）
func _check_sfx() -> void:
	if not DirAccess.dir_exists_absolute("res://特效/音效"):
		print("㉑ 音效素材未就位（audio/sfx/ 不存在），跳过")
		return
	# crit / hurt / equip / stage 用户判定不重要，只用这 6 个
	var ids: Array = [&"hit", &"kill", &"explode", &"pickup", &"fire", &"levelup"]
	var t0: int = Time.get_ticks_msec()
	var bad: Array = []       # 有文件但内容坏了
	var missing: Array = []   # 还没找素材
	var total_kb: float = 0.0
	for id in ids:
		var st: AudioStreamWAV = load("res://特效/音效/%s.wav" % id)
		if st == null:
			missing.append(String(id))
			continue
		if st.data.size() < 2000:
			bad.append("%s(太小 %d)" % [String(id), st.data.size()])
			continue
		total_kb += float(st.data.size()) / 1024.0
		# 非静音校验：波形峰值必须够大，否则就是合成公式写错了（听起来是没声音）
		var peak: int = 0
		for i in range(0, st.data.size(), 2):
			peak = maxi(peak, absi(st.data.decode_s16(i)))
		if peak < 3000:
			bad.append("%s(静音 %d)" % [String(id), peak])
	var cost: int = Time.get_ticks_msec() - t0
	print("㉑ 音效 %d/%d 就位，共 %.0f KB，加载耗时 %d ms" % [
		ids.size() - missing.size() - bad.size(), ids.size(), total_kb, cost])
	if not missing.is_empty():
		print("   还没找的：%s" % str(missing))
	_ok(bad.is_empty(), "这些音效文件有问题: %s" % str(bad))
	# 合成必须在启动时一次完成、快到来不及感知，否则会卡第一帧
	_ok(cost < 800, "音效合成太慢：%d ms" % cost)
	# 实际播一次，确认播放链路不报错
	var sfx = _arena.get_node("Sfx")
	sfx._last.clear()
	sfx.play(&"hit")
	_ok(sfx._players.size() == sfx.POOL, "音效播放器池没建起来")


# ================================================================
#  主流程（这三条以前一项都没测过）
# ================================================================

## 把之前因为吃经验弹出来的升级窗全部点掉。
## 不这么做的话状态会卡在 UPGRADING，后面的 enter_portal / 新升级全被挡掉 ——
## 前几项检查（罐子、宝箱、Boss）都会掉经验，天然会升级。
func _drain_upgrades() -> void:
	var guard: int = 0
	while root.get_tree().paused and guard < 30:
		var ch: Array = _arena.upgrade_ui.get_choices()
		if ch.is_empty():
			break
		_arena._on_upgrade_picked(0)
		guard += 1
	if guard > 0:
		print("   （清掉了 %d 次待选升级）" % guard)


## 所有卡牌等级 + 所有武器等级的总和。选任何一张牌都会让它变大。
func _total_invested() -> int:
	var n := 0
	for k in _prog._owned:
		n += int(_prog._owned[k])
	for w in _weapons.owned():
		n += int(w["level"])
	return n


## 升级 -> 三选一 -> 选一张 -> 继续
func _check_levelup_flow() -> void:
	_drain_upgrades()
	var gd = _arena.get_node("GameDirector")
	var got: Array = []
	# ⚠️ lambda 捕获是"按值"，`got = choices` 改的是闭包里的副本。
	#    必须对引用类型（数组）做原地操作，外面才看得到。
	var cb := func(choices: Array) -> void: got.append_array(choices)
	gd.upgrade_offered.connect(cb)

	var lv0: int = int(_prog.level)
	# 判据是「总投入点数」而不是「种类数」：
	# 书卷槽 4 本满了以后，选到的都是已有书卷的升级 —— 种类数不变但等级涨了。
	var cards0: int = _total_invested()
	# 只补够升一级的经验，避免连升多级把选牌队列堆起来
	_prog.add_exp(float(_prog.exp_to_next) - float(_prog.exp_current) + 1.0)
	await physics_frame

	var opened: bool = got.size() > 0
	var was_paused: bool = root.get_tree().paused
	print("㉒ 升级：Lv%d -> Lv%d，选项 %d 个，暂停=%s" % [
		lv0, int(_prog.level), got.size(), str(was_paused)])
	_ok(int(_prog.level) == lv0 + 1, "没升级")
	_ok(opened, "升级后没弹选项")
	_ok(was_paused, "选牌时没暂停")

	_arena._on_upgrade_picked(0)
	await physics_frame
	var cards1: int = _total_invested()
	print("   选第 1 张后：持有（牌+武器）%d -> %d，暂停=%s" % [cards0, cards1, str(root.get_tree().paused)])
	_ok(cards1 > cards0, "选了牌但没拿到")
	_ok(not root.get_tree().paused, "选完没恢复")

	gd.upgrade_offered.disconnect(cb)


## 一次吃下够升 2 级以上的经验，必须给**两次**选牌机会。
## 不排队的话第二个弹窗会覆盖第一个，玩家两级只拿到一张牌。
func _check_multilevel() -> void:
	_drain_upgrades()
	var lv0: int = int(_prog.level)
	# 判据是「总投入点数」而不是「种类数」：
	# 书卷槽 4 本满了以后，选到的都是已有书卷的升级 —— 种类数不变但等级涨了。
	var cards0: int = _total_invested()
	var need: float = float(_prog.exp_to_next) * 2.6
	_prog.add_exp(need)
	await physics_frame
	var lv1: int = int(_prog.level)
	var picks: int = 0
	var guard: int = 0
	while root.get_tree().paused and guard < 10:
		var ch: Array = _arena.upgrade_ui.get_choices()
		if ch.is_empty():
			break
		_arena._on_upgrade_picked(0)
		picks += 1
		guard += 1
		await physics_frame
	# 口径必须和 cards0 一致（牌 + 武器槽位），否则会出现"持牌 8 -> 5"这种假象
	var cards1: int = _total_invested()
	print("㉖ 连升：Lv%d -> Lv%d，选牌 %d 次，持有 %d -> %d" % [
		lv0, lv1, picks, cards0, cards1])
	_ok(lv1 >= lv0 + 2, "经验不够升两级（%d -> %d）" % [lv0, lv1])
	_ok(picks == lv1 - lv0, "升级 %d 次却只给了 %d 次选牌" % [lv1 - lv0, picks])


## 进传送门：关数 +1、血量回满、敌人清空
func _check_portal_flow() -> void:
	var gd = _arena.get_node("GameDirector")
	var stage0: int = int(_prog.stage)
	var hp0: float = float(_prog.hp)
	_prog.hp = 1.0
	var alive0: int = int(_mgr.alive_count())
	gd.enter_portal()
	var stage1: int = int(_prog.stage)
	var hp1: float = float(_prog.hp)
	var alive1: int = int(_mgr.alive_count())
	print("㉔ 过门：关 %d -> %d，血 %.0f -> %.0f，敌人 %d -> %d" % [
		stage0, stage1, hp0, hp1, alive0, alive1])
	_ok(stage1 == stage0 + 1, "关数没加")
	_ok(hp1 > 50.0, "过门没回血")
	_ok(alive1 == 0, "过门没清场")


## 死亡 -> 结算面板
func _check_death_flow() -> void:
	if bool(_prog.is_dead):
		return
	_prog.shield = 0.0
	# 闪避可能吃掉这一下，所以循环打
	for i in range(60):
		if bool(_prog.is_dead):
			break
		_prog.shield = 0.0
		_prog.take_damage(1000000.0)
		await physics_frame
	print("㉕ 死亡：is_dead=%s，结算面板=%s" % [
		str(_prog.is_dead), str(_arena.get_node("ResultUI")._visible_now)])
	_ok(bool(_prog.is_dead), "打不死")
	_ok(bool(_arena.get_node("ResultUI")._visible_now), "死了没弹结算面板")
