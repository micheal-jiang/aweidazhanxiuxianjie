# 修仙幸存者 · 3D 技术方案 v2（按同屏 55 只敌人 + 平坦竞技场重做）

> 编制：3D 专家 路光影 ｜ 本文件**取代 v1（`3d_fps_tech_constraints.md`）的第 3 章与第 5 章部分内容**；v1 的第 2 章（FPS 控制器骨架）、第 6 章（物理层/Input Map）仍有效，但需按本文件的 §7 冲突项修订。
> 触发原因：玩法案（gameplay-designer）把同屏上限从 300 下调为 **55**，地图改为**平坦圆形竞技场**，并给出一批防眩晕与刷怪硬约束。

---

## 0. 一句话结论（先给裁决依据）

> **55 只敌人在 PC 上完全不吃紧，甚至偏保守。我原方案的"SoA 数据数组 + MultiMesh 分块 + 流场寻路"对 55 只是过度设计，MVP 阶段应全部退回简单实现。**
> **真正的性能瓶颈不是"敌人数量"，而是"半透明发光特效的 overdraw"与"Bloom/阴影"。**

建议把 MVP 同屏上限设为 **80**（55 作为保底），实测后回调。理由与实测判据见 §1.4。

---

## 1. 按 55 只重算的性能方案

### 1.1 架构裁决：退回"普通节点 + 自研解析判定"

| v1 方案（300 只） | v2 裁决（55 只） | 理由 |
|---|---|---|
| 敌人 = SoA 数据数组，不进场景树 | ❌ **退回**：每个敌人一个 `Node3D` 节点 | 55 个节点的脚本回调开销 ≈ 0.05 ms，不值得为此牺牲可读性与调试效率 |
| 渲染 = 32m 分块 `MultiMeshInstance3D` | ❌ **退回**：普通 `MeshInstance3D` + 共享材质 | 55 个 draw call 远未到瓶颈（见 1.2 判据）。现在做 MultiMesh 要额外做 VAT 烘焙，浪费 2~3 天且让敌人无法差异化表现 |
| 空间查询 = 自研均匀网格 | ❌ **退回**：直接 **O(n²) 全量遍历** | 55² = 3025 次距离比较/帧 ≈ 0.06~0.15 ms |
| 寻路 = 流场（Dijkstra） | ❌ **取消**：**直线追击 + O(n²) 软推开** | 平坦空旷竞技场没有任何障碍，导航是纯浪费（与 gameplay-designer 一致） |
| 碰撞 = 自研 | ✅ **保留**：敌人**完全不入物理服务器** | 平地上敌人没有任何东西需要碰撞，保留自研反而最简单 |
| AI 分帧 / 预算调度 | ❌ **取消**，55 只全量 60Hz 更新 | 见 1.3 判据 |
| 对象池 | ✅ **保留**（容量下调） | 防战斗中 `instantiate()` 尖峰，这个收益与数量无关 |

**⚠️ 全局架构约定（必须写进团队规范）**：
> 敌人**没有** `Area3D`、没有 `CollisionShape3D`、不在任何物理层。
> 因此 **`RayCast3D` / `PhysicsRayQueryParameters3D` / `intersect_shape()` 一律打不到敌人**。
> 所有对敌人的查询（命中、范围、最近目标、罗盘）**必须走 `EnemyManager` 的自研 API**。
> 违反这条会导致"射线打不中敌人"这类极难排查的 bug。

### 1.2 Draw Call 预算（55 只）

| 项 | 数量 | 说明 |
|---|---|---|
| 地面（PlaneMesh + 网格材质） | **1** | |
| 敌人（共享 1 个材质） | **55** | low-poly ≤ 500 面/只 → 总计 27.5k 三角面 |
| 敌人贴地假阴影（共享材质，可选） | 1（若用 MultiMesh）或 55 | 见下 |
| 玩家武器/手部 | 3~5 | |
| 地面罗盘环 + 8 个标记 | **9** | |
| 投射体（飞剑/万剑诀） | ≤ 40 | |
| 掉落物（灵石/经验珠） | ≤ 30 | |
| 特效（粒子/光晕 quad） | ≤ 30 | |
| **合计** | **≤ 200** | |

**判据**：
- Godot 4 的 3D draw call 在 1000 以内基本不构成瓶颈（每 call 的 CPU 成本量级约 5~20 μs → 200 calls ≈ 1~4 ms，可接受）。
- **≤ 80 只：普通 `MeshInstance3D` + 共享材质即可。≥ 150 只才需要 MultiMesh 分块。**
- 三角面：27.5k × 60 fps = 165 万/秒，对任何 2015 年后的 GPU 都可忽略。**面数不是问题，overdraw 才是。**

**唯一必须做的渲染优化**（成本 0，收益大）：
- 敌人**不投实时阴影**（`GeometryInstance3D.cast_shadow = SHADOW_CASTING_SETTING_OFF`）。55 个额外 shadow pass 会让阴影成为最贵的一项。改用一张共享的"贴地圆形暗斑"quad（可全部丢进 1 个 MultiMesh，1 个 draw call）。
- 敌人用**共享的 1 个材质**；变体（精英染色）通过 `material_override` 或 `set_instance_shader_parameter()` 实现，不要为每只敌人 new 材质。
- 敌人**不要骨骼动画**：用程序化动画（上下浮动 + 朝向倾斜 + 顶点着色器抖动）代替 `Skeleton3D`，省掉 55 个骨架更新。【需查证：`set_instance_shader_parameter Godot 4`】

