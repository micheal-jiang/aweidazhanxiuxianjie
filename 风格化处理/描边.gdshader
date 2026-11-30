shader_type spatial;
// 角色描边：反面外壳
// ============================================================
// 把同一份网格再画一遍，但
//   1. cull_front        —— 只留背面。本体把外壳挡在里面，只剩边缘那一圈露出来
//   2. 顶点沿法线外扩 width —— 外壳比本体大一圈，那一圈就是描边
//   3. unshaded          —— 不吃光照，线条颜色恒定（否则会被灯和雾染得忽明忽暗）
//   4. shadows_disabled  —— 外壳不投影，否则影子轮廓会被撑大一圈
//
// ⚠️ 为什么不用 StandardMaterial3D 的 grow_amount：
//    实测在这个项目的蒙皮 glb 上它完全不生效 —— 外壳和本体严丝合缝。
//    把 grow 从 0.02 改到 2.0，渲出来的轮廓一个像素都没变（见 memory）。
//    同一个 VERTEX += NORMAL * 宽度 写在自定义着色器里就正常。
//
// ⚠️ width 是**世界空间米数**，所以下面要除掉节点缩放：
//    VERTEX 是模型局部空间的，模型被放大 1.575 倍时，局部 1 米 = 世界 1.575 米。
//    不除掉的话，体型越大的怪线越粗，同一个档位在不同模型上粗细就对不上。

render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

uniform vec4 line_color : source_color = vec4(0.035, 0.025, 0.05, 1.0);
uniform float width = 0.02;

void vertex() {
	vec3 s = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz));
	float k = 1.0 / max(s.x, max(s.y, s.z));
	VERTEX += NORMAL * width * k;
}

void fragment() {
	ALBEDO = line_color.rgb;
}
