# 修仙幸存者 · 3D/FPS 技术可行性评估与实现约束清单

> 编制：3D 专家 路光影 ｜ 引擎：Godot 4.7.stable ｜ 平台：PC（键鼠为主）
> 本轮只出**约束与方案**，不含完整 `.gd` 代码。所有 API 名称均为 Godot 4.x 真实 API；凡我不能 100% 确认的，已标注 **【需查证：查询关键词】**，请主理人/团队在编辑器中核对后再落地。

---

## 0. 前置：版本核验（先做这一步）

工程 `project.godot` 中 `config/features = PackedStringArray("4.7", "GL Compatibility")`。
我的知识边界无法覆盖 4.7 的全部新增/变更项，动工前请执行一次：

```gdscript
print(Engine.get_version_info())   # 返回 dict: major/minor/patch/status/build/hash/string
```

- 查询关键词：`Engine get_version_info Godot 4`
- 本文所有建议以 **Godot 4.2~4.5 的稳定行为** 为基线编写；若 4.7 有渲染/导航相关破坏性变更，以官方文档为准。

---

## 1. 渲染器选型裁决

### 1.1 结论先行

| 项 | 裁决 |
|---|---|
| **推荐渲染器** | **`forward_plus`**（Forward+ / Vulkan） |
| 现状 `gl_compatibility` | **必须切换**（理由见 1.2） |
| `renderer/rendering_method.mobile` | 保留 `gl_compatibility`（PC 项目此项不生效，仅作保险） |
| 最低硬件门槛 | 支持 Vulkan 1.x 的独显 / 较新核显；**需在设置里提供"兼容性回退"开关** |

### 1.2 三渲染器对本项目关键需求的对比

| 能力 | **Forward+** | Mobile | **GL Compatibility** | 对本项目的权重 |
|---|---|---|---|---|
| 大量动态实例（draw call / 合批） | ✅ 强（MultiMesh + 视锥/遮挡剔除完整） | ✅ 中 | ⚠️ 弱（剔除与状态切换较慢） | 高 |
| Clustered 多光源（法术爆点、雷罚脉冲灯） | ✅ 上百动态灯 | ⚠️ 每物体受光数受限 | ⚠️ 每物体受光数受限 | 中高（修仙特效吃动态灯） |
| SSAO / SSR | ✅ | ❌ | ❌ | 中 |
| SDFGI（动态 GI） | ✅ | ❌ | ❌ | 中（洞府/野外场景氛围） |
| 体积雾 + 体积光（仙气/灵气光柱） | ✅ | ❌ | ❌（只有普通深度雾） | **高**（修仙观感核心） |
| Glow / Bloom（法术泛光） | ✅ | ✅ | ✅ | **高**，三者皆可 |
| FSR2 / 超分 | ✅ | ✅（部分） | ⚠️ 仅 FSR 1.0 / 双线性 | 中 |
| TAA | ✅（版本相关，见需查证） | 部分 | ❌ | 中（抗闪烁，敌人密集时重要） |
| GPUParticles3D | ✅（Compute） | ✅ | ⚠️ **能力可能受限/降级** | **高**（修仙特效主力） |
| Decal | ✅ | ✅ | 【需查证】 | 低 |
| CompositorEffect（自定义后处理，如剑气扭曲） | ✅（4.3+） | ✅ | ❌ | 中（后期做差异化观感） |
| 低端硬件兼容 | ⚠️ 需 Vulkan | — | ✅ OpenGL 兜底 | 低（PC 项目，但要有回退） |

- 【需查证：`GPUParticles3D compatibility renderer support Godot 4`】
- 【需查证：`Decal node compatibility renderer Godot 4`】
- 【需查证：`Environment TAA enabled project setting Godot 4`（TAA 在 4.x 各版本可用性/开关位置）】
- 【需查证：`CompositorEffect Compositor Godot 4.3`】

### 1.3 为什么 GL Compatibility 不能用

1. **没有体积雾/体积光** —— 修仙题材的"灵气/仙雾/光柱"是观感核心，Compatibility 只有 `Environment.fog_enabled` 的深度雾，做不出光柱。
2. **GPUParticles3D 可能降级/不可用** —— 几百个敌人的受击火花、剑气、雷罚若只能跑 CPUParticles3D，同屏量直接崩。
3. **遮挡剔除** —— `OccluderInstance3D` 烘焙遮挡在 Compatibility 下是否可用存疑【需查证：`OccluderInstance3D compatibility renderer Godot 4`】，而本项目场景里大量敌人会被地形/建筑遮挡，缺了它 fill rate 白烧。
4. **多光源受限** —— 修仙爆点效果天然是"一炸一堆灯"，clustered 是刚需。

> 一句话：`gl_compatibility` 是 Godot 的**兜底渲染器**（老硬件 / WebGL2），拿它做"PC 平台 + 同屏数百实体 + 重特效"的项目是把性能天花板砍掉一半。

### 1.4 切换代价与注意事项

| 项 | 说明 |
|---|---|
| 切换入口 | 项目设置 → `Rendering > Renderer > Rendering Method` → `forward_plus`（设置后**重启编辑器**） |
| 对应 project.godot 键 | `rendering/renderer/rendering_method="forward_plus"`、`rendering/renderer/rendering_method.mobile` |
| 首次启动卡顿 | Forward+ 会重新编译全部 shader 变体 → **首屏必须做"预热/加载页"**，在进入战斗前 `ResourceLoader.load()` 预载敌人/特效材质与粒子，或用一次性"试玩关"触发编译 |
| 需注意的回退 | 若代码里用了 Compatibility-only 或 Mobile-only 的分支，切换后需复查（当前工程 0 行游戏代码，**无历史包袱，切换成本≈0**） |
| 硬件兜底 | Forward+ 用 Vulkan；Vulkan 初始化失败时的自动回退行为【需查证：`Godot 4 rendering driver fallback opengl3 command line --rendering-driver`】。建议：启动时检测失败就弹提示并允许玩家在设置里手动切 `gl_compatibility` + 重启 |
| 目标帧率基线 | 1080p / 300 敌人 / 中等特效：**≥ 60 fps**（GTX 1650 级），**≥ 100 fps**（RTX 3060 级） |

---

## 2. 第一人称角色控制器

### 2.1 场景树（`res://scenes/player/player.tscn`）