### 1.3 AI 分帧：取消，全量更新

- 55 只 × (朝向计算 + 位移积分 + 分离的 O(n) 累加) ≈ **0.1~0.3 ms/帧**，60 Hz 全量更新完全没问题。
- **判据：n ≤ 80 不分帧；n > 150 才上"每帧时间预算 1.5~2.5 ms + round-robin"的分帧调度。**
- 唯一保留的降频项（成本极低，建议直接做）：**站定/远距敌人**——距玩家 > 45 m 的敌人（基本只有刚生成的）降到 **15 Hz** 更新。竞技场半径 40~50 m，生成距离 22~35 m，这类敌人占比很小，收益有限，**可选**。

### 1.4 对象池容量（按 55 只重算）

| 池 | 预热（加载页创建） | 峰值容量 | 备注 |
|---|---|---|---|
| 敌人 | **64** | **96** | 55 上限 + 死亡表现中的 + 余量 |
| 玩家投射体（飞剑/万剑诀） | **128** | **256** | 万剑诀 24 剑 + 飞剑数词条(≤8) × 攻速 |
| 敌人投射体 | 0 | 0 | MVP 无远程怪（若有，给 64/128） |
| 伤害数字 | **48** | **96** | |
| 光晕 quad（假 Bloom） | **32** | **96** | |
| 粒子特效（每种类型） | **8** | **24** | |
| 掉落物（经验珠/灵石） | **64** | **192** | 割草掉落量大，这个池最容易爆 |
| 贴地假阴影 | 55 | **96** | 走同一个 MultiMesh |

**池化关键技巧**（v1 未强调，这里补上）：
- 回收时**不要** `remove_child()` / `queue_free()`，改为 `visible = false` + **`process_mode = Node.PROCESS_MODE_DISABLED`**。树结构不变，只停掉回调。
  - 查询关键词：`Node process_mode PROCESS_MODE_DISABLED Godot 4`
- 预热在加载页完成；战斗中零 `instantiate()`。
- 波次投放分摊：一次性 20 只 → 分 **3 帧**投放（每帧 ≤ 7 只），避免单帧尖峰。

### 1.5 实测判据：55 太保守，建议先按 80 做

**我的判断：55 只偏保守，MVP 目标定 80，55 作为降级保底。** 理由：

1. **GPU 侧**：55 只 × 500 面 + 55 draw call，在 GT 1030 级别的卡上都是零压力。
2. **CPU 侧**：0.1~0.3 ms/帧的 AI + 0.06~0.15 ms 的分离，占 16.6 ms 预算的 1~3%。
3. **真正的开销在别处**：半透明发光特效的 overdraw（见 §5）、Bloom 后处理（全屏，与分辨率成正比）、阴影。这三项与敌人数**无关**。
4. 第一人称 100° 视野里，80 只与 55 只的视觉密度差异不大（同屏分布在整个 360°，视野内约 1/4~1/3）。

**压测流程（做完刷怪器立刻执行，预计 30 分钟）**：

| 步骤 | 操作 | 通过线 |
|---|---|---|
| 0 | 关 vsync（`DisplayServer.window_set_vsync_mode(DISPLAY_SERVER?)`→ `VSYNC_DISABLED`）+ `Engine.max_fps = 0`，1080p，`scaling_3d_scale = 1.0` | 空场景 FPS 应 ≥ 150，否则测量无效 |
| 1 | 静态摆 **80 只不动的敌人**（无 AI、无特效） | 平均 ≥ 140 fps |
| 2 | + 移动 / 分离 / 追击（完整 AI） | 平均 ≥ 130 fps → 验证 CPU 侧 |
| 3 | + 自发光材质 + 贴地假阴影 | 平均 ≥ 110 fps |
| 4 | + 每敌人 1 个命中粒子（同时 20 个活跃） | 平均 ≥ 90 fps |
| 5 | + Bloom（`Environment.glow_enabled`） | 平均 ≥ 85 fps |
| 6 | **满配 + 万剑诀 24 剑齐射 + 55 只** | **平均 ≥ 72 fps 且 1% low ≥ 55 fps** |
| 7 | 同一场景在 `forward_plus` 下重跑一遍 | 记录差值，作为渲染器决策依据 |

- 用 `Engine.get_frames_per_second()` 采样，自己算 1% low（存最近 600 帧）。
- **通过线设 72 fps（不是 60）**：留 20% 余量，因为玩家机器上还有后台程序、录制软件等。

**⚠️ 与 gameplay-designer 的分歧（请 team-lead 裁决）**：
他给的降级顺序是"55 → 40 → 30，优先保帧率"。我同意"优先保帧率"，但**降级顺序应该反过来**：

> **① 关敌人实时阴影 → ② 粒子数量减半 / 光晕 quad 上限收紧 → ③ `scaling_3d_scale` 1.0→0.85 → ④ 关 Bloom → ⑤ 最后才降同屏数（80→55→40）**

