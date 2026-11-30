extends Node3D
## 竞技场总装：把场景里挂好的各系统串起来。
##
## ⚠️ 本脚本**不创建任何节点**（CombatContext 是纯数据对象，不是节点）。
## 所有可见节点都在 arena.tscn 里，编辑器里能直接看到、参数也能直接改。
## 这里只做三件事：取引用 / 依赖注入 / 连信号。
##
## 分层：
##   CombatContext  武器与道具共享的只读上下文（属性表 + 各系统引用）
##   WeaponSystem   武器槽，装 / 升级
##   DamageSystem   唯一伤害入口，发事件给 CombatEvents
##   CombatEvents   事件总线（道具以后订阅它）

@onready var player: Node3D = $Player
@onready var progression: Progression = $Progression
@onready var mgr: Node3D = $EnemyManager
## 地形放在 arena 根节点：它是**碰撞代理**，不是美术资产。
## 视觉地面由 Landscape（场景 mesh）负责，TerraBrush 只提供高度查询和碰撞。
## 换地图只换 Landscape，地形跟着换高度图。
@onready var terrain: Node = $TerraBrush
@onready var damage_sys: DamageSystem = $DamageSystem
@onready var events: CombatEvents = $CombatEvents
@onready var popup: CanvasLayer = $DamagePopup
@onready var pickups: Node3D = $PickupManager
@onready var director: Node = $SpawnDirector
@onready var weapons: WeaponSystem = $WeaponSystem
@onready var items: ItemSystem = $ItemSystem
@onready var chests: ChestManager = $ChestManager
@onready var shrines: ShrineManager = $ShrineManager
@onready var select_ui: CharacterSelect = $CharacterSelect
@onready var jars: JarManager = $JarManager
@onready var impact: ImpactLines = $ImpactLines
@onready var hurt_flash: HurtFlash = $HurtFlash
@onready var sfx: Sfx = $Sfx
@onready var vfx: Node3D = $VFX
@onready var terrain_edit: Node = $TerrainEdit
@onready var terrain_edit_keys: Node = $TerrainEditKeys
@onready var game_director: Node = $GameDirector
@onready var boss_manager: BossManager = $BossManager
@onready var portal: Node3D = $Portal
@onready var hud: CanvasLayer = $HUD
@onready var upgrade_ui: CanvasLayer = $UpgradeUI
@onready var result_ui: CanvasLayer = $ResultUI

## 开局角色。改这里 = 换一个角色重开（角色选择菜单以后再做）。
@export var character_id: String = "sir_oofie"


const CHARACTER_DIR: String = "res://config/characters"


func _ready() -> void:
	_wire()
	# 出生点按地形高度算 —— 不能靠场景里写死的 y，地形一改就悬空
	player.snap_to_ground()
	# 宝箱/神龛要按玩家脚下的地形落位，所以必须排在 snap 之后
	chests.place_all()
	shrines.place_all()
	# 选角期间冻住全场：玩家、进度、刷怪一起停。
	# 开局那只精英已经刷出来了，它会站着不动 —— 停着比清掉再刷一次简单，也不会漏。
	select_ui.picked.connect(_on_character_picked)
	get_tree().paused = true


## 选定角色：应用被动 + 起始武器 + 回满血，然后开打。
func _on_character_picked(id: String) -> void:
	character_id = id
	# 选角界面选了测试武器 = 进入测试模式：只出该武器的词条，书卷/其他武器关闭
	progression.test_mode = select_ui.selected_weapon != &""
	_apply_character()
	game_director.start_match()
	# 环境音和 BGM 都从"选完人"这一刻开始 —— 选角界面是静的
	if _ambience != null and not _ambience.playing:
		_ambience.play()
	if _bgm != null and not _bgm.playing:
		_bgm.play()
	# 开局提示：这两个交互没有按键说明的话没人会发现
	hud.announce("E 开金箱 · 站进蓝圈充能")


## 石头密度。改这两个数就能在场景里调，不用碰代码。
## 分布形状改不了 —— 那个在 terrainBrush相关/Object_0_0_{1,2}.res 两张图里。
@export_group("装饰 - 石头")
## 大石头数量（带碰撞，能站上去）。0 = 不生成
@export_range(0, 1200, 5) var rock_big_count: int = 20
## 小碎石数量（纯视觉，MultiMesh）。0 = 不生成
@export_range(0, 8000, 100) var rock_small_count: int = 900
## 改这个数会重新随机分布（同一个数每次进游戏都一样）
@export var rock_seed: int = 0