```
Player (CharacterBody3D)                 # motion_mode=GROUNDED, up_direction=(0,1,0)
├── BodyShape (CollisionShape3D)         # CapsuleShape3D: radius=0.35, height=1.80
├── HeadAnchor (Node3D)                  # position.y = 1.65（眼高）
│   ├── Camera3D                         # fov=72, near=0.08, far=500, keep_aspect=KEEP_HEIGHT
│   ├── WeaponPivot (Node3D)             # 武器视觉后坐/摇摆挂点（不挂子弹逻辑）
│   │   └── WeaponModel (Node3D)         # 由 WeaponSystem 动态挂载
│   │       └── Muzzle (Marker3D)        # 枪口/施法点
│   └── EffectAnchor (Node3D)            # 护体罡气等跟随特效挂点
├── GroundCheck (RayCast3D)              # 备用落地/台阶检测（向下 0.3m，mask=World_Static）
├── HeadClearance (ShapeCast3D)          # 起身检测（蹲→站是否顶头）
└── PlayerStateMachine (Node)            # 状态机脚本，子节点按状态挂载
```

要点：
- **视角旋转放在 `_input()` 里处理**（鼠标/手柄 delta 逐事件累加），**移动放在 `_physics_process()`**。这样即使 `Engine.time_scale` 被顿帧压低，视角依然跟手 —— 这是 FPS 顿帧手感的关键。
- `_ready()` 中必须调用 **`Input.set_use_accumulated_input(false)`**（默认会把一帧内的鼠标移动合并成一个事件，FPS 下会让转身"发飘"）。查询关键词：`Input set_use_accumulated_input Godot 4`
- 鼠标模式：`Input.mouse_mode = Input.MOUSE_MODE_CAPTURED`；`InputEventMouseMotion.relative` 为**像素**增量。
- 手柄热插拔：监听 `Input.joy_connection_changed` 信号，断连自动暂停。

### 2.2 移动手感参数表（单位：米 / 秒）

| 参数 | 建议值 | 说明 |
|---|---|---|
| 走速 `walk_speed` | **5.5 m/s** | 幸存者类需要高机动，比传统 FPS 快 |
| 冲刺 `sprint_speed` | **8.5 m/s** | 与走速差 1.55×，视觉上要有推力感 |
| 蹲行 `crouch_speed` | **2.5 m/s** | 蹲下时 BodyShape.height → 1.20，眼高 → 1.05 |
| 地面加速度 | **45 m/s²** | 0→满速约 0.12 s |
| 无输入时地面阻尼 | **50 m/s²** | 停步约 0.11 s，不要拖泥带水 |
| 变向加速度（strafe 转向） | **90 m/s²** | 给"搓步"手感的关键，比前向加速度大 |
| 空中加速度 | **16 m/s²** | 低空中控制（不做 Quake air-strafe，避免玩家利用加速 bug） |
| 空中无输入阻尼 | **0.5 m/s²** | 保留惯性 |
| 重力（上升 / 下落） | **-20 / -28 m/s²** | 快落手感；下落更快减少"飘" |
| 跳跃初速 | **6.8 m/s**（跳高约 1.15 m） | 公式 `v0 = sqrt(2 * g_up * h)` |
| 可变跳跃高度 | 松键时 `velocity.y *= 0.45` | 点按小跳 / 长按高跳 |
| Coyote Time | **0.12 s** | |
| 跳跃输入缓冲 | **0.12 s** | |
| `floor_max_angle` | **50° = 0.873 rad** | 默认约 45°，放宽到 50° 走坡更顺 |
| `floor_snap_length` | **0.30** | 下坡不弹跳（默认值以编辑器为准，需按地形调） |
| `max_slides` | **4** | 默认 6，降到 4 省开销 |
| `safe_margin` | **0.02** | 防卡缝 |
| 物理层 | 玩家 `collision_layer = 2(Player_Body)`，`collision_mask = 1(World_Static) \| 7(Trigger_Zone)` | **不与敌人做物理碰撞**（见 §3.4） |

### 2.3 防眩晕相机参数（本项目必须做，且必须给选项）

| 项 | 基线值 | **硬上限** | 说明 |
|---|---|---|---|
| 垂直 FOV `Camera3D.fov` | **72°** | 单局瞬时 ≤ **88°** | 72°@16:9 ≈ 水平 104°，已是宽视野；再大边缘畸变会诱发不适 |
| 动态 FOV 幅度 | 冲刺 **+5°**、御剑 **+8°**、闪现脉冲 **+10°** | 叠加后 ≤ **88°** | 用 `move_toward()` 逼近，速率 ≤ **25 °/s** |
| 鼠标灵敏度 | **0.00065 rad/px**（≈ 30 cm/360° @800 DPI） | 滑块 **0.20× ~ 3.00×** | 换算：`rad_per_px = 2π / (目标像素数)`；开镜/瞄准 × **0.6** |
| 手柄视角角速度 | 基础 **3.5 rad/s**（≈200°/s），推满 **9.0 rad/s** | — | 响应曲线指数 **1.8**，死区 **0.18**（`InputMap.action_set_deadzone`） |
| Head Bob 垂直幅度 | **0.030 m** | **0.035 m** | **2 步一个周期**（步频 = 速度 / 1.55 m），走速 5.5 → 约 1.8 Hz |
| Head Bob 水平幅度 | **0.015 m** | **0.020 m** | 与垂直相位差 90°（8 字形） |
| Head Bob Roll | **0.5°** | **0.8°** | 滞空/静止时 0.25 s 内衰减到 0 |
| 受击镜头晃动 | 单轴 **≤ 1.2°** | **2.0°** | 指数衰减，≤ **0.18 s** 归零；三轴噪声相位错开 |
| 开火后坐（视觉） | 垂直 **≤ 1.5°/发**，水平 **±0.4°** | **2.5°** | **0.12~0.20 s** 回正；连发时"视觉后坐"与"弹道后坐"分离，视觉后坐不累积超过 4° |
| **镜头晃动频率** | **≤ 7 Hz** | **绝对不超过 10 Hz** | >10 Hz 抖动是强致晕源；用低频噪声/正弦叠加，不要逐帧随机 |
| 屏幕闪白（雷罚/爆点） | 亮度增量 ≤ **0.35**，时长 ≤ **0.10 s** | 同屏闪烁 **≤ 3 Hz** | 光敏性风险：闪烁避开 **15~25 Hz** 频段 |

**必做的可访问性选项（设置面板）**：
- FOV 滑条 **60 ~ 100**
- Head Bob 强度 **0 / 50 / 100%**
- 屏幕震动强度 **0 / 50 / 100 / 150%**
- 闪光削减开关（把闪白改为边缘渐晕）
- 恒定中心准星（可选）

### 2.4 御剑 / 闪现 / 冲刺类位移技能要点