理由：前四项降的是"渲染开销"，对玩法体验几乎无损；降同屏数直接砍玩法密度，是伤筋动骨的降级。应该先榨干渲染侧，实在不行再动数量。

---

## 2. 场景树（MVP，平坦圆形竞技场）

```
Main (Node3D)                                    [res://scenes/main.tscn]
├── WorldEnvironment (WorldEnvironment)          # fog_enabled + glow(需查证) + tonemap
├── Sun (DirectionalLight3D)                     # 唯一光源；shadow_enabled=true（只照地面+玩家）
├── Arena (Node3D)
│   ├── Ground (MeshInstance3D)                  # PlaneMesh 110x110，网格/灵纹材质
│   ├── GroundBody (StaticBody3D)                # 层 1 World_Static
│   │   └── CollisionShape3D (WorldBoundaryShape3D)   # 无限平面，最省
│   └── BoundaryFog (MeshInstance3D)             # 可选：边界雾墙圆柱（纯视觉）
├── Player (CharacterBody3D)                     # 层 2；mask = 1|7
│   ├── BodyShape (CollisionShape3D)             # Capsule r=0.35 h=1.80
│   ├── HeadAnchor (Node3D)                      # y=1.65
│   │   ├── Camera3D                             # fov=75(按 §7 争议项), fov 恒定除冲刺
│   │   ├── WeaponPivot (Node3D) → WeaponModel → Muzzle (Marker3D)
│   │   └── EffectAnchor (Node3D)                # 护体罡气光环挂点
│   ├── DashCast (ShapeCast3D)                   # 闪现路径扫描（胶囊）
│   └── CompassRoot (Node3D)                     # 见 §3
│       ├── CompassRing (MeshInstance3D)         # RingMesh 或旋转过的 PlaneMesh
│       └── Marks (Node3D) → 8× MarkMesh (MeshInstance3D)
├── EnemyManager (Node3D)                        # 唯一 _physics_process；持有敌人数组 + 池
│   └── (运行时 add_child 的敌人实例)
├── ProjectileManager (Node3D)                   # 投射体池 + 自研解析判定
├── SpawnDirector (Node)                         # 扇区刷怪 / 站定惩罚 / 波次静默期
├── FXPool (Node3D)                              # 粒子 + 光晕 quad 池
├── PickupManager (Node3D)                       # 掉落物池
└── GameDirector (Node)                          # 时间轴 / 经验 / 升级 / 结算
```

- 地面碰撞用 `WorldBoundaryShape3D`（无限平面）—— 平地上最省的方案。查询关键词：`WorldBoundaryShape3D Godot 4`
- **玩家不出竞技场**：用代码 `global_position = global_position.limit_length(ARENA_R - 0.5)`（XZ 平面），**不建边界碰撞墙**（省物理体，且不会有卡墙 bug）。
- `Vector3.limit_length()` 是真实 API。

---

## 3. 硬约束 1：前方 200° 扇区刷怪 + 0.4s 现形

### 3.1 生成位置
```gdscript
# yaw_offset ∈ [-100°, +100°]；dist ∈ [22, 35]
var fwd := -player.global_basis.z                       # 玩家朝向（水平）
var dir := fwd.rotated(Vector3.UP, yaw_offset)          # Vector3.rotated(axis, angle)
var pos := player.global_position + dir * dist
```
- `Node3D.global_basis`、`Basis.z`、`Vector3.rotated(axis, angle)` 均为 Godot 4 真实 API。
- **边界钳制**：若 `pos.xz().length() > ARENA_R - 2.0`，**重新采样**（最多 4 次），仍失败则把 `dist` 缩短到 `ARENA_R - 2.0 - player到边界距离`。**不要直接 clamp**（会破坏角度分布，导致敌人堆在边界一侧）。
- `Vector2.length()` / `Vector3` 转 XZ：`Vector2(pos.x, pos.z)`。

### 3.2 站定惩罚（背后生成）
```
idle_timer += delta  若 horizontal_speed < 0.5 m/s；否则 idle_timer = 0
idle_timer > 1.5s  →  激活"背后权重"
```
- **背后扇区定义**：`yaw_offset ∈ [+100°, +260°]`（即背后 160°），距离同样 22~35 m。
- **"+50% 权重"的具体化**（原描述是相对的，需要定值）：我建议 → 常态背后概率 **0%**；惩罚激活时**背后概率 33%**（前:后 ≈ 2:1）。用 `randf() < 0.33` 决定走哪套扇区。请 gameplay-designer 确认这个数值。
- 站定判定用**水平速度**（`Vector2(velocity.x, velocity.z).length()`），避免"原地跳跃"被误判为移动。

### 3.3 0.4 s "现形"表现（必须做的三段式）

| 阶段 | 时长 | 表现 | 逻辑状态 |
|---|---|---|---|
| 预警 | 0 ~ 0.25 s | 地面气旋：贴地 quad（`y=0.03`）+ 旋转噪声 shader（`blend_add`），缩放 0 → 1，从透明到半透明 | **不可被击中 / 不造成伤害 / 不参与分离** |
| 浮现 | 0.25 ~ 0.40 s | 敌人从 `y = -0.9` 升到 `y = 0`；`scale` 0.6 → 1.0；材质 `emission_energy_multiplier` 0 → 目标值（1.5 s 内不要再变） | 同上 |
| 参战 | 0.40 s 后 | 正常 | 正常 |