## 环境音：循环播放的底噪。和 Sfx 分开 —— 那个是一次性音效池，塞循环会冲突。
## ⚠️ 素材本身的 mean 已经只有 -24dB（风声就是轻），
##    这里再减 24 等于双重衰减到 -48dB，完全听不见。
##    所以这里只做很轻的压制（-3dB），响度由素材自己决定。
const AMBIENCE_DB: float = -3.0
const AMBIENCE_PATH: String = "res://特效/环境音/desert_wind.ogg"

var _ambience: AudioStreamPlayer = null

## BGM：和环境音一样是循环，但音量和用途不同 ——
## 环境音是"地点"，BGM 是"情绪"。BGM 压在所有音效之下。
const BGM_PATH: String = "res://特效/bgm/bgm_desert.ogg"
## 素材 mean 约 -18dB，这里只做 -2dB 微调
const BGM_DB: float = -2.0

var _bgm: AudioStreamPlayer = null


func _setup_ambience() -> void:
	if _ambience != null:
		return
	if not ResourceLoader.exists(AMBIENCE_PATH):
		push_warning("[Arena] 没有环境音: %s" % AMBIENCE_PATH)
		return
	var st: AudioStreamOggVorbis = load(AMBIENCE_PATH)
	if st == null:
		push_warning("[Arena] 环境音加载失败: %s" % AMBIENCE_PATH)
		return
	st.loop = true
	_ambience = AudioStreamPlayer.new()
	_ambience.stream = st
	_ambience.volume_db = AMBIENCE_DB
	_ambience.bus = &"Master"
	# 选角界面不该有环境音 —— 这里只建节点，play 留到 _on_character_picked
	_ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ambience)


func _setup_bgm() -> void:
	if _bgm != null:
		return
	if not ResourceLoader.exists(BGM_PATH):
		push_warning("[Arena] 没有 BGM: %s" % BGM_PATH)
		return
	var st: AudioStreamOggVorbis = load(BGM_PATH)
	if st == null:
		push_warning("[Arena] BGM 加载失败: %s" % BGM_PATH)
		return
	st.loop = true
	_bgm = AudioStreamPlayer.new()
	_bgm.stream = st
	_bgm.volume_db = BGM_DB
	_bgm.bus = &"Master"
	_bgm.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_bgm)


