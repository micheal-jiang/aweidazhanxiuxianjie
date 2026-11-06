extends SceneTree
## 一次性工具：生成 TerraBrush 高度图。
##
## 坐标映射（由 addons/terrabrush/.../zones_shader_include.gdshaderinc 推出）：
##   world = texel - 127.5      （zone(0,0) 覆盖 -127.5 ~ +127.5，1 texel ≈ 1 米）
##   Image 格式 FORMAT_RGF：R = 高度(米)，G = 洞标记(>0 挖空)
##
## 形态设计：
##   - 中心 r<22m：几乎平（振幅 0.28m）—— 主要交战区，保证战斗可读、敌人不悬空
##   - r 22~52m：起伏渐强到 1.15m
##   - r 52~80m：抬升 7m 形成环形山脊，把圆形场地围住（玩家被 ARENA_R=49.5 夹住，
##     所以这道山脊只是视觉边界，不是碰撞墙）
##   - r>80m：保持 7m 基准 + 更大起伏，做出远山剪影

const IMG_PATH: String = "res://terrainBrush相关/Heightmap_0_0.res"
const N: int = 256
const HALF: float = 127.5

const AMP_CENTER: float = 0.28
const AMP_OUTER: float = 1.15
const RIM_INNER: float = 52.0
const RIM_OUTER: float = 80.0
const RIM_HEIGHT: float = 7.0

func _init() -> void:
	var img: Image = Image.create(N, N, false, Image.FORMAT_RGF)

	var base: FastNoiseLite = FastNoiseLite.new()
	base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	base.frequency = 0.021        # 波长 ≈ 48m
	base.fractal_octaves = 3
	base.fractal_gain = 0.45
	base.fractal_lacunarity = 2.0
	base.seed = 20261102

	var detail: FastNoiseLite = FastNoiseLite.new()
	detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail.frequency = 0.085      # 波长 ≈ 12m 的细起伏
	detail.seed = 771

	for tz in range(N):
		var wz: float = float(tz) - HALF
		for tx in range(N):
			var wx: float = float(tx) - HALF
			var r: float = sqrt(wx * wx + wz * wz)

			var amp: float = lerpf(AMP_CENTER, AMP_OUTER,
					clampf((r - 22.0) / 30.0, 0.0, 1.0))
			var h: float = base.get_noise_2d(wx, wz) * amp
			h += detail.get_noise_2d(wx, wz) * amp * 0.35

			h += smoothstep(RIM_INNER, RIM_OUTER, r) * RIM_HEIGHT

			img.set_pixel(tx, tz, Color(h, 0.0, 0.0, 1.0))

	var err: int = ResourceSaver.save(img, IMG_PATH)
	print("save ", IMG_PATH, " -> err=", err)

	print("--- 抽样（世界坐标 -> 高度 m）---")
	for p in [Vector2(0.0, 0.0), Vector2(20.0, 0.0), Vector2(-35.0, 25.0),
			  Vector2(48.0, 0.0), Vector2(60.0, 0.0), Vector2(75.0, 0.0),
			  Vector2(100.0, 0.0), Vector2(-120.0, -120.0)]:
		print("  (%6.1f,%6.1f)  h=%.2f" % [p.x, p.y, _h(img, p.x, p.y)])

	# 中心 50m 内的最大坡度检查（敌人贴地移动、玩家 move_and_slide 都要能走）
	var max_slope: float = 0.0
	for tz in range(N):
		for tx in range(N):
			var wx: float = float(tx) - HALF
			var wz: float = float(tz) - HALF
			if sqrt(wx * wx + wz * wz) > 49.0 or tx == 0 or tz == 0:
				continue
			var dh: float = maxf(absf(_h(img, wx, wz) - _h(img, wx + 1.0, wz)),
					absf(_h(img, wx, wz) - _h(img, wx, wz + 1.0)))
			max_slope = maxf(max_slope, dh)
	print("中心 50m 内最大相邻高差 = %.3f m (坡度上限 %.1f°)" % [max_slope, rad_to_deg(atan(max_slope))])
	quit(0)


func _h(img: Image, wx: float, wz: float) -> float:
	var tx: int = clampi(int(round(wx + HALF)), 0, N - 1)
	var tz: int = clampi(int(round(wz + HALF)), 0, N - 1)
	return img.get_pixel(tx, tz).r