- 升起用**位置插值**而非物理，简单可靠。
- 现形期间必须 `process_mode` 之外的独立标志位 `is_spawning = true`，让所有查询（命中、接触伤害、罗盘、分离）跳过它 —— 否则玩家会被"凭空出现在 1 m 内的敌人"瞬间贴脸，这是 FPS 下最恶心的体验。
- 气旋 quad 从 FXPool 取，用完归还。

### 3.4 波次与节流
- 同屏数 `>= 上限` 时 `SpawnDirector` 暂停投放（**上限即节流阀**，这个设计是对的）。
- 波次间 4~6 s 静默期：静默期内不生成，让玩家有"清场 + 捡东西"的窗口。
- 每波数量按时间轴（6~20 只）：**分 3 帧投放**，每帧 ≤ 7 只。

---

## 4. 硬约束 2：背后地面罗盘指示器（3D 世界空间方案）

需求：屏幕下方 1/4、背后 160° 内最多 8 个敌人方位，红 <5 m / 黄 5~12 m / 灰 >12 m。

### 4.1 节点与定位
```
CompassRoot (Node3D)                # 每帧：position = 玩家脚下 + 玩家朝向 × 1.8m，rotation.y = 玩家 yaw
└── CompassRing (MeshInstance3D)    # 环；y = 0.06（贴地，抬 6cm 避免 z-fighting）
└── Marks (Node3D) → 8× MarkMesh    # 小三角/箭头，各自 rotation.y = 相对角
```
- 放在玩家**前方 1.8 m 的地面上**：这样在第一人称视角里它自然落在**屏幕下方约 1/4** 处，不需要任何 UI 布局。
- `CompassRoot` **只同步 yaw**（不跟随 pitch），旋转恒定 → 罗盘不会随上下看而翻滚，符合"地面罗盘"直觉。
- 因为竞技场是绝对平地，环可以水平铺在地上，不会有穿地问题。

### 4.2 环的实现
- 首选 `RingMesh`（`inner_radius=1.6, outer_radius=2.0, radial_segments=64`）。
  - ⚠️ **朝向需实测**：`RingMesh` 生成的环所在平面（XZ 还是 XY）我不 100% 确定；若铺不开，给 `MeshInstance3D` 加 `rotation.x = -PI/2`。查询关键词：`RingMesh Godot 4 inner_radius outer_radius`
  - 备选（0 风险）：`PlaneMesh`（`size=Vector2(4,4)`、`subdivide_width/height=32`）+ 一个 shader 画环形刻度，或直接不画环只画 8 个标记。
- 环材质：`StandardMaterial3D`，`transparency = TRANSPARENCY_ALPHA`，`emission_enabled=true`，深色低亮（不要抢视线），`render_priority = 0`。

### 4.3 标记的筛选与更新
```gdscript
var fwd := -player.global_basis.z
for e in enemies:
	if e.is_spawning: continue
	var to := (e.global_position - player.global_position)
	var ang := rad_to_deg(fwd.angle_to(to))     # Vector3.angle_to → 弧度
	if ang < 100.0: continue                    # 只取背后 160°（100°~180°）
	candidates.append({ "ang": 相对方位角, "dist": to.length(), "e": e })
candidates.sort_custom(按 dist 升序) → 取前 8
```
- 需要的是**相对玩家朝向的方位角**（带符号），不是 `angle_to` 的无符号夹角。做法：
  `var local := CompassRoot.to_local(e.global_position)`（CompassRoot 已同步 yaw）→ `var ang := rad_to_deg(Vector2(local.x, local.z).angle())`。`Vector2.angle()` 返回带符号角度，**这是最干净的做法**。
  - `Node3D.to_local()`、`Vector2.angle()` 均为真实 API。
- 更新频率：**20 Hz**（每 3 帧一次）足够 —— 罗盘是方位提示，不需要 60 Hz。省掉 55 次角度计算/帧。

### 4.4 标记表现
| 距离 | 颜色 | 材质 | scale |
|---|---|---|---|
| < 5 m | **红** | 共享自发光材质 A | 1.4 |
| 5 ~ 12 m | **黄** | 共享自发光材质 B | 1.0 |
| > 12 m | **灰** | 共享自发光材质 C | 0.7 |

- **只建 3 个共享材质**，标记切换 `material_override`（8 个 draw call，无所谓）。
- 自发光：`emission_enabled=true` + `emission` = 对应色 + `emission_energy_multiplier = 2.0`，保证在地面上任何光照下都看得清。
- 只显示 8 个 → 8 个 `MeshInstance3D`，超出部分 `visible=false`。
- **MVP 就用 8 个独立 mesh**（实现简单、易调、易 debug）。若后续要合批，再改成一个 shader + uniform 数组（`set_shader_parameter("u_dirs", PackedVector2Array)`）一次性画完。【需查证：`set_shader_parameter uniform array PackedVector2Array Godot 4`】