| 技能 | 实现要点 | 关键 API |
|---|---|---|
| **冲刺（持续）** | 改速度上限 + FOV +5 + 轻微后拉武器；非瞬时冲量 | 改 `walk_speed→sprint_speed`，不要加 Impulse |
| **闪现 / 瞬步** | ① 先用 `ShapeCast3D`（胶囊 shape）从起点扫到目标点，命中则把距离缩短到命中点前 0.4 m；② **碰撞体瞬移**（`global_position = target`），但**相机在 0.10~0.14 s 内插值跟随**——第一人称瞬移会强烈不适；③ 期间关 bob、FOV 脉冲 +10°（0.12 s 升 / 0.20 s 落）、roll 4° | `ShapeCast3D.target_position / collision_mask / force_shapecast_update() / get_collision_point()`；`Node3D.global_position` |
| **御剑（持续飞行）** | 切 `CharacterBody3D.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING`（`up_direction` 置零）；飞行速度 **14~18 m/s**，加减速 **25 m/s²**；FOV **+8**；**禁止**强径向模糊（致晕），速度感用"粒子拉丝 + 轻微视野边缘渐晕 + 音效"表达 | `CharacterBody3D.motion_mode`（枚举 `MOTION_MODE_GROUNDED` / `MOTION_MODE_FLOATING`）；【需查证：`CharacterBody3D motion_mode floating Godot 4` 与飞行下 `move_and_slide()` 行为】 |
| 落地缓冲 | 御剑落地按垂直速度做一次 0.15 s 的相机下沉（≤ 0.12 m）+ 0.3 s 移速惩罚 15% | — |

---

## 3. 大规模敌人性能架构（本项目成败所系）

设计目标：**同屏 300 敌人 + 60 fps**，且能撑到 500。

### 3.1 总体架构：三层分离

```
敌人 = 逻辑数据(SoA 数组)  +  渲染(MultiMesh)  +  可选碰撞代理(不入物理世界)
		^EnemyManager 统一调度            ^按 chunk 分块            ^自研均匀网格做查询
```

**核心原则：敌人不是 `Node3D`，不进场景树，不进物理服务器。**
每个敌人只是 `EnemyManager` 里几个 `PackedFloat32Array` 的下标（x,y,z, hp, state, timer...）。`EnemyManager` 一个 `_physics_process()` 管全部。

> 判据：只有"需要独立动画状态机 + 独立子节点"的 Boss / 精英（同屏 ≤ 8 个）才用真正的 `CharacterBody3D`/`Node3D` 节点；杂兵全部走数据数组。

### 3.2 对象池设计

| 池 | 预热（进关时创建） | 峰值容量 | 备注 |
|---|---|---|---|
| 敌人逻辑槽 | **256** | **512** | 纯数据，成本极低，多给无妨 |
| 敌人渲染实例（MultiMesh） | 每 chunk 64 | 全图 **512** | 见 3.3 |
| 玩家投射体 | **256** | **1024** | 纯数学积分，非物理 |
| 敌人投射体 | **128** | **512** | |
| 伤害数字 | **128** | **384** | 一个 `MultiMeshInstance3D` + 数字图集一次画完 |
| 粒子特效（每种类型） | **16** | **48** | 复用 `GPUParticles3D`，`emitting=false` + `restart()` |
| 掉落物 / 灵石 | **64** | **256** | |
| 残骸 / 尸体（假阴影 quad） | **32** | **128** | 用共享 quad，不用 decal |
| **同时动态 OmniLight3D** | 0 | **16** | 超了就排队/丢弃最旧 |

池化要点：
- **预热必须在加载页做**，战斗中绝不 `instantiate()` / `queue_free()`。
- 死亡流程：`hp<=0` → 播放死亡表现（0.3~0.6 s）→ 直接把槽位标记 `free` 回池，**不要等动画结束再 free**，动画由渲染层异步播。
- 用 `MultiMesh.visible_instance_count` 动态收缩，未使用槽位设 `Transform3D` 缩放为 0（而不是把 `instance_count` 改来改去，`instance_count` 变化会重建缓冲区）。
  - 查询关键词：`MultiMesh visible_instance_count instance_count buffer Godot 4`

### 3.3 MultiMeshInstance3D：什么时候用 / 不用

| 场景 | 判据 | 结论 |
|---|---|---|
| 同屏 ≥ 50 个**外观相同**的杂兵 | 共享 mesh + 共享材质 | ✅ **必须用** `MultiMeshInstance3D` |
| 需要**骨骼动画**（`Skeleton3D` / `AnimationMixer`） | MultiMesh 不能带骨骼 | ❌ 不用 → 改用 **VAT（顶点动画纹理）**：把骨骼动画烘进纹理，shader 里按帧采样；逐实例帧号写进 `MultiMesh` 的 custom data |
| 需要**逐实例差异化**（颜色/受击闪白/阶段） | 用 `use_custom_data` + shader `INSTANCE_CUSTOM` | ✅ 可解决 |
| 数量 < 8 且需要复杂行为 | Boss/精英 | ❌ 用普通节点 + 骨骼动画 |
| 需要真实物理碰撞 | MultiMesh 无碰撞 | ❌ 交给自研网格（§3.4） |
| 需要**逐实例视锥剔除** | MultiMesh 整体一个 AABB，要么全画要么不画 | ⚠️ **必须按空间分块** |

**分块方案（关键）**：把地图切成 **32 m × 32 m** 的格子，每格一个 `MultiMeshInstance3D`（容量 64）。这样：
- 视锥剔除仍然有效（背后的格子整块剔除）；
- 每块只有一个 draw call，300 敌人 ≈ **5~12 个 draw call**；
- 敌人跨格移动时做一次"槽位迁移"（从 A 块 free、B 块 alloc），用滞回避免边界抖动。

实现 API：
- `MultiMesh`（`mesh`、`transform_format=TRANSFORM_3D`、`use_colors`、`use_custom_data=true`、`instance_count`、`visible_instance_count`）
- `MultiMesh.set_instance_transform(i, t)` / `set_instance_color(i, c)` / `set_instance_custom_data(i, Color)`
- 更快路径（跳过 Node 开销）：`RenderingServer.multimesh_instance_set_transform()` / `multimesh_instance_set_custom_data()` / `multimesh_set_visible_instances()`
- shader 侧读逐实例数据：`INSTANCE_CUSTOM`（spatial shader 内置）。查询关键词：`INSTANCE_CUSTOM spatial shader Godot 4 MultiMesh custom data`

### 3.4 碰撞与物理：几百个敌人怎么不炸

**结论：杂兵完全不进物理服务器。** 用自研**均匀网格（uniform grid）**做空间查询。

