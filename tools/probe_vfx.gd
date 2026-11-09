extends SceneTree
## 探针：特效总管能不能把爆炸和火球本体都带起来
##
## 跑法：
##   godot --headless --path . --script tools/probe_vfx.gd

## 渲染层：地形固定在第 1 层，角色在第 2 层。贴花的 cull_mask 必须只含地形。
const RenderLayers := preload("res://scripts/core/render_layers.gd")

## 特效总管的元素族下标。下面所有接口都带这个参数（现在只有火一族）。
const VFX := preload("res://特效/脚本/特效总管.gd")
const FIRE: int = VFX.Element.FIRE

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
		var b = _vfx._bursts[FIRE][0]
		print("\n约 2.9s 后爆炸 visible = %s（total_life=%.1f，应为 false）" % [
			str(b.visible), b.total_life])
		if b.visible:
			_fails.append("爆炸超过 total_life 还没收掉")

		print("\n连发 9 次炸弹，检查池轮转：")
		var seen: Array = []
		for i in range(9):
			_vfx.burst_impact(FIRE, Vector3(0.0, 3.0, float(i)), 1.0)
			seen.append(int(_vfx._burst_cursor[FIRE]))
		print("  cursor 轨迹 = %s（burst_pool=%d）" % [str(seen), _vfx.burst_pool])
		# 前面已经播过 1 次，cursor 从 1 起算，再加 9 次 -> (1+9) % burst_pool
		var want: int = (1 + 9) % _vfx.burst_pool
		if _vfx._burst_cursor[FIRE] != want:
			_fails.append("9 次之后 cursor = %d，应为 %d" % [_vfx._burst_cursor[FIRE], want])
		_report()
		return true
	return false