### 4.5 备选方案（若 3D 环调不出来）
用 `CanvasLayer` + `Control._draw()` 画一个屏幕空间的弧形罗盘。性能为 0、完全可控、不受 3D 排序/朝向/z-fighting 影响。**但 UI 布局细节不在我的职责范围**，若走这条路请交给负责 UI 的同学，我这边只提供数据（"8 个 {相对方位角, 距离档位}"）。

---

## 5. 硬约束 3：主攻击命中判定（软锁定 + 判定放大）

### 5.1 三种方式对比与裁决

| 方式 | 开销（55 敌人） | 能否做软锁定偏转 | 能否做 0.6m 判定放大 | 裁决 |
|---|---|---|---|---|
| **`PhysicsRayQueryParameters3D` + `intersect_ray()`** | 单次 ~20~50 μs；2 发/s 可忽略 | ❌ 射线方向由你给定，偏转要自己算，但仍可行 | ✅ 需敌人有 `Area3D(r=0.6)` | ❌ 不用：会逼我们给 55 个敌人加 `Area3D`，与"敌人不入物理"冲突 |
| **`PhysicsShapeQueryParameters3D` + `intersect_shape()`** | 中 | ❌ | ✅ 同样需要 Area3D | ❌ 不用（护体罡气/雷罚的 AoE 同理） |
| **`Area3D` + 信号** | 回调开销高 | ❌ | ✅ | ❌ 不用 |
| **投射体（`Area3D`/物理体）** | 高 | ✅ | ✅ | ❌ 不用物理版；用**纯数学投射体** |
| **✅ 自研解析判定（射线 vs 球 / 球 vs 球）** | **55 次向量运算 ≈ 0.01 ms** | ✅ 天然支持 | ✅ 天然支持（半径就是个 float） | ✅ **全部命中判定都用它** |

**关键洞察**：软锁定需要遍历所有敌人算角度（反正要遍历 55 个），那么"顺便"做解析求交是零额外成本。而且：
- 判定半径 0.6 m vs 视觉 0.15 m 的分离 → 自研就是一个参数。
- 穿透词条 → 自研可以按命中距离排序取前 N 个，物理射线做不到。
- 万剑诀 24 剑 × 55 敌 = 1320 次/帧 ≈ 0.07 ms，也没问题。

### 5.2 主攻击：射线 vs 球（含软锁定）流程
```
1. 取相机朝向 dir（Camera3D 的 -global_basis.z，用相机而非角色，才跟准星一致）
2. 遍历 55 个敌人（跳过 is_spawning）：
	 to   = (e.pos - cam_pos)
	 ang  = dir.angle_to(to)                     # 弧度，无符号
	 若 rad_to_deg(ang) <= 辅助档位角(4/8/14) → 加入候选
3. 候选按距离取最近者 target
4. 偏转：max_ang = 档位角（或按 §7 争议项定的 15° 上限）
	 w = minf(1.0, max_ang / maxf(ang, 1e-6))
	 shoot_dir = dir.slerp(to.normalized(), w)   # Vector3.slerp(to, weight) → 插值后的夹角 = w*ang
5. 对 shoot_dir 做"射线 vs 球(r=0.6)"解析求交，取 t 最小者
6. 地形遮挡：竞技场是平地且无障碍物 → 只需判 target.y 在合理范围，**不需要**射线测地形
```
**射线 vs 球解析式**（每敌人约 6 次运算）：
```
oc = center - origin
t  = oc.dot(shoot_dir); if t < 0 → 跳过
d2 = oc.length_squared() - t*t
if d2 > r*r → 未命中
命中距离 = t - sqrt(r*r - d2)
```
- `Vector3.slerp(to, weight)`、`Vector3.angle_to(to)`、`Vector3.dot()`、`Vector3.length_squared()` 均为 Godot 4 真实 API。

### 5.3 其余技能的判定方式
| 技能 | 判定 | 频率 | 开销 |
|---|---|---|---|
| 飞剑（追踪投射体） | 线段（上帧位置→当前位置）vs 球(r=0.6) | 60 Hz | 24×55 = 1320 次/帧 ≈ 0.07 ms |
| 万剑诀（24 剑环形齐射） | 同上 | 60 Hz | 同上 |
| 护体罡气（背后 2.5 m DoT） | 球 vs 球 + 角度筛选 | **4 Hz**（每 0.25 s） | 55 次 ≈ 0 |
| 雷罚（AoE） | 球 vs 球 | 一次性 | 55 次 ≈ 0 |
| 敌人接触伤害 | 球 vs 球 | 60 Hz | 55 次 ≈ 0 |

- **降频判据**：投射体数 × 敌人数 > 2000 次/帧 时，投射体判定降到 30 Hz 或 20 Hz。当前 1320 < 2000，**不用降频**。
- 高速投射体（> 30 m/s）**必须**用线段判定而非点判定，否则会穿透。

### 5.4 万剑诀（24 剑环形齐射）实现要点
- 24 个方向：`for i in 24: yaw = i * TAU / 24`，从玩家周围 0.8 m 处向外发射。
- **分 2 帧 spawn**（每帧 12 个），避免单帧 24 次池分配 + 24 次可见性切换造成尖峰。
- 拖尾：MVP **用"拉长的自发光 quad"（billboard 沿速度方向拉伸）**，**不要**给每把剑挂粒子系统（24 个粒子系统会直接爆掉）。
- 池容量 256 足够（24 剑 + 常规飞剑）。
- CD 8 s，耗真元 → 由 `GameDirector` 管，3D 侧只提供 `fire_ring(count, origin)` 接口。

