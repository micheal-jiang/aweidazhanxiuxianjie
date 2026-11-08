extends SceneTree
## 探针：特效总管能不能把爆炸和火球本体都带起来
##
## 跑法：
##   godot --headless --path . --script tools/probe_vfx.gd

## 贴地贴花必须用这个着色器：只有它会从深度缓冲还原地表位置，
## 换成 风格化.gdshader 就又回到"自己算高度"，坡上会出现缺口。
const PROJ_SHADER := "res://特效/着色器/贴地投影.gdshader"

var _scene: Node = null
var _vfx: Node3D = null
var _t: float = 0.0
var _stage: int = 0
var _fails: Array[String] = []


func _process(delta: float) -> bool:
	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_vfx = _scene.get_node("VFX")
		_scene.get_node("SpawnDirector").set_physics_process(false)
		return false

	_t += delta

	if _stage == 0 and _t > 0.5:
		_stage = 1
		_check_burst()
		_check_orb_scene()
		_check_sword_scar()
		_check_orb_alloc()
		_check_weapon_link()

	elif _stage == 1 and _t > 3.4:
		_stage = 2
		var b = _vfx._bursts[0]
		print("\n约 2.9s 后爆炸 visible = %s（total_life=%.1f，应为 false）" % [
			str(b.visible), b.total_life])
		if b.visible:
			_fails.append("爆炸超过 total_life 还没收掉")

		print("\n连发 9 次炸弹，检查池轮转：")
		var seen: Array = []
		for i in range(9):
			_vfx.fireball_impact(Vector3(0.0, 3.0, float(i)), 1.0)
			seen.append(int(_vfx._burst_cursor))
		print("  cursor 轨迹 = %s（burst_pool=%d）" % [str(seen), _vfx.burst_pool])
		# 前面已经播过 1 次，cursor 从 1 起算，再加 9 次 -> (1+9) % burst_pool
		var want: int = (1 + 9) % _vfx.burst_pool
		if _vfx._burst_cursor != want:
			_fails.append("9 次之后 cursor = %d，应为 %d" % [_vfx._burst_cursor, want])
		_report()
		return true
	return false


