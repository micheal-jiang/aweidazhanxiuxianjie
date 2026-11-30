extends SceneTree
## 预览天宫：一张全景、一张地面视角
func _init():
	_run()
func _run():
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.70, 0.92)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.72, 0.80, 0.95)
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -50, 0)
	sun.light_color = Color(1, 0.92, 0.80)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	world.add_child(sun)

	var sky: Node3D = load("res://场景/天宫/天宫_merged.tscn").instantiate()
	world.add_child(sky)
	await process_frame

	var cam := Camera3D.new()
	cam.fov = 55.0
	world.add_child(cam)
	cam.current = true

	# 全景
	cam.global_position = Vector3(30, 170, 330)
	cam.look_at(Vector3(0, 20, 0))
	for i in range(6): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://tools/_sky_wide.png")
	print("[截图] 全景 _sky_wide.png")

	# 找到主殿，相机朝它看
	var palace := Vector3(0, 50, -60)
	for c in sky.get_children():
		var mi := c as MeshInstance3D
		if mi != null and String(mi.name).begins_with("Great_celestial_palace"):
			palace = (mi.global_transform * mi.get_aabb()).get_center()
			print("主殿在 %s" % palace)
			break
	# 地面视角：站在广场中心，朝主殿
	var flat := Vector3(palace.x, 44.5, palace.z)
	var dir := (flat - Vector3(0, 0, 0)).normalized()
	cam.global_position = Vector3(0, 46.5, 0) - dir * 45.0
	cam.look_at(palace)
	for i in range(6): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://tools/_sky_ground.png")
	print("[截图] 地面视角 _sky_ground.png")
	quit()