---

## 6. 硬约束 4：御剑闪现（8 m / CD 3.5 s / 0.15 s 插值）

### 6.1 位移实现
```
1. 用 ShapeCast3D（胶囊，层 1 World_Static）沿位移方向扫 8 m
   命中 → 实际距离 = 命中距离 - 0.5 m（留出身位）
2. 插值移动：0.15~0.20 s（见 §7 争议项）内把 CharacterBody3D 的 position 从 A 插到 B
   推荐曲线：ease-out（前快后慢），f(t) = 1 - (1-t)^2
3. 期间：invulnerable = true（共 0.4 s：0.15 s 位移 + 0.25 s 余量）
4. 期间**不改 pitch / yaw**，也不重置玩家输入 —— 鼠标输入照常叠加
```
- `ShapeCast3D`：`target_position`、`collision_mask`、`force_shapecast_update()`、`get_collision_point()`、`get_closest_collision_safe_fraction()`。查询关键词：`ShapeCast3D force_shapecast_update get_closest_collision_safe_fraction Godot 4`
- 不要用 `Tween` 改 `position`（会和 `move_and_slide` 打架）；在 `_physics_process` 里自己插值 `velocity` 或直接 `global_position`，并把 `move_and_slide()` 的调用跳过（闪现期间设一个 `is_dashing` 标志位）。

### 6.2 运动模糊：gl_compatibility 下做不到（重要）
- Godot 4 **没有内置 motion blur**。
- 真运动模糊需要屏幕纹理 + 自定义后处理：`CompositorEffect`（4.3+，**仅 Forward+/Mobile**，Compatibility 无此能力）或 `hint_screen_texture` 的后处理 quad。
  - 查询关键词：`CompositorEffect Compositor Godot 4.3`、`hint_screen_texture backbuffer Godot 4`
- **结论：MVP 不做真运动模糊**（gameplay-designer 也说了默认关闭）。用这三个替代：
  1. **FOV 脉冲**：+6°（0.10 s 升 / 0.25 s 落），上限 88°
  2. **拖尾残影**：沿路径每隔 0.03 s 放一个半透明自发光 quad（从 FXPool 取，最多 6 个）
  3. **粒子拉丝**：一个共享 `GPUParticles3D` 的短爆发
- 这三个都是全渲染器通用的，且可一键关闭。

### 6.3 防眩晕要点（补充）
- 8 m / 0.15 s = **53 m/s 的瞬时速度**，第一人称下的光流非常强，是致晕的。详见 §7 争议项（我建议 0.20 s）。
- 位移期间**禁用 head bob**（本来就是 0）、**禁用受击晃动**、**不叠加 roll**（roll 恒 0）。
- 若玩家在 `is_dashing` 期间被击中，只播边缘红渐变，**不要**触发镜头晃动。

---

## 7. gl_compatibility 下的发光特效（题材刚需）

### 7.1 我的渲染器立场更新（重要，请 team-lead 裁决）

v1 我说"必须立刻切 forward_plus"。**在看到 MVP 是"平坦竞技场 + 白盒几何体 + 无体积雾"之后，我修正立场：**

> **MVP 阶段可以留在 `gl_compatibility`，不必现在切。**
> 但**必须在压测时同时跑一遍 `forward_plus`**（§1.4 第 7 步），用数据决定。
> **触发"必须切"的条件**（满足任一即切）：① 要做体积雾/灵气光柱；② 粒子量上来后 GPUParticles3D 在 Compatibility 下降级；③ 实测满配 < 60 fps 而 Forward+ 明显更高；④ 要做 CompositorEffect 类自定义后处理。

理由：MVP 的观感需求（自发光 + Bloom + 深度雾）在 Compatibility 下基本都能满足（Bloom 待查证），切换成本虽低但没有立即收益；等美术方向定下来再切，反而能一次性切到位。

### 7.2 发光实现的四个层级（从便宜到贵）

| 层级 | 做法 | 全渲染器？ | 开销 | MVP 建议 |
|---|---|---|---|---|
| **L1 自发光材质** | `StandardMaterial3D.emission_enabled=true`、`emission`（Color）、`emission_energy_multiplier`（1.5~4.0） | ✅ | ≈ 0 | ✅ **必做**：飞剑本体、罗盘标记、雷罚柱 |
| **L2 假 Bloom（光晕 quad）** | 每个发光物挂一个 billboard `QuadMesh`，shader `render_mode blend_add, depth_draw_never, cull_back`，径向衰减 `alpha = 1.0 - smoothstep(0.0, 0.5, dist_from_center)` | ✅ | 每个 +1 draw call + 少量 overdraw | ✅ **MVP 主力**：比真 Bloom 便宜且可控，修仙"剑光/雷光"用它完全够 |
| **L3 真 Bloom** | `Environment.glow_enabled` / `glow_intensity` / `glow_bloom` / `glow_hdr_threshold` | ⚠️ **需查证 Compatibility 是否支持** | 全屏后处理，与分辨率成正比，1080p 约 0.3~1.0 ms | 查证通过且压测有余量再开 |
| **L4 体积雾/光柱** | `Environment.volumetric_fog_enabled` | ❌ **Forward+ only** | 高 | ❌ MVP 不做 |