func _check_burst() -> void:
	print("\n===== 爆炸 =====")
	print("池内实例数 = %d" % _vfx._bursts[FIRE].size())
	if _vfx._bursts[FIRE].size() != _vfx.burst_pool:
		_fails.append("爆炸池 %d ≠ burst_pool %d" % [_vfx._bursts[FIRE].size(), _vfx.burst_pool])

	var b = _vfx._bursts[FIRE][0]
	if b.visible:
		_fails.append("爆炸还没播就可见了")

	var parts: Array = []
	_collect_particles(b, parts)
	print("根节点子层 = %d，粒子层合计 = %d" % [b.get_child_count(), parts.size()])
	for c in b.get_children():
		if c is GPUParticles3D:
			print("  - %s  amount=%d  lifetime=%.2fs" % [c.name, c.amount, c.lifetime])
		elif c is Decal:
			print("  - %s  (贴地贴花，Decal cull_mask=%d)" % [c.name, c.cull_mask])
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
		if not (pad is Decal):
			_fails.append("%s 不是 Decal，贴花会印到站在里面的敌人身上" % pad.name)
			continue
		print("  - %s  life=%.2fs  边长 %.2f→%.2f  透明度 %.2f→%.2f  cull_mask=%d  top_level=%s  子节点=%d" % [
			pad.name, float(pad.get("life")), float(pad.get("scale_start")),
			float(pad.get("scale_end")), float(pad.get("alpha_start")),
			float(pad.get("alpha_end")), pad.cull_mask, str(pad.top_level),
			pad.get_child_count()])
		# cull_mask 必须**只**含地形层。多含一层，那一层上的一切（敌人 / 玩家 / 飞剑）
		# 都会被印上焦痕 —— 这正是当初换掉投影着色器的唯一理由。
		if pad.cull_mask != RenderLayers.TERRAIN:
			_fails.append("%s 的 cull_mask=%d，应为 %d（只投地形层）" % [
				pad.name, pad.cull_mask, RenderLayers.TERRAIN])
		# 贴花是 top_level：不吃根节点的缩放，AABB 才不会被爆炸半径拉歪
		if not pad.top_level:
			_fails.append("%s 不是 top_level，AABB 会跟着爆炸半径被拉歪" % pad.name)
		if pad.texture_albedo == null:
			_fails.append("%s 没有 albedo 贴图，投出来是一片纯色方块" % pad.name)

	# Decal 没有 render_priority —— 叠在同一片地上的几块，先后由引擎按距离相机的远近排，
	# 相机一动顺序就可能翻。这条已经不可能靠配置钉死，所以不再断言，
	# 只在渲图里人眼确认"暗焦痕有没有把亮的那几层压掉"。
	print("贴花层序：Decal 无 render_priority，顺序由引擎按相机距离决定（不再断言）")
	if absf(float(b.total_life) - longest) > 0.01:
		_fails.append("total_life %.2f ≠ 最长寿命 %.2f" % [b.total_life, longest])

	var terrain: Node = _scene.get_node("TerraBrush")
	# 和游戏里一致：火球是在贴近地面的高度命中的，不是悬在五米高空炸
	var at := Vector3(1.0, float(terrain.getHeightAtPosition(1.0, 2.0, true)) + 0.3, 2.0)
	_vfx.burst_impact(FIRE, at, 2.4)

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

	# 尺寸 / 位置 / 透明度必须真的落在爆炸点上，否则投歪或者投小
	for pad in pads:
		var blast: float = 2.4
		# size 由 贴地贴花._apply() 写成 base_size * 半径 * 当前缩放，是**边长**不是半边
		var want: float = float(pad.get("base_size")) * blast * float(pad.get("scale_start"))
		var c: Vector3 = pad.global_position
		print("%s：AABB %.2f×%.2f×%.2f（水平应 %.2f）  中心=%s  透明度 %.2f  颜色=(%.2f,%.2f,%.2f)" % [
			pad.name, pad.size.x, pad.size.y, pad.size.z, want, str(c), pad.modulate.a,
			pad.modulate.r, pad.modulate.g, pad.modulate.b])
		if absf(pad.size.x - want) > 0.02:
			_fails.append("%s 边长 %.2f ≠ 期望 %.2f（爆炸半径没传进去）" % [pad.name, pad.size.x, want])
		if absf(pad.size.x - pad.size.z) > 0.02:
			_fails.append("%s 的 AABB 不是正方形 %.2f×%.2f，投出来会歪" % [
				pad.name, pad.size.x, pad.size.z])
		# AABB 得罩住脚下的地形：地表在爆炸点上下浮动不会超过 ±2m
		if pad.size.y < 3.0:
			_fails.append("%s 的 AABB 只有 %.1f m 高，罩不住起伏" % [pad.name, pad.size.y])
		# 中心 xz 必须对上爆炸点，y 必须是**地面高度**而不是爆炸点高度 ——
		# 贴花是从 AABB 里往上投的，中心压高一米，边缘就投不到地。
		var ground_y: float = float(terrain.getHeightAtPosition(at.x, at.z, true))
		if absf(c.x - at.x) > 0.01 or absf(c.z - at.z) > 0.01 or absf(c.y - ground_y) > 0.01:
			_fails.append("%s 的中心 %s 没落在 (%.2f, %.3f, %.2f) 这块地面上" % [
				pad.name, str(c), at.x, ground_y, at.z])
		if absf(pad.modulate.a - float(pad.get("alpha_start"))) > 0.01:
			_fails.append("%s 播放后透明度 %.2f ≠ alpha_start %.2f" % [
				pad.name, pad.modulate.a, float(pad.get("alpha_start"))])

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

	# 贴花是节点、位置在节点上，池子里 16 个爆炸天然互不影响。
	# 这里要验的是"每块贴花跟着自己那颗爆炸走" —— 曾经用材质 uniform 存坐标时，
	# 共用一份材质会让两处焦痕重合到一处，所以这条断言一直留着当回归网。
	var a0 := Vector3(10.0, 1.0, 10.0)
	var a1 := Vector3(-10.0, 1.0, -10.0)
	_vfx._bursts[FIRE][0].play(a0, 1.0)
	_vfx._bursts[FIRE][1].play(a1, 1.0)
	var b0 = _vfx._bursts[FIRE][0]
	var b1 = _vfx._bursts[FIRE][1]
	# 贴花的中心 y 是**地面高度**（爆发特效.play 里压平的），不是爆炸点高度
	var g0: float = float(terrain.getHeightAtPosition(a0.x, a0.z, true))
	var g1: float = float(terrain.getHeightAtPosition(a1.x, a1.z, true))
	var leaked: int = 0
	for pad in b0.pads:
		var c: Vector3 = pad.global_position
		if absf(c.x - a0.x) > 0.01 or absf(c.z - a0.z) > 0.01 or absf(c.y - g0) > 0.01:
			_fails.append("实例 0 的 %s 被实例 1 带走了：%s（应 (%.1f, %.3f, %.1f)）" % [
				pad.name, str(c), a0.x, g0, a0.z])
			leaked += 1
	for pad in b1.pads:
		var c: Vector3 = pad.global_position
		if absf(c.x - a1.x) > 0.01 or absf(c.z - a1.z) > 0.01 or absf(c.y - g1) > 0.01:
			_fails.append("实例 1 的 %s 位置不对：%s（应 (%.1f, %.3f, %.1f)）" % [
				pad.name, str(c), a1.x, g1, a1.z])
			leaked += 1
	print("\n池内隔离：实例0 贴花 4 块落在 (%.0f,%.3f,%.0f)，实例1 落在 (%.0f,%.3f,%.0f)，串位 %d 块" % [
		a0.x, g0, a0.z, a1.x, g1, a1.z, leaked])