| 方案 | 判据 | 结论 |
|---|---|---|
| `CharacterBody3D` + `move_and_slide()` × 300 | 每体每帧一次碰撞求解 + broadphase | ❌ **绝对不用**。300 个 dynamic body 会让 `PhysicsServer3D` 成为主瓶颈 |
| `Area3D`（`monitoring=true`） | 仍注册在 broadphase，靠信号回调 | ❌ 不用。300 个 Area3D + 信号回调 = 回调风暴 + GC 抖动 |
| `Area3D`（`monitorable=true, monitoring=false`）+ 轮询 `get_overlapping_bodies()` | 折中 | ⚠️ 仅在"必须用物理查询"时；数量 ≤ 64 时可用 |
| **自研均匀网格 + 球体/胶囊解析判定** | 敌人是"圆柱近似"，只需距离判定 | ✅ **推荐** |

自研网格设计：
- 单元格 **4 m**（略大于最大敌人直径的 2 倍），`Dictionary[Vector3i] -> PackedInt32Array`（槽位索引）。
- 每 tick：清空 + 重插（300 次插入 ≈ 微秒级）；查询只扫 3×3×1 邻格。
- 敌人间分离（不重叠）：**每帧只对"最近 3 个邻居"做软推开**，推开量 = `(r_sum - d) * 0.5 * 0.35`，且分离力上限化，避免抖动。这是 boids separation 的简化版，足够"割草观感"。
- 敌人 vs 静态地形：不做真实碰撞；用一张**离线的"可行走网格/距离场"**（与 §3.5 流场共用）保证不穿墙；极端情况用单次 `RayCast3D` 兜底（限流：每帧 ≤ 8 次）。

物理引擎选择（对玩家 + 少量 Boss 而言）：
- 默认 `GodotPhysics3D` 够用；若后期 Boss/物理道具变多，换 **Jolt Physics**（GDExtension，Asset Library 里 `godot-jolt`），大额物理场景快很多。查询关键词：`Project Settings Physics 3D Physics Engine Jolt GDExtension Godot 4`
- `physics/common/physics_ticks_per_second = 60`；**`physics/common/max_physics_steps_per_frame = 4`**（默认 8，改为 4 防止卡顿死亡螺旋）。

### 3.5 AI 更新分帧（Budget Scheduler）

**规则 1：敌人自身不写 `_process()` / `_physics_process()`。** 全部由 `EnemyManager` 循环，避免 300 次脚本回调开销（Godot 的 per-node 脚本回调本身就有固定开销）。

**规则 2：每帧有时间预算，不是有数量预算。**

| 项 | 建议值 |
|---|---|
| 每帧 AI 时间预算 | **1.5 ~ 2.5 ms** |
| 每帧最多完整 AI tick 数 | **32** |
| 调度方式 | 按索引 round-robin + 起始偏移 `randi()` 抖动，避免同帧全量重算 |
| 预算测量 | `Time.get_ticks_usec()` 在循环内每 16 个检查一次，超预算立即 break，剩余下帧继续 |

**规则 3：距离 LOD 决定 tick 频率**

| 距玩家距离 | AI 频率 | 行为内容 |
|---|---|---|
| **≤ 20 m** | **20 Hz** | 完整：转向、攻击判定、分离、动画混合 |
| 20 ~ 50 m | **8 Hz** | 简化：转向 + 移动，攻击判定降级 |
| 50 ~ 90 m | **3 Hz** | 只更新移动方向 + 位置积分 |
| **> 90 m** | **1 Hz** | 仅位置积分（直线朝玩家） |

**规则 4：渲染 LOD**（与 AI LOD 解耦，用 `GeometryInstance3D` 的 visibility range 或自研切换）

| 距离 | 表现 |
|---|---|
| ≤ 25 m | 完整 VAT 动画 mesh（三角面 ≤ 1200） |
| 25 ~ 60 m | LOD1（三角面 ≤ 400），动画帧率减半 |
| 60 ~ 120 m | LOD2：billboard / 4 面极简（≤ 60 面） |
| > 120 m | 不渲染（`visible_instance_count` 收缩） |

- `GeometryInstance3D` 相关属性：`visibility_range_begin` / `visibility_range_end` / `visibility_range_fade_mode` / `visibility_range_begin_margin` / `visibility_range_end_margin`、`lod_bias`、`extra_cull_margin`。
- 【需查证：`GeometryInstance3D visibility_range_begin Godot 4` 与 `MultiMeshInstance3D` 是否支持 visibility range（MultiMesh 是整体剔除，可能不适用）】
- 【需查证：`Godot 4 mesh LOD import generate LODs glTF`（导入时自动生成 LOD 的选项名）】

### 3.6 寻路：`NavigationAgent3D` 用不用？

**结论：杂兵不用 `NavigationAgent3D`。用"以玩家为源的流场（Flow Field）"。**

理由：所有敌人都朝**同一个目标（玩家）**移动 —— 这是幸存者类的本质。给每个敌人跑一次 A* 是纯浪费。

| 方案 | 判据 | 结论 |
|---|---|---|
| `NavigationAgent3D` × 300 + `avoidance_enabled=true` | RVO 避让是 O(n²) 邻域查询，且每 agent 持有路径 | ❌ **不用**。300 agent 的 avoidance 会直接卡死 |
| `NavigationAgent3D` × 300，关 avoidance，路径每 1 s 重算 | 每次 `get_next_path_position()` 背后是 A* | ❌ 不用。300 次 A* / 秒 依然贵 |
| `NavigationServer3D` 服务器级查询 + 节流 | 省掉节点开销 | ⚠️ 仅当必须处理复杂绕障地形时 |
| **流场（Dijkstra/BFS 距离场）** | **单一目标、地形网格化** | ✅ **推荐** |

流场方案要点：
- 把可行走区域栅格化（**1.0 m 或 1.5 m 一格**），用 `NavigationRegion3D` 烘焙出的导航网格**离线**生成栅格（或自己采样）。
- 每 **0.25 s**（玩家移动超过 2.0 m 时触发）从玩家所在格跑一次 **Dijkstra / BFS**（8 邻域），得到"到玩家的距离场"；再对每格算一次梯度方向 → 方向场。
- 敌人每 tick：`dir = 方向场[所在格]`（**O(1) 查表**）。300 个敌人的寻路成本 ≈ 300 次数组索引。
- 地图 128×128 格 = 16384 格，一次 Dijkstra 在 GDScript 约 **1~3 ms**，每 0.25 s 一次完全可接受；若嫌慢可放到 `Thread` 上跑（双缓冲交换）。
- 局部避障由 §3.4 的"软推开 separation"负责，不再需要 RVO。