func _check_burst() -> void:
	print("\n===== 爆炸 =====")
	print("池内实例数 = %d" % _vfx._bursts.size())
	if _vfx._bursts.size() != _vfx.burst_pool:
		_fails.append("爆炸池 %d ≠ burst_pool %d" % [_vfx._bursts.size(), _vfx.burst_pool])

	var b = _vfx._bursts[0]
	if b.visible:
		_fails.append("爆炸还没播就可见了")

	var parts: Array = []
	_collect_particles(b, parts)
	print("根节点子层 = %d，粒子层合计 = %d" % [b.get_child_count(), parts.size()])
	for c in b.get_children():
		if c is GPUParticles3D:
			print("  - %s  amount=%d  lifetime=%.2fs" % [c.name, c.amount, c.lifetime])
		elif c is MeshInstance3D:
			print("  - %s  (贴地贴花，深度投影)" % c.name)
		else:
			for g in c.get_children():
				if g is GPUParticles3D:
					print("  - %s/%s  amount=%d  lifetime=%.2fs" % [
						c.name, g.name, g.amount, g.lifetime])
				else:
					print("  - %s/%s  (%s)" % [c.name, g.name, g.get_class()])

	# 时长最久的那层决定 total_life，短了会被中途掐掉。
	# 贴地贴片不是粒子，时长在节点自己的 life 上，得一起算进来。
	var longest: float = 0.0
	for p in parts:
		longest = maxf(longest, p.lifetime)
	# 贴片不是靠节点名认出来的，是场景里显式填进 pads 数组的（爆发特效.gd 的 @export）
	var pads: Array = []
	for c in b.pads:
		pads.append(c)
		longest = maxf(longest, float(c.get("life")))
	print("粒子层 %d，贴地贴片 %d，最长寿命 = %.2fs，total_life = %.2fs" % [
		parts.size(), pads.size(), longest, b.total_life])
	if pads.size() < 1:
		_fails.append("pads 数组是空的，地面不会留下任何痕迹")
	for pad in pads:
		var pm := pad.material_override as ShaderMaterial
		if pm == null:
			_fails.append("%s 的材质不是 ShaderMaterial，投影画不出来" % pad.name)
			continue
		if pm.shader == null or pm.shader.resource_path != PROJ_SHADER:
			_fails.append("%s 用的不是投影着色器，贴到起伏地形上就会有缺口" % pad.name)
		print("  - %s  life=%.2fs  边长 %.2f→%.2f  透明度 %.2f→%.2f  绘制顺序=%d  top_level=%s  网格=%s" % [
			pad.name, float(pad.get("life")), float(pad.get("scale_start")),
			float(pad.get("scale_end")), float(pad.get("alpha_start")),
			float(pad.get("alpha_end")), pm.render_priority, str(pad.top_level),
			pad.mesh.get_class()])
		# 贴花是 top_level：不吃根节点的缩放，盒子才不会被竖直方向拉长
		if not pad.top_level:
			_fails.append("%s 不是 top_level，盒子会跟着爆炸半径被拉长" % pad.name)
		if not (pad.mesh is BoxMesh):
			_fails.append("%s 的网格不是盒子，没有能罩住投影范围的壳" % pad.name)

	# 四块贴花投的是同一片地，深度排不出谁在上 —— 绘制顺序必须是人定的、互不相同，
	# 否则"全不透明的黑焦痕"随时可能被排到后面，把上面几层一起盖掉
	var orders: Array = []
	var by_name := {}
	for pad in pads:
		var pr: int = (pad.material_override as ShaderMaterial).render_priority
		orders.append(pr)
		by_name[pad.name] = pr
	print("绘制顺序 = %s（大到小：冲击环应最高，焦痕暗应最低）" % str(orders))
	if _uniq(orders).size() != orders.size():
		_fails.append("贴花绘制顺序有重复：%s，先后不确定，黑焦痕会随机盖掉上面几层" % str(orders))
	if by_name.has("焦痕暗") and by_name.has("冲击环"):
		if by_name["焦痕暗"] != orders.min():
			_fails.append("焦痕暗的绘制顺序不是最低，会把别的层盖掉")
		if by_name["冲击环"] != orders.max():
			_fails.append("冲击环的绘制顺序不是最高，会被焦痕盖住")
	if absf(float(b.total_life) - longest) > 0.01:
		_fails.append("total_life %.2f ≠ 最长寿命 %.2f" % [b.total_life, longest])

	var terrain: Node = _scene.get_node("TerraBrush")
	# 和游戏里一致：火球是在贴近地面的高度命中的，不是悬在五米高空炸
	var at := Vector3(1.0, float(terrain.getHeightAtPosition(1.0, 2.0, true)) + 0.3, 2.0)
	_vfx.fireball_impact(at, 2.4)

	var emitting := 0
	for p in parts:
		if p.emitting:
			emitting += 1
	print("播放后 visible = %s  位置 = %s  缩放 = %.2f  发射中的层 = %d/%d" % [
		str(b.visible), str(b.global_position), b.scale.x, emitting, parts.size()])
	if not b.visible:
		_fails.append("爆炸播放后仍然不可见")
	if emitting != parts.size():
		_fails.append("爆炸只有 %d/%d 层在发射" % [emitting, parts.size()])
	if absf(b.scale.x - 2.4) > 0.01:
		_fails.append("爆炸缩放 %.2f ≠ 传入半径 2.4" % b.scale.x)
	if b.global_position.distance_to(at) > 0.01:
		_fails.append("爆炸位置没对上")

	# 投影参数必须真的落在爆炸点上、边长对得上，否则投歪或者投小
	for pad in pads:
		var blast: float = 2.4
		var pm := pad.material_override as ShaderMaterial
		var want_half: float = float(pad.get("base_size")) * blast * float(pad.get("scale_start")) * 0.5
		var half_len: float = float(pm.get_shader_parameter("half_len"))
		var half_wid: float = float(pm.get_shader_parameter("half_wid"))
		var pdir: Vector2 = pm.get_shader_parameter("dir")
		var c: Vector3 = pm.get_shader_parameter("center")
		var tint: Color = pm.get_shader_parameter("tint")
		print("%s：半边长 %.2f/%.2f m（应 %.2f）  dir=%s  盒子 %.1f×%.1f×%.1f  center=%s（应 %s）  透明度 %.2f" % [
			pad.name, half_len, half_wid, want_half, str(pdir),
			pad.scale.x, pad.scale.y, pad.scale.z, str(c), str(at), tint.a])
		if absf(half_len - want_half) > 0.01 or absf(half_wid - want_half) > 0.01:
			_fails.append("%s 半边长 %.2f/%.2f ≠ 期望 %.2f（贴花是 top_level，拿不到根节点的 scale）" % [
				pad.name, half_len, half_wid, want_half])
		if pdir.distance_to(Vector2(1.0, 0.0)) > 0.001:
			_fails.append("%s 的投影朝向 %s 不是 +X，方贴花会跟着歪" % [pad.name, str(pdir)])
		if absf(pad.scale.x - want_half * 2.0) > 0.02:
			_fails.append("%s 盒子水平尺寸 %.2f ≠ 投影范围 %.2f" % [
				pad.name, pad.scale.x, want_half * 2.0])
		# 盒子得罩住脚下的地形：地表在爆炸点上下浮动不会超过 ±4m
		if absf(pad.scale.y - 8.0) > 0.01:
			_fails.append("%s 盒子高度 %.1f ≠ 8，可能罩不住起伏" % [pad.name, pad.scale.y])
		if c.distance_to(at) > 0.01:
			_fails.append("%s 的投影中心没对上爆炸点：%s ≠ %s" % [pad.name, str(c), str(at)])
		if absf(tint.a - float(pad.get("alpha_start"))) > 0.01:
			_fails.append("%s 播放后透明度 %.2f ≠ alpha_start %.2f" % [
				pad.name, tint.a, float(pad.get("alpha_start"))])

	# 火光必须在开场打亮，否则命中那一下完全没有环境反应。
	# 它也是场景里显式填进 flash 字段的，不靠 $火光 这个节点名。
	var lamp: OmniLight3D = b.flash
	if lamp == null:
		_fails.append("flash 字段是空的，命中不会照亮环境")
	else:
		print("火光：energy=%.1f  range=%.1f  visible=%s" % [
			lamp.light_energy, lamp.omni_range, str(lamp.visible)])
		if lamp.light_energy <= 0.0 or not lamp.visible:
			_fails.append("命中瞬间火光没亮")

	# 投影中心是着色器 uniform（以前是节点坐标，天然互不影响）。
	# 材质没做成 resource_local_to_scene 的话，池子里 16 个爆炸会共用同一份，
	# 第二发的 center 会把第一发拽到自己那儿 —— 两处焦痕重合在一处。
	var a0 := Vector3(10.0, 1.0, 10.0)
	var a1 := Vector3(-10.0, 1.0, -10.0)
	_vfx._bursts[0].play(a0, 1.0)
	_vfx._bursts[1].play(a1, 1.0)
	var c0: Vector3 = (_vfx._bursts[0].get_node("焦痕暗").material_override as ShaderMaterial).get_shader_parameter("center")
	var c1: Vector3 = (_vfx._bursts[1].get_node("焦痕暗").material_override as ShaderMaterial).get_shader_parameter("center")
	print("\n材质隔离：实例0 center=%s（应 %s）  实例1 center=%s（应 %s）" % [
		str(c0), str(a0), str(c1), str(a1)])
	if c0.distance_to(a0) > 0.01:
		_fails.append("实例 0 的投影中心被实例 1 带走了：%s" % str(c0))
	if c1.distance_to(a1) > 0.01:
		_fails.append("实例 1 的投影中心不对：%s" % str(c1))


