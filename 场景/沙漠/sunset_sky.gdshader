shader_type sky;
// 落日天空。三段渐变按仰角切：地平线橙红 → 暮色紫 → 天顶蓝。
//
// ⚠️ sun_direction 必须和 DirectionalLight3D 的 **+Z 轴**一致，
//    否则「光从哪来」和「天上那个亮点在哪」会对不上。
//    这个值是从 arena.tscn 的 Sun 变换矩阵反算出来的：
//      basis.z = (-0.457, 0.375, -0.807) -> 仰角 22°，方位在左前（西北）
//
// ⚠️ 原始素材里 y = -0.0376（仰角 -2.2°），太阳在地平线**以下** ——
//    在 Blender 的俯视相机里看得到，但在游戏里平视永远看不到。
//    这是「为什么看不到太阳」的全部原因。

uniform vec3 horizon_color : source_color = vec3(1.0, 0.43, 0.13);
uniform vec3 twilight_color : source_color = vec3(0.69, 0.41, 0.44);
uniform vec3 zenith_color : source_color = vec3(0.2, 0.37, 0.65);
uniform vec3 sun_direction = vec3(-0.4571, 0.3746, -0.8066);

// 太阳圆盘的角半径（弧度）。0.03 约等于真实太阳放到 3 倍大小，太小看不见。
uniform float sun_radius : hint_range(0.005, 0.5) = 0.060;

void sky() {
    float elevation = max(EYEDIR.y, 0.0);
    vec3 color = mix(horizon_color, twilight_color, smoothstep(0.0, 0.022, elevation));
    color = mix(color, zenith_color, smoothstep(0.022, 0.059, elevation));

    float separation = acos(clamp(dot(normalize(EYEDIR), normalize(sun_direction)), -1.0, 1.0));

    // 太阳本体：硬边圆盘。只有外圈光晕的话看起来像「天边有雾」，不像「有太阳」。
    float disc = 1.0 - smoothstep(sun_radius * 0.75, sun_radius, separation);
    // 外圈光晕
    float halo = exp(-pow(separation / (sun_radius * 4.5), 2.0));

    COLOR = color * 0.8
            + vec3(1.00, 0.62, 0.30) * disc * 3.0
            + vec3(0.35, 0.16, 0.05) * halo * 0.8;
}