若坚持用 Godot 导航系统，关键 API（用于生成栅格 / 少量精英单位）：
- `NavigationRegion3D`、`NavigationAgent3D`（`target_position`、`get_next_path_position()`、`path_desired_distance`、`target_desired_distance`、`max_speed`、`radius`、`neighbor_dist`、`avoidance_enabled`、`velocity_computed`）
- `NavigationServer3D.map_get_path()`、`NavigationPathQueryParameters3D` / `NavigationPathQueryResult3D`
- 【需查证：`NavigationServer3D thread safe query Godot 4`（服务器级导航查询能否在工作线程调用）】
- 【需查证：`NavigationServer3D map_get_closest_point Godot 4`（把任意点吸附到导航面，用于生成栅格）】

### 3.7 Draw Call 与合批

目标：**3D draw call ≤ 120（不含阴影 pass）**

| 手段 | 做法 |
|---|---|
| **敌人合批** | 全部走 §3.3 的 chunk 化 MultiMesh（5~12 calls） |
| **材质共享** | 每种敌人**只有 1 个 `ShaderMaterial`**；变体（精英/Boss 染色）用 `INSTANCE_CUSTOM` 在 shader 内分支，不要 new 材质 |
| **贴图图集** | 敌人 albedo + normal 各一张 **512×512 图集**（4×4 变体）；开启 VRAM 压缩（桌面用 BPTC）：`rendering/textures/vram_compression/import_s3tc_bptc` |
| **关闭敌人实时阴影** | 敌人**不投影**（`cast_shadow = SHADOW_CASTING_SETTING_OFF`）；用一张共享的"贴地圆形假阴影"quad（同样走 MultiMesh） |
| **假阴影合批** | 所有敌人的假阴影放在**同一个** MultiMesh 里 |
| **伤害数字** | 一个 MultiMesh + 数字图集，一次 draw call 画完所有飘字 |
| **特效** | 每种特效一个共享 `GPUParticles3D` 池；禁止每个敌人身上挂粒子 |
| **静态场景** | 地形/建筑尽量合并 mesh 或用 `GridMap`；`GridMap` 对同材质 tile 有内建合并优势 |
| 半透明排序 | 半透明物体无法合批且过绘严重 → 见 §5 overdraw 预算 |

> 注意：Godot 4 的 3D 渲染**没有**类似 2D 的自动动态合批；可靠的合批只有 MultiMesh / 服务器级 instance。若对"同 mesh+同材质是否自动实例化"存疑：【需查证：`Godot 4 3D automatic instancing batching MeshInstance3D draw call`】—— 但不要依赖它，直接上 MultiMesh。

---

## 4. 战斗与技能系统（FPS 视角）

### 4.1 命中判定方式选型

| 方式 | 适用场景 | 单次开销 | 上限建议 |
|---|---|---|---|
| **`PhysicsRayQueryParameters3D` + `intersect_ray()`**（hitscan） | 精准武器、单体法术、瞄准辅助射线 | 低（几十 μs） | **每帧 ≤ 20 次** |
| **`PhysicsShapeQueryParameters3D` + `intersect_shape()`** | 小范围 AoE（半径 ≤ 3 m 的爆点） | 中 | **每帧 ≤ 4 次** |
| **自研网格距离判定（推荐主力）** | 一切高频/大面积判定 | 极低（纯数组扫描） | 半径 5 m 内约 300 次距离比较 ≈ 可忽略 |
| **`Area3D` + 信号** | 少量、低频、需要物理响应的交互 | 回调开销高 | **同屏 ≤ 32 个** |
| **`Area3D` + 轮询 `get_overlapping_bodies()`** | 折中 | 中 | ≤ 64 个 |
| **投射体（纯数学积分）** | 飞剑、法术弹、敌人远程 | 极低（每帧位移 + 线段判定） | 1024 个并发 |

推荐组合：**玩家攻击用 hitscan + 自研网格；敌人攻击用投射体 + 自研网格；不要用 `Area3D`。**

关键 API（均为真实存在的 Godot 4 API）：
```gdscript
var q := PhysicsRayQueryParameters3D.create(from, to, collision_mask, exclude_array)
var hit := get_world_3d().direct_space_state.intersect_ray(q)
# 可选：q.hit_from_inside / q.hit_back_faces / q.collide_with_areas / q.collide_with_bodies
```
- `World3D.direct_space_state`、`PhysicsDirectSpaceState3D.intersect_ray()` / `intersect_point()` / `intersect_shape()` / `cast_motion()` / `get_rest_info()`
- `ShapeCast3D` 节点（投射体连续检测防穿透）
- 查询关键词：`PhysicsRayQueryParameters3D create intersect_ray Godot 4`、`PhysicsShapeQueryParameters3D intersect_shape Godot 4`

**连续碰撞（防高速穿透）**：投射体速度 > 30 m/s 时，用"上一帧位置 → 当前位置"的**线段 vs 球体最近点距离**判定，而不是点判定；或 `ShapeCast3D`。

### 4.2 自动攻击 vs 手动瞄准

幸存者类需要"自动攻击"，但在 FPS 下直接自动开火会让玩家失去参与感。推荐**混合模型**：

| 层 | 行为 |
|---|---|
| **手动瞄准** | 玩家控制准星方向，射线/hitscan 命中判定，伤害全额（×1.0） |
| **自动锁定（辅助，非自动开火）** | 每 **0.1 s** 计算一次"准星邻域内最优目标"：分数 = `角度偏离权重 × 0.7 + 距离权重 × 0.3`，取 FOV 内角度偏离 **≤ 12°**、距离 **≤ 40 m** 的最优目标；高亮描边（shader fresnel），并把"实际弹道"**软吸附**到该目标（吸附角 ≤ 3°） |
| **法宝自动攻击** | 独立于瞄准：护体罡气/环绕飞剑按自己的 CD 自动触发，用自研网格选目标（最近的 N 个）。**这才是"幸存者感"的来源** |

实现要点：
- 目标选择不要每帧全扫 300 个：用 §3.4 的网格做"锥形查询"（只查玩家朝向前方 40 m 的格子）。
- 锁定目标**每 0.1 s 更新一次** + 目标存活校验，避免"锁空气"。
- 软吸附务必**限制角度**（≤3°），否则玩家会觉得"枪不受控"。

### 4.3 三类技能的实现方式