func _collect_particles(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is GPUParticles3D:
			out.append(c)
		else:
			_collect_particles(c, out)


func _check_orb_scene() -> void:
	print("\n===== 火球本体（场景结构）=====")
	for c in _vfx._orbs[FIRE][0].get_children():
		print("  - %s  (%s)" % [c.name, c.get_class()])

	# 出场：半径 0.22 -> 整个场景缩到 0.22
	var at := Vector3(2.0, 4.0, -3.0)
	var idx: int = _vfx.orb_spawn(FIRE, at, 0.22, Vector3.FORWARD)
	var o = _vfx._orbs[FIRE][idx]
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
	_vfx.orb_move(FIRE, idx, moved)
	if o.global_position.distance_to(moved) > 0.001:
		_fails.append("orb_move 没把球挪过去")

	# 回收
	_vfx.orb_release(FIRE, idx)
	if o.visible:
		_fails.append("release 之后火球还可见")
	var still := 0
	for c in o.get_children():
		if c is GPUParticles3D and c.emitting:
			still += 1
	if still > 0:
		_fails.append("release 之后还有 %d 层在发射" % still)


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
	if not (bar is Decal):
		_fails.append("剑痕不是 Decal，敌人会被犁出一条金线")
		return
	var terrain: Node = _scene.get_node("TerraBrush")
	var want_mid: Vector3 = from + sdir * (length * 0.5)
	# 沿路径采地形：盒子必须罩住整段起伏，只压中点的话坡上会缺半截
	var lo: float = INF
	var hi: float = -INF
	for i in range(5):
		var q: Vector3 = from + sdir * (length * float(i) / 4.0)
		var gy: float = float(terrain.getHeightAtPosition(q.x, q.z, true))
		lo = minf(lo, gy)
		hi = maxf(hi, gy)
	var ax: Vector3 = bar.global_basis.x.normalized()
	var p: Vector3 = bar.global_position
	print("痕迹 中心=%s（应 xz=(%.1f,%.1f)）  长轴=%s  尺寸 长%.1f 高%.1f 宽%.2f（应 长%.1f 宽%.2f）  可见=%s" % [
		str(p), want_mid.x, want_mid.z, str(ax),
		bar.size.x, bar.size.y, bar.size.z, length, float(bar.get("width")), str(bar.visible)])
	if not bar.visible:
		_fails.append("scar_mark 之后痕迹不可见")
	if absf(p.x - want_mid.x) > 0.01 or absf(p.z - want_mid.z) > 0.01:
		_fails.append("痕迹中心 xz %s 没落在路径中点 (%.1f, %.1f)" % [str(p), want_mid.x, want_mid.z])
	# 贴图 U 轴走局部 +X，所以 +X 必须对准剑气方向，否则痕迹横着犁
	if ax.distance_to(sdir) > 0.01:
		_fails.append("痕迹长轴 %s ≠ 剑气方向 %s" % [str(ax), str(sdir)])
	if absf(bar.size.x - length) > 0.05:
		_fails.append("痕迹长度 %.2f ≠ %.2f" % [bar.size.x, length])
	if absf(bar.size.z - float(bar.get("width"))) > 0.01:
		_fails.append("痕迹宽度 %.2f ≠ width %.2f" % [bar.size.z, float(bar.get("width"))])
	# 盒子得真的罩住这段地形（上下都要盖过实测高度）
	if p.y - bar.size.y * 0.5 > lo + 0.01 or p.y + bar.size.y * 0.5 < hi - 0.01:
		_fails.append("痕迹盒子 [%.2f, %.2f] 没罩住地形 [%.2f, %.2f]" % [
			p.y - bar.size.y * 0.5, p.y + bar.size.y * 0.5, lo, hi])
	# 盒子上下边缘的淡出必须关掉，否则跨起伏的那一头会淡没
	if bar.upper_fade > 0.001 or bar.lower_fade > 0.001:
		_fails.append("痕迹盒子的上下淡出没关（%.2f / %.2f），跨起伏会缺一截" % [
			bar.upper_fade, bar.lower_fade])
	if bar.cull_mask != RenderLayers.TERRAIN:
		_fails.append("痕迹 cull_mask=%d，应为 %d（只投地形层）" % [bar.cull_mask, RenderLayers.TERRAIN])


func _check_orb_alloc() -> void:
	print("\n===== 火球槽位分配 =====")
	print("orb_capacity() = %d，orb_pool = %d，空闲 = %d" % [
		_vfx.orb_capacity(FIRE), _vfx.orb_pool, _vfx._orb_free[FIRE].size()])
	if _vfx.orb_capacity(FIRE) != _vfx.orb_pool:
		_fails.append("orb_capacity %d ≠ orb_pool %d" % [_vfx.orb_capacity(FIRE), _vfx.orb_pool])

	# 一次性占满池子，槽位不能重复
	var taken: Array = []
	for i in range(_vfx.orb_capacity(FIRE)):
		taken.append(_vfx.orb_spawn(FIRE, Vector3(float(i), 0.0, 0.0), 0.3, Vector3.FORWARD))
	print("占满 %d 个 -> 槽位 %s" % [taken.size(), str(taken)])
	var uniq: Array = taken.duplicate()
	uniq.sort()
	var dup := false
	for i in range(1, uniq.size()):
		if uniq[i] == uniq[i - 1]:
			dup = true
	if dup:
		_fails.append("槽位发出去了重复的号：%s" % str(taken))
	if _vfx._orb_free[FIRE].size() != 0:
		_fails.append("占满后空闲栈还剩 %d，应为 0" % _vfx._orb_free[FIRE].size())

	# 全部还回去
	for idx in taken:
		_vfx.orb_release(FIRE, idx)
	print("全部释放后空闲 = %d" % _vfx._orb_free[FIRE].size())
	if _vfx._orb_free[FIRE].size() != _vfx.orb_capacity(FIRE):
		_fails.append("释放后空闲 %d ≠ %d" % [_vfx._orb_free[FIRE].size(), _vfx.orb_capacity(FIRE)])

	# 还回去的槽位必须能再借出来
	var again: int = _vfx.orb_spawn(FIRE, Vector3.ZERO, 0.22, Vector3.FORWARD)
	_vfx.orb_release(FIRE, again)
	if _vfx._orb_free[FIRE].size() != _vfx.orb_capacity(FIRE):
		_fails.append("再借再还之后槽位丢了")


func _check_weapon_link() -> void:
	print("\n===== 武器 ↔ 特效 槽位对齐 =====")
	var w = _scene.get_node("WeaponSystem")
	print("武器槽位表 = %d，特效槽位 = %d" % [w._orb_pool.size(), _vfx.orb_capacity(FIRE)])
	if w._orb_pool.size() != _vfx.orb_capacity(FIRE):
		_fails.append("武器槽位 %d ≠ 特效槽位 %d" % [w._orb_pool.size(), _vfx.orb_capacity(FIRE)])


func _report() -> void:
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("✗ " + f)