- **【需查证：`Environment glow_enabled compatibility renderer Godot 4`】** ← 这条最关键，请优先查。
- **【需查证：`GPUParticles3D compatibility renderer support Godot 4`】** ← 若 Compatibility 下不可用，MVP 特效要改用 `CPUParticles3D` 且数量砍到 1/5，或全部改用 L1/L2 的 mesh 方案。
- **【需查证：`StandardMaterial3D emission_intensity vs emission_energy_multiplier Godot 4`】**

### 7.3 防"糊成一片白"的硬规则
1. `glow_hdr_threshold` 调高到 **0.9~1.0**（只让真正的高亮溢出，避免整屏泛白）。
2. `Environment.tonemap_mode` 建议 **`AGX` 或 `Filmic`**（线性 tonemap 在高 emission 下会死白一片）。【需查证：`Environment tonemap_mode AGX Godot 4`（AGX 的引入版本）】
3. **同屏加法混合发光面积 ≤ 屏幕 40%**。超过就会：① 看不清敌人（玩法性损害）；② overdraw 爆掉。
4. 光晕 quad 数量上限：**96**（池容量），超出丢弃最旧。
5. 雷罚/大招的闪白遵守防眩晕表：亮度增量 ≤ 0.35、时长 ≤ 0.10 s、闪烁 ≤ 3 Hz、避开 15~25 Hz。

---

## 8. 与玩法案的冲突项（请 team-lead 裁决）

| # | 项 | 玩法案 | 我的意见 | 严重程度 |
|---|---|---|---|---|
| **1** | **FOV 档位上限 95°** | 提供 70/75/85/95 | **强烈反对 95°**。95° 垂直 FOV @16:9 ≈ 水平 120°，边缘畸变严重 + 强致晕，且正好踩在"防眩晕"这条硬约束的反面。建议档位 **70 / 75 / 82 / 88**，硬上限 88° | 🔴 高（与防眩晕硬约束自相矛盾） |
| **2** | **闪现 8 m / 0.15 s** | 0.15 s 插值 | 8 m / 0.15 s = **53 m/s**，光流极强。建议 **0.20 s**（40 m/s），并强制 ease-out 曲线。0.05 s 的差异玩家几乎感知不到，但致晕风险明显下降 | 🟡 中 |
| **3** | **冲刺 9.5 m/s + FOV +8°** | 冲刺 9.5，FOV +8 | 移速 6.0→9.5 已接近 FPS 舒适上限，再叠 +8° FOV 会放大光流。建议 **冲刺 9.0 + FOV +6°**（1.0 s 回弹不变） | 🟡 中 |
| **4** | **降级顺序** | 55 → 40 → 30，优先保帧率 | 同意"优先保帧率"，但**顺序应反过来**：先降阴影 → 粒子 → `scaling_3d_scale` 1.0→0.85 → Bloom → 最后才降同屏数。降数量直接伤害玩法密度 | 🟡 中 |
| **5** | **同屏上限 55** | 硬上限 55 | **55 太保守**。建议 MVP 目标 **80**，55 作为保底。实测判据见 §1.4 | 🟢 低（可实测决定） |
| **6** | **软锁定"8° 锥角 + 偏转上限 15°"** | 8° 搜索锥，偏转 ≤15° | 逻辑冗余：搜索锥 8° 时，偏转自然 ≤ 8°，15° 上限永远触发不到（除非档位开到"强 14°"）。建议改为：**偏转上限 = 档位角 × 1.5，封顶 15°**（弱 6° / 中 12° / 强 15°），或直接把"档位角"同时当作搜索锥与偏转上限 | 🟢 低（实现细节） |
| **7** | **移速 6.0 m/s** | 6.0 | 6.0 在 FPS 里偏快但可接受（Apex 基础约 6.0）。**不是问题**，先按 6.0 做，实测手感再调 | 🟢 无冲突 |
| **8** | **"站定 >1.5s 背后权重 +50%"** | 相对描述 | 需要定值。我建议 **背后生成概率 33%**（前:后 = 2:1）。请 gameplay-designer 确认 | 🟢 低（需定值） |

### 我完全同意、无异议的部分
- ✅ Head Bob 关闭（0）—— 比我原方案（提供 0/50/100%）更严格，采纳
- ✅ Camera Roll 恒为 0 —— 采纳
- ✅ 受击绝不旋转镜头（改边缘红渐变 + FOV −2° / 0.15 s 回弹）—— 比我的方案更保守，采纳
- ✅ 镜头晃动上限 0.35° + 0.02 m / 0.25 s 衰减 —— 比我原方案（1.2°）严格，采纳
- ✅ 后坐力准星上抬 ≤1.5° + 视觉与弹道分离 —— 与我一致
- ✅ 动态模糊/色差/暗角动画默认关闭 —— 强烈同意（且 Compatibility 下本来做不到真动态模糊）
- ✅ 顿帧 40~60 ms 且可一键关闭 —— 采纳（我原方案 40~90 ms，收紧到 60 ms）
- ✅ 取消 A*/导航网格，直线追击 + 简单避让 —— 完全同意
- ✅ 前方 200° 扇区生成 + 0.4 s 现形 —— 采纳，实现细节见 §3
- ✅ "减少眩晕"一键开关（关所有晃动 + FOV 锁 75 + 关动态模糊 + 关 hitstop）—— 采纳，实现上做成一个 `MotionComfort` 单例，所有相机效果读它的强度系数（0 或 1），而不是到处 if-else

