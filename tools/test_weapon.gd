extends SceneTree
## 单武器测试：装备指定武器，跑一段时间统计出手/伤害/击杀，并截图
## 用法：改 TEST_SECONDS 或场景里的 test_weapon 字段
const SCENE := "res://scenes/levels/沙漠.tscn"
## 要测哪把武器，填 id；空 = 跟随角色
const TEST_WEAPON := &"firestaff"
const WARMUP := 180        # 先让敌人靠近
const TEST_SECONDS := 8.0

func _init():
	_run()

func _run() -> void:
	var a: Node = load(SCENE).instantiate()
	root.add_child(a)
	await process_frame
	if TEST_WEAPON != &"":
		a.select_ui.selected_weapon = TEST_WEAPON
	a.select_ui._on_pick("sir_oofie")

	var ws: Node = a.get_node("WeaponSystem")
	var mgr: Node = a.get_node("EnemyManager")
	var events: Node = a.get_node("CombatEvents")

	# ⚠️ 必须用数组计数：GDScript 的 lambda 捕获 int 是**值捕获**，
	# `fired += 1` 改的是闭包里的副本，外面的变量永远是 0。
	var fired := [0]
	events.weapon_fired.connect(func(_id, _pos, _dir): fired[0] += 1)

	var kills := [0]
	mgr.enemy_died.connect(func(_pos, _elite): kills[0] += 1)

	print("[测试] 武器 = %s" % str(ws.owned()[0] if ws.owned().size() > 0 else "无"))

	for i in range(WARMUP):
		await process_frame
	var hp0: float = mgr.total_hp() if mgr.has_method("total_hp") else 0.0
	var alive0: int = mgr.alive_count()

	var frames := int(TEST_SECONDS * 60.0)
	var t := 0.0
	for i in range(frames):
		await physics_frame
		t += 1.0 / 60.0
		if i == int(frames * 0.5):
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://tools/_weapon_test.png")

	var hp1: float = mgr.total_hp() if mgr.has_method("total_hp") else 0.0
	print("[测试] %.1f 秒内：" % TEST_SECONDS)
	print("  出手次数 = %d（期望约 %.0f）" % [fired[0], TEST_SECONDS / 0.5])
	print("  敌人活着 %d -> %d，击杀 %d" % [alive0, mgr.alive_count(), kills[0]])
	if hp0 > 0.0:
		print("  敌人总血量 %.0f -> %.0f（掉 %.0f）" % [hp0, hp1, hp0 - hp1])
	quit()
