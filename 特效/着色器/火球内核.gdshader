shader_type spatial;
// 火球内核：一颗不透明的高热小球，是整个火球唯一有实体轮廓的部分。
//
// 为什么不用 StandardMaterial3D：无光照（unshaded）下球体每个像素亮度一样，
// 渲染出来就是一个纯色圆盘，没有球感。这里用 NORMAL 和 VIEW 的夹角做一层假体积 ——
// 正对镜头的部分最亮，越靠边缘越暗越红，看着才像"里面在烧"。

render_mode unshaded, shadows_disabled;

uniform vec4 core_color : source_color = vec4(2.20, 0.70, 0.16, 1.0);
uniform vec4 edge_color : source_color = vec4(1.00, 0.22, 0.03, 1.0);
// 越大边缘过渡越窄、越像硬壳；越小越柔、越像一团光
uniform float falloff : hint_range(0.1, 4.0) = 0.55;

void fragment() {
	float facing = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), falloff);
	ALBEDO = mix(edge_color.rgb, core_color.rgb, facing);
}