func _wire() -> void:
	# 石头高度表必须在任何撒点之前建好（宝箱/神龛/罐子都要查）
	DecorProbe.ensure($Landscape)

	_setup_ambience()
	_setup_bgm()

	# ---------- 玩家 ----------
	player.bind_enemies(mgr)
	player.bind_progression(progression)
	player.set_terrain(terrain)

	# 程序化撒石头（大石头带碰撞，小碎石用 MultiMesh）
	# ⚠️ 必须放在 set_terrain 之后 —— 否则 ground_height_at 取不到高度，
	# 每个石头都会被 push_error 然后落在 y=0（地形之外）。
	RockScatter.build($Landscape, player.ground_height_at,
		rock_big_count, rock_small_count, rock_seed)

	# 给 desert_deco 里所有还没有碰撞的装饰补上（山/门/柱/旗/仙人掌/树）
	# 石头已经有 _col，这里会自动跳过
	DecoCollision.build($Landscape)

	# ---------- 敌人 ----------
	mgr.set_player(player)
	mgr.set_terrain(terrain)

	# ---------- 特效 ----------
	vfx.set_terrain(terrain)
	# 击杀碎片走独立信号：「掉东西」和「播特效」不该绑在同一个信号上
	mgr.enemy_died.connect(func(pos: Vector3, elite: bool) -> void:
		vfx.death_burst(pos, elite)
		# 集中线只在大怪死的时候闪一下：普通击杀一秒十几次，闪起来没法看
		if elite:
			impact.flash(1.0, 0.36))

	# ---------- 地形修改 ----------
	terrain_edit.setup(terrain)
	terrain_edit.watch(player)
	terrain_edit.watch(mgr)
	terrain_edit_keys.setup(terrain_edit, player)

	# ---------- 战斗上下文（武器 / 道具共享）----------
	# 必须在 DamageSystem.setup 之前建好引用，因为 ctx.dmg 指向它；
	# 顺序反过来会让武器拿到一个还没初始化的 DamageSystem。
	var ctx := CombatContext.new()
	ctx.stats = progression.stats
	ctx.mgr = mgr
	ctx.dmg = damage_sys
	ctx.player = player
	ctx.cam = player.camera
	ctx.vfx = vfx
	ctx.events = events
	ctx.prog = progression
	ctx.bind_orb_cap(int(vfx.orb_capacity(0)))

	# ---------- 伤害 ----------
	popup.setup(player.camera)
	damage_sys.setup(mgr, progression, player, popup, events)

	# ---------- 拾取 ----------
	pickups.setup(player, progression)
	# 经验不再生成球体再飞过来 —— 击杀瞬间直接入账。
	# enemy_killed 传 (pos, exp)，add_exp 只吃 exp，所以包一层。
	mgr.enemy_killed.connect(func(_pos: Vector3, exp_amount: float) -> void:
		progression.add_exp(exp_amount))
	mgr.enemy_killed.connect(_on_enemy_gold)
	mgr.elite_killed.connect(pickups.drop_chest)
	mgr.elite_killed.connect(_on_elite_gold)
	# 宝箱被捡起 -> 按幸运滚品质 -> 给一件道具 -> 重算属性
	pickups.set_chest_handler(func(luck: float) -> void:
		var got: ItemDef = items.grant_from_chest(luck)
		if got == null:
			return
		progression.recalc()
		print("[宝箱] %s（%s）" % [got.display_name, got.rarity])
	)

	# ---------- 刷怪 ----------
	director.setup(player, mgr)

	# ---------- 武器 / 道具 / 角色 ----------
	weapons.setup(ctx)
	items.setup(ctx)
	progression.bind_combat(weapons, events, items)

	# ---------- 总控 ----------
	game_director.setup(player, mgr, pickups, director, progression)
	game_director.bind_portal(portal)
	portal.setup(player, game_director)

	# ---------- 宝箱 / 神龛 ----------
	chests.setup(progression, items, player)
	shrines.setup(progression, player, sfx)
	boss_manager.setup(player, progression, vfx, sfx)
	jars.setup(progression, player)

	# ---------- UI ----------
	hud.setup(progression, player, weapons)
	game_director.announced.connect(hud.announce)
	# 受伤红边：伤害按最大生命归一化，小怪挠一下也看得见
	events.player_hurt.connect(func(amount: float, _from: Vector3) -> void:
		hurt_flash.on_hurt(amount, progression.stat(&"max_hp")))
	# 音效：和道具一样只订阅事件，不往任何系统里插代码
	sfx.bind(events)
	upgrade_ui.setup(progression)
	upgrade_ui.picked.connect(_on_upgrade_picked)
	game_director.upgrade_offered.connect(func(choices): upgrade_ui.show_ui(choices))

	result_ui.setup(progression)
	# 死亡结算：先算银币写档，再把本局所得一起交给结算面板
	game_director.died.connect(func(stats: Dictionary) -> void:
		var meta: MetaSave = MetaSave.load_or_new()
		var gained: int = meta.settle(
			int(stats.get("kills", 0)),
			float(stats.get("time", 0.0)),
			int(stats.get("stage", 0)),
			float(stats.get("silver_gain", 1.0)))
		stats["silver_gained"] = gained
		stats["silver_total"] = meta.total_silver
		result_ui.show_result(stats))


func _on_upgrade_picked(idx: int) -> void:
	game_director.confirm_upgrade(idx, upgrade_ui.get_choices())


## 普通怪掉落金币：不是每只都掉，否则地上全是金币闪光
const GOLD_DROP_CHANCE: float = 0.55
const GOLD_PER_KILL: float = 1.0
const GOLD_PER_ELITE: float = 12.0


func _on_enemy_gold(pos: Vector3, _exp: float) -> void:
	if randf() < GOLD_DROP_CHANCE:
		pickups.drop_gold(pos, GOLD_PER_KILL)


func _on_elite_gold(pos: Vector3) -> void:
	pickups.drop_gold(pos, GOLD_PER_ELITE)


## 应用开局角色：被动 + 起始武器 + 血量按新上限重填。
func _apply_character() -> void:
	var path: String = "%s/%s.tres" % [CHARACTER_DIR, character_id]
	var ch: CharacterDef = load(path)
	if ch == null:
		push_error("[Arena] 角色加载失败: %s" % path)
		return
	progression.set_character(ch)
	progression.hp = progression.stat(&"max_hp")
	progression.shield = progression.stat(&"shield")
	# 武器只有一个来源：选角界面的下拉。选「跟随角色」时用角色自带的。
	var wid: StringName = select_ui.selected_weapon
	if wid == &"":
		wid = ch.start_weapon
	var wd: WeaponDef = progression.weapon_def(wid)
	if wd == null:
		push_error("[Arena] 武器不存在: %s" % wid)
		return
	print("[Arena] 装备武器 %s（角色 %s 默认 %s）" % [wid, ch.id, ch.start_weapon])
	weapons.equip(wd)
	print("[Arena] 角色 %s / 起始武器 %s" % [ch.display_name, wd.display_name])


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		var p := get_tree().paused
		get_tree().paused = not p
	if event.is_action_pressed("build_ui"):
		print("cards: ", progression.owned_cards())
		print("weapons: ", weapons.owned())