| 技能 | 类型 | 推荐实现 | 要点 |
|---|---|---|---|
| **飞剑** | 追踪投射体 | 纯数学投射体（非物理）：`Node3D` 或纯数据 + MultiMesh 渲染 | ① 转向用 `Quaternion.slerp()` 限速（转向速率 ≤ 240 °/s，追踪感才有"剑意"）；② 命中用线段 vs 球；③ 池化 256；④ 每把剑独立 `lifetime` 2.5 s；⑤ 拖尾用一个共享 `GPUParticles3D` 或 ribbon（`ImmediateMesh`/`MeshInstance3D` + 动态顶点） |
| **雷罚** | 天降 AoE | 范围判定 + 一次性表现 | ① 判定：自研网格半径查询（半径 4~6 m），**一次性**结算，不做持续 DoT 轮询；② 表现：一根从天而降的柱子 mesh（缩放动画 0.08 s 展开）+ 一个 `GPUParticles3D` + 1 个 `OmniLight3D` 脉冲（0.12 s，同时动态灯 ≤ 16）；③ 闪白遵守 §2.3 上限；④ 有 0.35 s 的预警圈（给玩家反应时间，也是防眩晕） |
| **护体罡气** | 环绕持续 AoE | 低频轮询 + 跟随特效 | ① **不逐帧判定**：每 **0.25 s** 对半径内敌人结算一次伤害（用自研网格）；② 视觉：跟随玩家的球壳 `MeshInstance3D`，`StandardMaterial3D`/`ShaderMaterial` 做 fresnel + 噪声流动，`transparent` + `cull_mode=CULL_DISABLED`? 注意 **cull disabled 会让 overdraw 翻倍，慎用**；③ 半透明排序：设 `render_priority`（`Material.render_priority`）让它稳定在最后绘制 |

半透明特效统一注意：`ShaderMaterial` 上用 `blend_mix` + `depth_draw_never`（`StandardMaterial3D.transparency` / `Material` 的 `render_priority`、shader 的 `render_mode blend_add, depth_draw_never, cull_back`）。查询关键词：`spatial shader render_mode blend_add depth_draw_never Godot 4`

### 4.4 命中反馈

| 反馈 | 做法 | 上限 |
|---|---|---|
| **受击闪烁** | 通过 `MultiMesh.set_instance_custom_data()` 写入"闪白强度 + 剩余时间"，shader 里 `mix(albedo, white, flash)` | 0.12 s |
| **击退** | 敌人加一次速度冲量（衰减 0.25 s），**普通杂兵击退位移 ≤ 0.35 m**（太大会让割草手感散） | 精英/Boss 免疫 |
| **数字飘字** | 单个 MultiMesh + 数字图集，向上飘 0.6 m、0.8 s 淡出 | 同屏 ≤ 128 个，超量丢弃最旧 |
| **顿帧 hitstop** | 见下 | ≤ 90 ms |

### 4.5 顿帧（Hitstop）在 FPS 下的实现要点（易翻车点）

1. **只压 `Engine.time_scale`，不要真的冻结**：`Engine.time_scale = 0.05`，持续 **40~90 ms**。完全冻结（0）会让物理与渲染抖动。
2. **恢复必须用不受 time_scale 影响的计时器**：
   ```gdscript
   Engine.time_scale = 0.05
   await get_tree().create_timer(0.08, true, false, true)  # process_always=true, process_in_physics=false, ignore_time_scale=true
   Engine.time_scale = 1.0
   ```
   `SceneTree.create_timer(time_sec, process_always, process_in_physics, ignore_time_scale)` —— 第 4 个参数 `ignore_time_scale=true` 是关键，否则你会等一个被缩放后的 0.08 s（实际变成 1.6 s）。
   - 查询关键词：`SceneTree create_timer ignore_time_scale Godot 4`
3. **触发频率必须限流**：只在"击杀 / 重击 / 暴击"触发，**CD ≥ 0.5 s**；普通命中不触发。每 0.1 s 触发一次的顿帧 = 强烈不适 + 手感糊。
4. **视角必须保持跟手**：视角旋转写在 `_input()` 里（§2.1），不受 `time_scale` 影响 —— 这是顿帧不晕的核心。
5. **UI / 计时器不能受影响**：所有游戏逻辑计时（技能 CD、刷新计时）用 `Time.get_ticks_msec()` 记录**绝对时间戳**，不要用 `delta` 累加，也不要用 `await create_timer()` 做技能 CD。
6. **连杀顿帧叠加上限**：单次最多 90 ms，1 秒内累计顿帧时长 ≤ 150 ms。

---

## 5. 视口与分辨率建议

### 5.1 推荐档位

| 档位 | `scaling_3d_mode` | `scaling_3d_scale` | 说明 |
|---|---|---|---|
| **均衡（推荐为默认）** | `FSR`（FSR 1.0） | **0.85** | 1632×918 内部分辨率上采样到 1080p；对"半透明加法特效密集"的场景收益最大，观感几乎无损 |
| 高 | BILINEAR | **1.00** | 原生 1080p |
| 低 | BILINEAR / FSR | **0.67** | 1286×724 |
| 上限 | — | **≤ 1.00** | 本项目**不建议超采样**（>1.0），数百实体下代价远大于收益 |

- 项目设置路径：`Rendering > Scaling 3D > Mode` / `Scale`；键名 `rendering/scaling_3d/mode`、`rendering/scaling_3d/scale`。
- **FSR2 需要 Compute**（Forward+ / Mobile 可用，Compatibility 不可用）：【需查证：`rendering scaling_3d_mode fsr2 Godot 4`】——若 4.7 支持且 GPU 够，FSR2 在 0.77 下的画质优于 FSR1 0.85，可加为"质量档"。
- **不要**把 `rendering/scaling_3d/scale` 与 `viewport` 的 `size` 混淆：前者缩放 3D 渲染目标，后者是窗口尺寸（本项目锁 1920×1080，全屏独占/无边框由玩家选）。

### 5.2 动态分辨率

- 监测 `Engine.get_frames_per_second()`（或自己滑动平均最近 30 帧），每 **1.0 s** 判定一次，带**滞回**（掉到 55 fps 以下降档，回到 70 fps 以上升档），阶梯：`1.00 → 0.85 → 0.75 → 0.67`。
- 帧率上限：`Engine.max_fps`（提供 60 / 120 / 144 / 不锁 选项）；VSync 通过 `DisplayServer.window_set_vsync_mode()` 暴露给玩家。
  - 查询关键词：`DisplayServer window_set_vsync_mode Godot 4`

### 5.3 抗锯齿（同屏大量小目标时的取舍）

| 方案 | 建议 |
|---|---|
| MSAA | `rendering/anti_aliasing/quality/msaa_3d`：**2×** 起步，4× 为高画质。**开销随分辨率线性上升**，0.85 缩放 + 2× MSAA 是甜点 |
| FXAA | `rendering/anti_aliasing/quality/screen_space_aa`：低端档开启（便宜但糊） |
| TAA | 【需查证：`Godot 4 TAA Environment taa_enabled project setting`】—— 若可用，TAA 对"大量敌人边缘爬动闪烁"改善最大，但会引入拖影，FPS 下建议默认关、高画质档可开 |