---

## 9. 顿帧实现要点（按 40~60 ms 修订）

1. `Engine.time_scale = 0.05`，持续 **40~60 ms**（不要设 0，会让物理/渲染抖）。
2. 恢复必须用不受缩放影响的计时器：
   `await get_tree().create_timer(0.05, true, false, true)` —— 第 4 参 `ignore_time_scale=true` 是关键，否则 0.05 s 会被 time_scale 拉成 1 s。
   - 查询关键词：`SceneTree create_timer ignore_time_scale Godot 4`
3. 触发限流：仅**击杀 / 暴击**，**CD ≥ 0.5 s**，1 秒内累计 ≤ 120 ms。
4. 视角输入写 `_input()`（不受 time_scale 影响）→ 顿帧期间视角仍跟手。
5. 所有游戏计时（技能 CD、刷怪、波次）用 `Time.get_ticks_msec()` 绝对时间戳，**不要**用 delta 累加、也不要用 `await create_timer()` 做 CD。
6. "减少眩晕"开关打开时，直接把 hitstop 强度置 0（**保留代码路径，只把强度调 0**，不要删除功能，方便玩家单独开回来）。

---

## 10. 需查证清单（v2 新增/沿用，按优先级）

| 优先级 | 查询关键词 | 影响 |
|---|---|---|
| 🔴 P0 | `Environment glow_enabled compatibility renderer Godot 4` | 决定发光特效方案与是否必须切渲染器 |
| 🔴 P0 | `GPUParticles3D compatibility renderer support Godot 4` | 决定特效池实现方式 |
| 🟠 P1 | `Node process_mode PROCESS_MODE_DISABLED Godot 4` | 对象池回收方式 |
| 🟠 P1 | `RingMesh Godot 4 inner_radius outer_radius orientation` | 罗盘环朝向 |
| 🟠 P1 | `ShapeCast3D force_shapecast_update get_closest_collision_safe_fraction Godot 4` | 闪现路径检测 |
| 🟠 P1 | `WorldBoundaryShape3D Godot 4` | 地面碰撞体 |
| 🟡 P2 | `Environment tonemap_mode AGX Godot 4`（引入版本） | 高发光下的曝光控制 |
| 🟡 P2 | `StandardMaterial3D emission_intensity vs emission_energy_multiplier Godot 4` | 自发光参数 |
| 🟡 P2 | `set_instance_shader_parameter Godot 4` | 精英怪染色，避免 new 材质 |
| 🟡 P2 | `CompositorEffect Compositor Godot 4.3` / `hint_screen_texture backbuffer Godot 4` | 运动模糊（MVP 不做，备查） |
| 🟡 P2 | `set_shader_parameter uniform array PackedVector2Array Godot 4` | 罗盘合批（后续优化） |
| 🟢 P3 | `Input set_use_accumulated_input Godot 4` | 鼠标手感（v1 已列） |
| 🟢 P3 | `SceneTree create_timer ignore_time_scale Godot 4` | 顿帧（v1 已列） |
| 🟢 P3 | `DisplayServer window_set_vsync_mode Godot 4` | 压测时关 vsync |

---

## 11. MVP 落地顺序（3D 侧，配合玩法案的 1–2 天）

| 步骤 | 3D 侧产出 | 依赖 |
|---|---|---|
| 1 | `main.tscn` + 竞技场（PlaneMesh + WorldBoundaryShape3D + 雾）+ `WorldEnvironment` | 无 |
| 2 | `player.tscn`（CharacterBody3D + Camera3D + 参数按 §7 修订后）+ 移动/冲刺/跳跃 | 1 |
| 3 | `EnemyManager` + 小鬼（low-poly + 自发光 + 程序化动画）+ O(n²) 分离 + 直线追击 | 1 |
| 4 | **`SpawnDirector`（扇区 + 站定惩罚 + 0.4 s 现形 + 波次）→ 立刻压测**（§1.4） | 3 |
| 5 | 主攻击：自研射线 vs 球 + 软锁定（3 档）+ 判定放大 0.6 m | 3 |
| 6 | 飞剑投射体 + 万剑诀 24 剑 | 5 |
| 7 | 闪现（ShapeCast3D + 0.20 s 插值 + FOV 脉冲 + 拖尾残影） | 2 |
| 8 | 地面罗盘（3D 环 + 8 标记） | 3 |
| 9 | 护体罡气（4 Hz 球查询 + 光环 shader） | 3 |
| 10 | `MotionComfort` 单例 + 眩晕设置页数据层（UI 交给 UI 负责人） | 2 |