func _collect_particles(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is GPUParticles3D:
			out.append(c)
		else:
			_collect_particles(c, out)


func _check_orb_scene() -> void:
	print("\n===== 火球本体（场景结构）=====")
	for c in _vfx._orbs[0].get_children():
		print("  - %s  (%s)" % [c.name, c.get_class()])

	# 出场：半径 0.22 -> 整个场景缩到 0.22
	var at := Vector3(2.0, 4.0, -3.0)
	var idx: int = _vfx.fireball_spawn(at, 0.22)
	var o = _vfx._orbs[idx]
	print("\nspawn -> 槽位 %d  子节点 %d  位置 = %s  缩放 = %.3f" % [
		idx, o.get_child_count(), str(o.global_position), o.scale.x])
	if not o.visible:
		_fails.append("spawn 之后火球不可见")
	if absf(o.scale.x - 0.22) > 0.0001:
		_fails.append("火球缩放 %.3f ≠ 半径 0.22" % o.scale.x)
	if o.global_position.distance_to(at) > 0.001:
		_fails.append("火球位置没对上")

	# 内核/火焰壳的实际世界半径 = 网格半径 × 缩放
	var core = o.get_node("内核")
	var shell = o.get_node("火焰壳")
	print("内核网格半径 = %.2f -> 世界 %.3f；火焰壳 %.2f -> 世界 %.3f" % [
		core.mesh.radius, core.mesh.radius * o.scale.x,
		shell.mesh.radius, shell.mesh.radius * o.scale.x])
	if core.mesh.radius * o.scale.x >= shell.mesh.radius * o.scale.x:
		_fails.append("内核没有比火焰壳小，火焰探不出来")
	if absf(core.mesh.radius * o.scale.x - 0.176) > 0.002:
		_fails.append("内核世界半径 %.3f ≠ 0.176" % (core.mesh.radius * o.scale.x))

	# 火焰壳必须真的挂上了着色器和两张贴图，否则就是一颗纯色圆球
	var mat = shell.material_override
	if not (mat is ShaderMaterial):
		_fails.append("火焰壳不是 ShaderMaterial")
	else:
		var flow_a = mat.get_shader_parameter("flow_a")
		var flow_b = mat.get_shader_parameter("flow_b")
		print("火焰壳 material = %s；flow_a/b = %s / %s" % [
			mat.shader.resource_path.get_file(), str(flow_a), str(flow_b)])
		if flow_a == null or flow_b == null:
			_fails.append("火焰壳贴图参数是 null")

	# 拖尾：GPUTrail3D 拉带子，要求脚本、长度、贴图都真配上了
	var trail = o.get_node("拖尾")
	print("拖尾：%s  amount=%d  length=%d  emitting=%s" % [
		trail.get_script().resource_path.get_file(), trail.amount, trail.length, str(trail.emitting)])
	if not trail.emitting:
		_fails.append("拖尾没在发射")
	if trail.amount != trail.length:
		_fails.append("拖尾 amount %d ≠ length %d" % [trail.amount, trail.length])
	if trail.draw_pass_1 == null or trail.draw_pass_1.material == null:
		_fails.append("拖尾没有 draw_pass 材质")
	elif trail.draw_pass_1.material.get_shader_parameter("tex") == null:
		_fails.append("拖尾没配贴图")

	# 火星：留痕粒子，必须用世界坐标，否则会粘在球上跟着走
	var embers = o.get_node("火星")
	print("火星：emitting=%s  amount=%d  local_coords=%s" % [
		str(embers.emitting), embers.amount, str(embers.local_coords)])
	if not embers.emitting:
		_fails.append("火星没在发射")
	if embers.local_coords:
		_fails.append("火星用了局部坐标，会粘在球上跟着走")

	# 火光：整颗球是自发光体，不照亮环境的话贴地飞过地面毫无反应
	var lamp = o.get_node_or_null("火光")
	if lamp == null:
		_fails.append("没有火光节点，火球不会照亮环境")
	else:
		print("火光：energy=%.1f  range=%.1f  阴影=%s" % [
			lamp.light_energy, lamp.omni_range, str(lamp.shadow_enabled)])
		if lamp.light_energy <= 0.0:
			_fails.append("火光能量为 0")
		if absf(lamp.omni_range - 7.5) > 0.01:
			_fails.append("火光范围 %.1f ≠ 7.5" % lamp.omni_range)
		if lamp.shadow_enabled:
			_fails.append("火光开了阴影：16 个池化实例等于 16 张阴影图")

	# 挪位置
	var moved := Vector3(5.0, 1.0, 6.0)
	_vfx.fireball_move(idx, moved)
	if o.global_position.distance_to(moved) > 0.001:
		_fails.append("fireball_move 没把球挪过去")

	# 回收
	_vfx.fireball_release(idx)
	if o.visible:
		_fails.append("release 之后火球还可见")
	var still := 0
	for c in o.get_children():
		if c is GPUParticles3D and c.emitting:
			still += 1
	if still > 0:
		_fails.append("release 之后还有 %d 层在发射" % still)


## 飞剑和剑气痕迹现在都在特效层。武器侧只应剩飞行数据 + 一个整数槽位号。
func _check_sword_scar() -> void:
	print("\n===== 飞剑本体（特效槽位）=====")
	var w = _scene.get_node("WeaponSystem")
	print("特效飞剑槽位 = %d（sword_pool=%d），武器侧槽位 = %d" % [
		_vfx.sword_capacity(), _vfx.sword_pool, w._proj_pool.size()])
	if _vfx.sword_capacity() != _vfx.sword_pool:
		_fails.append("sword_capacity %d ≠ sword_pool %d" % [
			_vfx.sword_capacity(), _vfx.sword_pool])
	if w._proj_pool.size() != _vfx.sword_capacity():
		_fails.append("武器飞剑槽位 %d ≠ 特效飞剑槽位 %d" % [
			w._proj_pool.size(), _vfx.sword_capacity()])
	# 武器侧不该再自己建网格 / 材质
	if w.get("_sword_mesh") != null or w.get("_sword_mat") != null or w.get("_fx_root") != null:
		_fails.append("武器系统里还留着飞剑视觉的旧字段")

	var at := Vector3(3.0, 2.0, -4.0)
	var dir := Vector3(1.0, 0.0, 1.0).normalized()
	var idx: int = _vfx.sword_spawn(at, dir)
	var s = _vfx._swords[idx]
	print("spawn -> 槽位 %d  位置 = %s  可见 = %s" % [
		idx, str(s.global_position), str(s.visible)])
	if not s.visible:
		_fails.append("sword_spawn 之后剑不可见")
	if s.global_position.distance_to(at) > 0.001:
		_fails.append("剑没摆到出鞘点")
	# 剑身长轴是局部 -Z，必须对准飞行方向，否则剑是横着飞的
	var nose: Vector3 = -s.global_basis.z
	if nose.distance_to(dir) > 0.01:
		_fails.append("剑的朝向 %s ≠ 飞行方向 %s" % [str(nose), str(dir)])

	var moved := at + dir * 5.0
	_vfx.sword_move(idx, moved)
	if s.global_position.distance_to(moved) > 0.001:
		_fails.append("sword_move 没把剑挪过去")
	_vfx.sword_release(idx)
	if s.visible:
		_fails.append("sword_release 之后剑还可见")

	# 武器侧那条链路：出鞘 -> 逐帧推进 -> 飞完还槽位。以前是直接改节点，现在是借还槽位号。
	var before: int = _vfx._sword_free.size()
	w._launch(Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 10.0), Vector3(0.0, 0.0, 1.0), 0.0)
	w._update_projectiles(0.05)
	var flying: Dictionary = w._proj_active[w._proj_active.size() - 1]
	print("武器出鞘 -> fx 槽位 = %d（应 >= 0），剩余 %.2f m" % [
		int(flying["fx"]), float(flying["remain"])])
	if int(flying["fx"]) < 0:
		_fails.append("武器发射后没有向特效总管借到飞剑槽位")
	if _vfx._sword_free.size() != before - 1:
		_fails.append("借了槽位但特效总管空闲数没减：%d -> %d" % [
			before, _vfx._sword_free.size()])
	w._update_projectiles(10.0)
	if _vfx._sword_free.size() != before:
		_fails.append("飞完之后槽位没还回来：%d ≠ %d" % [
			_vfx._sword_free.size(), before])

	print("\n===== 剑气痕迹 =====")
	print("痕迹槽位 = %d（scar_pool=%d）" % [_vfx._scars.size(), _vfx.scar_pool])
	if _vfx._scars.size() != _vfx.scar_pool:
		_fails.append("痕迹槽位 %d ≠ scar_pool %d" % [_vfx._scars.size(), _vfx.scar_pool])

	var from := Vector3(1.0, 1.5, 2.0)
	var sdir := Vector3(0.0, 0.0, -1.0)
	var length: float = 12.0
	_vfx.scar_mark(from, sdir, length)
	var bar = _vfx._scars[0]
	var bm: ShaderMaterial = bar.material_override
	if bm == null or bm.shader == null or bm.shader.resource_path != PROJ_SHADER:
		_fails.append("剑痕用的不是投影着色器，坡上会断成几截")
	else:
		var c: Vector3 = bm.get_shader_parameter("center")
		var bd: Vector2 = bm.get_shader_parameter("dir")
		var hl: float = bm.get_shader_parameter("half_len")
		var hw: float = bm.get_shader_parameter("half_wid")
		var want_c: Vector3 = from + sdir * (length * 0.5)
		print("痕迹 中心=%s（应 %s）  dir=%s  半长 %.2f（应 %.2f）  半宽 %.3f  盒子 %.1f×%.1f×%.1f  可见=%s" % [
			str(c), str(want_c), str(bd), hl, length * 0.5, hw,
			bar.scale.x, bar.scale.y, bar.scale.z, str(bar.visible)])
		if not bar.visible:
			_fails.append("scar_mark 之后痕迹不可见")
		if c.distance_to(want_c) > 0.01:
			_fails.append("痕迹中心 %s ≠ %s" % [str(c), str(want_c)])
		if bd.distance_to(Vector2(0.0, -1.0)) > 0.001:
			_fails.append("痕迹朝向 %s 不对" % str(bd))
		if absf(hl - length * 0.5) > 0.01:
			_fails.append("痕迹半长 %.2f ≠ %.2f" % [hl, length * 0.5])
		# 盒子局部 Z = 长度方向，必须真的罩住整条带子
		if absf(bar.scale.z - length) > 0.05:
			_fails.append("痕迹盒子长度 %.2f ≠ %.2f" % [bar.scale.z, length])
		if absf(bar.scale.y - 24.0) > 0.05:
			_fails.append("痕迹盒子高度 %.2f ≠ 24" % bar.scale.y)