### 5.4 Overdraw 预算（修仙特效的真正瓶颈）

- 加法混合粒子同屏覆盖面积 **≤ 屏幕面积的 2.5 倍**（经验值）。
- 单个粒子系统 `amount` 上限：普通命中 **24**；爆点 **96**；雷罚 **160**。
- 粒子 `lifetime` 尽量短（0.25~0.9 s），避免"长命粒子堆积"。
- 大范围柔光特效（罡气罩、剑气）**优先用 mesh + shader 噪声**，而不是堆粒子。

---

## 6. Godot 编辑器配置步骤（清单化）

### 6.1 渲染（`项目设置 > Rendering`）

- [ ] `Renderer > Rendering Method` = **`forward_plus`**（重启编辑器）
- [ ] `Renderer > Rendering Method (Mobile)` 保留 `gl_compatibility`
- [ ] `Scaling 3D > Mode` = `FSR`，`Scale` = **0.85**
- [ ] `Anti Aliasing > Quality > MSAA 3D` = **2×**
- [ ] `Anti Aliasing > Quality > Screen Space AA` = 低端档 `FXAA`，其余 `Disabled`
- [ ] `Textures > VRAM Compression > Import S3TC/BPTC` = **On**（桌面）
- [ ] `Limits > Rendering > Max Renderable Elements` / `Max Lights Per Object`：按需上调（默认值以编辑器为准）
  - 【需查证：`rendering limits rendering max_renderable_elements Godot 4`】
- [ ] `Occlusion Culling`：确认启用（场景放 `OccluderInstance3D` 并 Bake）
  - 【需查证：`rendering occlusion culling project setting Godot 4`】
- [ ] 场景里加 `WorldEnvironment`（`Environment`：`glow_enabled=true`、`glow_intensity≈0.6`、`glow_bloom≈0.25`、`glow_hdr_threshold≈0.9`、`tonemap_mode` 建议 `AGX` 或 `Filmic`；`fog_enabled=true`、`fog_density≈0.006`；`volumetric_fog_enabled` 高画质档开）
  - 关键属性：`Environment.glow_enabled / glow_intensity / glow_bloom / glow_hdr_threshold / glow_levels/* / glow_blend_mode / tonemap_mode / fog_enabled / fog_density / fog_light_color / volumetric_fog_enabled / ssao_enabled / ssr_enabled / sdfgi_enabled`

### 6.2 物理层命名（`项目设置 > Layer Names > 3D Physics`）

| 层 | 名称 | 说明 |
|---|---|---|
| 1 | `World_Static` | 地形 / 建筑 / 静态障碍 |
| 2 | `Player_Body` | 玩家胶囊 |
| 3 | `Player_Hitbox` | 玩家受击盒（Area3D，仅 Boss 阶段用） |
| 4 | `Enemy_Body` | 敌人（**默认不入物理，预留**） |
| 5 | `Enemy_Projectile` | 敌人远程（预留） |
| 6 | `Pickup` | 掉落物（Area3D，monitorable） |
| 7 | `Trigger_Zone` | 触发器 / 关卡事件区 |
| 8 | `Aim_Target` | hitscan 射线目标层（敌人 hitbox 代理） |
| 9 | `No_Collide_Visual` | 纯视觉/特效，`Layer 0`（不参与） |
| 10 | `Debris` | 尸体 / 残骸（可选） |

碰撞矩阵（mask）：
- `Player_Body` → `World_Static(1)` + `Trigger_Zone(7)`。**默认不含 Enemy_Body**（见 §3.4）
- `Aim_Target` 射线只查 `8`
- `Pickup` → `Player_Body(2)`

### 6.3 物理与主线程

- [ ] `Physics > Common > Physics Ticks Per Second` = **60**
- [ ] `Physics > Common > Max Physics Steps Per Frame` = **4**
- [ ] 若换 Jolt：`Physics > 3D > Physics Engine` = 扩展（需先装 GDExtension）

### 6.4 输入映射（`项目设置 > Input Map`）— 动作名清单

```
移动/姿态
  move_forward      W / ↑ / 左摇杆-Y-
  move_back         S / ↓ / 左摇杆-Y+
  move_left         A / ← / 左摇杆-X-
  move_right        D / → / 左摇杆-X+
  jump              Space / 手柄 A(南)
  sprint            Shift(左) / 左摇杆按下 L3
  crouch            Ctrl(左) / C / 手柄 B(东)
  dash              Shift(左)双击 或 Alt / 手柄 LT? （建议独立键：Q 或 鼠标侧键）
视角
  look_left / look_right / look_up / look_down     # 仅手柄/键盘备用，鼠标走 raw motion
战斗
  fire              鼠标左键 / 手柄 RT
  alt_fire          鼠标右键 / 手柄 LT
  reload            R / 手柄 X(西)
  weapon_next       鼠标滚轮上 / 手柄 D-Pad 右
  weapon_prev       鼠标滚轮下 / 手柄 D-Pad 左
  weapon_slot_1..3  1 / 2 / 3
技能
  skill_1           Q   （飞剑）
  skill_2           E   （雷罚）
  skill_3           R?  → 与 reload 冲突，改用 F  （护体罡气）
  skill_4           V
  ultimate          X   （神通/大招）
界面
  pause             Esc
  build_ui          Tab      （局内 Build / 功法选择）
  toggle_debug      F3
```

- 用 `InputMap.action_set_deadzone("move_forward", 0.18)` 之类为手柄轴设死区（查询关键词：`InputMap action_set_deadzone Godot 4`）。
- 移动统一读取：`Input.get_vector("move_left", "move_right", "move_forward", "move_back")`（查询关键词：`Input get_vector Godot 4`）。
- 手柄热插拔：`Input.joy_connection_changed` 信号。

### 6.5 目录约定（建议，避免后期混乱）

```
res://
├─ scenes/
│  ├─ player/player.tscn
│  ├─ enemies/            # Boss/精英真节点；杂兵只有 mesh+material 资源
│  ├─ levels/
│  └─ fx/
├─ scripts/
│  ├─ core/               # EnemyManager / ObjectPool / FlowField / SpatialGrid
│  ├─ player/
│  └─ combat/
├─ resources/             # .tres：敌人配置、技能配置、波次配置
├─ shaders/
└─ docs/                  # 本文档
```

---

## 7. 风险清单（Top 7）

| # | 风险 | 触发条件 | 规避手段 |
|---|---|---|---|
| **1** | **同屏实体量导致帧率崩溃（CPU + GPU 双爆）** | 300 敌人各自 `Node3D` + `_process` + 独立材质 + 骨骼动画 | ① 敌人做成 SoA 数据数组，无独立脚本回调；② 渲染全走 chunk 化 MultiMesh + VAT 动画；③ 单一共享 ShaderMaterial + 图集；④ **第 2 周就建"500 敌人压力测试场景"**，每两周回归一次性能基线 |
| **2** | **加法半透明特效 overdraw 打爆 fill rate** | 修仙法术全是 `blend_add`；几百敌人同时受击 → 几百个粒子系统 | ① 特效池化（每类型 ≤ 48）；② 粒子 amount/lifetime 上限（§5.4）；③ overdraw 预算 ≤ 2.5× 屏幕面积；④ 默认 `scaling_3d_scale = 0.85`；⑤ 大范围光效用 mesh+shader 代替粒子 |
| **3** | **物理服务器 / NavigationAgent 大规模开销** | 300 个 `CharacterBody3D` 或 300 个 `NavigationAgent3D` + avoidance | ① 杂兵**完全不入物理**；② 自研均匀网格做空间查询；③ **不用** `NavigationAgent3D` 与 `avoidance_enabled`，改用**流场**；④ `max_physics_steps_per_frame = 4`；⑤ 若物理仍吃紧换 Jolt |
| **4** | **`Engine.time_scale` 顿帧污染全局计时** | 用 `await create_timer()` 做技能 CD / 刷怪计时 / UI 动画 | ① 恢复计时器必须 `ignore_time_scale=true`；② 所有游戏计时用 `Time.get_ticks_msec()` 绝对时间戳；③ 顿帧只在击杀/重击触发，CD ≥ 0.5 s，单次 ≤ 90 ms；④ 视角输入放 `_input()` 保持跟手 |
| **5** | **第一人称眩晕与可访问性投诉**（本项目是"摇晃感很强"的题材，风险高） | 大 FOV + 强 head bob + 高频震动 + 频繁闪白 + 瞬移位移 | ① 严格执行 §2.3 全部上限；② 设置面板提供 FOV/Bob/震动/闪光削减四项开关；③ 闪现位移"碰撞体瞬移 + 相机 0.10~0.14 s 插值"；④ 屏幕闪烁避开 15~25 Hz 频段、≤ 3 Hz |
| **6** | **`gl_compatibility` 特性缺失导致后期返工** | 已大量制作体积雾 / SSR / SDFGI / GPUParticles 效果后才发现不支持 | ① **立刻切 `forward_plus`**（现在 0 行代码，成本为 0）；② 场景美术规格按 "Forward+ 可用特性" 定；③ 保留一个 `gl_compatibility` 回退档（关闭体积雾/SSR/SDFGI，粒子降级） |
| **7** | **运行时卡顿尖峰（shader 首次编译 / 实例化 / 内存回收）** | 战斗中首次出现新敌人类型 / 新特效 → 编译 shader 造成 0.5~2 s 卡死 | ① 全部对象池在**加载页预热**；② 加载页用 `ResourceLoader.load()` 预载所有敌人/特效/材质，并"离屏渲染一帧"触发 shader 编译；③ 战斗中零 `instantiate()` / 零 `queue_free()`；④ 波次切换时错峰（不在同帧生成 100 个敌人，分 3~5 帧） |

---

## 8. 需查证清单（汇总，请团队在编辑器/官方文档逐条核对）

| # | 查询关键词 | 影响 |
|---|---|---|
| 1 | `Engine get_version_info Godot 4` | 确认 4.7 实际行为 |
| 2 | `GPUParticles3D compatibility renderer support Godot 4` | 影响低配回退档的特效方案 |
| 3 | `rendering scaling_3d_mode fsr2 Godot 4` | 是否可用 FSR2 质量档 |
| 4 | `Godot 4 TAA Environment taa_enabled project setting` | 抗锯齿方案 |
| 5 | `OccluderInstance3D compatibility renderer Godot 4` / `rendering occlusion culling project setting Godot 4` | 遮挡剔除是否可用 |
| 6 | `GeometryInstance3D visibility_range_begin Godot 4` + `MultiMeshInstance3D visibility range` | 渲染 LOD 实现方式 |
| 7 | `Godot 4 mesh LOD import generate LODs glTF` | LOD 资源准备 |
| 8 | `INSTANCE_CUSTOM spatial shader Godot 4 MultiMesh custom data` | VAT 动画 + 逐实例变体 |
| 9 | `MultiMesh visible_instance_count instance_count buffer Godot 4` | 池收缩策略 |
| 10 | `NavigationServer3D thread safe query Godot 4` / `map_get_closest_point` | 流场栅格生成 |
| 11 | `CharacterBody3D motion_mode floating Godot 4` | 御剑飞行实现 |
| 12 | `SceneTree create_timer ignore_time_scale Godot 4` | 顿帧恢复 |
| 13 | `Input set_use_accumulated_input Godot 4` / `InputMap action_set_deadzone` / `Input get_vector` | 输入手感 |
| 14 | `PhysicsRayQueryParameters3D create intersect_ray Godot 4` / `PhysicsShapeQueryParameters3D intersect_shape Godot 4` | 命中判定 |
| 15 | `Project Settings Physics 3D Physics Engine Jolt GDExtension Godot 4` | 物理引擎备选 |
| 16 | `rendering limits rendering max_renderable_elements Godot 4` | 实体上限 |
| 17 | `CompositorEffect Compositor Godot 4.3` | 自定义后处理（剑气扭曲等） |
| 18 | `Godot 4 rendering driver fallback opengl3 command line --rendering-driver` | 硬件兜底与回退 |

---

## 9. 落地顺序建议（给主理人排期参考）

1. **第 1 步（立刻）**：切 `forward_plus` + 建目录结构 + 建 Input Map + 命名 3D 物理层（纯配置，0 代码）。
2. **第 2 步**：`SpatialGrid` + `ObjectPool` + `EnemyManager` + 500 敌人 MultiMesh 压力测试场景（**先验证性能天花板，再堆玩法**）。
3. **第 3 步**：FPS 控制器 + 相机参数 + 防眩晕选项。
4. **第 4 步**：命中判定 + 自动锁定 + 一个技能（飞剑）打通"池化投射体 → 命中 → 受击闪 → 飘字 → 顿帧"全链路。
5. **第 5 步**：流场寻路替代直线追击；VAT 动画替代静态 mesh。
6. **第 6 步**：特效/后期/体积雾 + 动态分辨率 + 性能回归。