func _check_orb_alloc() -> void:
	print("\n===== 火球槽位分配 =====")
	print("orb_capacity() = %d，orb_pool = %d，空闲 = %d" % [
		_vfx.orb_capacity(), _vfx.orb_pool, _vfx._orb_free.size()])
	if _vfx.orb_capacity() != _vfx.orb_pool:
		_fails.append("orb_capacity %d ≠ orb_pool %d" % [_vfx.orb_capacity(), _vfx.orb_pool])

	# 一次性占满池子，槽位不能重复
	var taken: Array = []
	for i in range(_vfx.orb_capacity()):
		taken.append(_vfx.fireball_spawn(Vector3(float(i), 0.0, 0.0), 0.3))
	print("占满 %d 个 -> 槽位 %s" % [taken.size(), str(taken)])
	var uniq: Array = taken.duplicate()
	uniq.sort()
	var dup := false
	for i in range(1, uniq.size()):
		if uniq[i] == uniq[i - 1]:
			dup = true
	if dup:
		_fails.append("槽位发出去了重复的号：%s" % str(taken))
	if _vfx._orb_free.size() != 0:
		_fails.append("占满后空闲栈还剩 %d，应为 0" % _vfx._orb_free.size())

	# 全部还回去
	for idx in taken:
		_vfx.fireball_release(idx)
	print("全部释放后空闲 = %d" % _vfx._orb_free.size())
	if _vfx._orb_free.size() != _vfx.orb_capacity():
		_fails.append("释放后空闲 %d ≠ %d" % [_vfx._orb_free.size(), _vfx.orb_capacity()])

	# 还回去的槽位必须能再借出来
	var again: int = _vfx.fireball_spawn(Vector3.ZERO, 0.22)
	_vfx.fireball_release(again)
	if _vfx._orb_free.size() != _vfx.orb_capacity():
		_fails.append("再借再还之后槽位丢了")


func _check_weapon_link() -> void:
	print("\n===== 武器 ↔ 特效 槽位对齐 =====")
	var w = _scene.get_node("WeaponSystem")
	print("武器槽位表 = %d，特效槽位 = %d" % [w._orb_pool.size(), _vfx.orb_capacity()])
	if w._orb_pool.size() != _vfx.orb_capacity():
		_fails.append("武器槽位 %d ≠ 特效槽位 %d" % [w._orb_pool.size(), _vfx.orb_capacity()])


func _uniq(a: Array) -> Array:
	var out: Array = []
	for v in a:
		if not out.has(v):
			out.append(v)
	return out


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
