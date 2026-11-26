shader_type canvas_item;
render_mode blend_add, unshaded;

// ============================================================
//  Everlasting Rainbow - 光之女皇「永恒彩虹」（扩散版）
//  弹球对战适配版（原包：everlasting_rainbow.gdshader）
//
//  轨迹模型：一瓣曲线（极坐标）
//      r(θ) = R · sin(θ / 2),   θ ∈ [0, 2π]
//  N 颗星 = N 条互成 360°/N 旋转的花瓣轨迹，星沿轨迹向外盘旋扩张。
//  只做前半段：进度上限压到 spread_ratio（默认 0.5 = 只扩散不回收）。
//
//  ── 相对原包只加不改（三处都是弹球对战必须的）──
//  1. arena_uv：场地裁剪。原包没有，但弹球对战的场地只占屏幕中间一块，
//     不裁的话彩虹会糊到 HUD 和场外墙上（太阳舞踩过同一个坑）。
//  2. glow_strength：整体柔光强度做成参数。
//     ⚠ 原包 README 要求开 hdr_2d + WorldEnvironment 的 glow 才好看，
//       但弹球对战**不能开** —— 一开就把所有球的外观全改一遍（太阳舞特意避开过）。
//       所以改成在 shader 里自己加柔光，视觉上补回 glow 那一层。
//  3. 其余数学一个字没动：
//     · 像素极角直接就是轨迹参数（不需要迭代求解）
//     · 拖尾判定用 fract(t_now - t) 的参数落后量
//     · 半径是 sin(π·t) 不是 sin(2π·t)（后者会画成两瓣）
//     · 星头和拖尾共用同一个 sin(π·t)
//     · 只扩散靠压进度上限，不改半径公式
// ============================================================

uniform vec2  center_uv   = vec2(0.5, 0.5);   // 施法者屏幕归一化位置
uniform vec2  aspect_vec  = vec2(0.5625, 1.0);// (宽/高, 1.0) 消除拉伸
uniform float spin        = 0.0;               // 整体旋转（弧度）
uniform float progress    = 0.0;               // 0→1，星沿轨迹走完一瓣（整体推进用）
uniform float star_count  = 13.0;              // 星数 = 花瓣数（原版 13）
// 每条轨迹一份状态：t_now = 这颗星当前走到哪，alive = 1 画 / 0 死了（命中消失）
uniform float line_t[24];
uniform float line_alive[24];
uniform float max_radius  = 0.72;              // 轨迹最大半径（屏高为单位）
uniform float trail_len   = 0.32;              // 拖尾长度（占轨迹参数比例）
uniform float trail_width = 0.0055;            // 拖尾线宽
uniform float star_size   = 0.013;             // 星头大小
uniform float alpha       = 1.0;
uniform float hue_shift   = 0.0;
uniform float enraged_mix = 0.0;               // 0 彩虹 / 1 暴怒金黄
uniform float pure_mix    = 0.0;               // 0 原样 / 1 低血狂暴：彩与金全收掉 → 太阳般的纯白光
uniform int   quality     = 1;                 // 0 只有星和尾 / 1 加整体柔光
uniform float glow_strength = 0.09;            // 整体柔光强度（代替全局 glow）
uniform float spread_ratio  = 0.5;             // 进度上限（= 轨迹参数走多远）
// 螺旋的「间隔递增指数」。
//   ⚠⚠⚠ 2026-11-07 用户实机截图：「可以看见轨道在最远处又相互靠近了，我要的是间隔越来越大」。
//     原版半径是 R·sin(π·t) —— 那是【中心疏、外圈密】，到 t=0.5（半径最大处）
//     螺距正好趋零，所以所有轨道在最外圈又挤到一起了。
//     改成幂函数 r = R·(t/spread)^p：p=1 是等螺距，p>1 越往外间隔越大 ✅
uniform float spiral_p     = 1.70;
uniform vec4  arena_uv    = vec4(0.0, 0.0, 1.0, 1.0);

const int MAX_STARS = 24;
const float TWO_PI = 6.28318530718;

vec3 hsv2rgb(vec3 c) {
	vec3 rgb = clamp(abs(mod(c.x * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	return c.z * mix(vec3(1.0), rgb, c.y);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	// ── 场地裁剪：场地外一个像素都不许亮
	vec2 q = (UV - arena_uv.xy) / max(arena_uv.zw, vec2(0.0001));
	float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
	if (inside < 0.5) {
		COLOR = vec4(0.0);
	} else {
		vec2 p = (UV - center_uv) * aspect_vec;
		float r = length(p);
		float a = atan(p.y, p.x);

		float t_now = clamp(progress, 0.0, 1.0);
		int n = int(star_count);

		float trail_sum = 0.0;
		float head_sum = 0.0;
		float hue_acc = 0.0;

		for (int i = 0; i < MAX_STARS; i++) {
			if (i >= n) {
				break;
			}
			// 这颗弹药已经撞到人消失了 → 整条轨迹（弧线 + 星头）都不画
			if (line_alive[i] < 0.5) {
				continue;
			}
			// 还没出发（t < 0）→ 不画
			if (line_t[i] < 0.0) {
				continue;
			}

			float base = float(i) * (TWO_PI / star_count);
			// 每颗弹药有自己的进度（正常情况全一样，被打断的就不一样）
			float t_now_i = clamp(line_t[i], 0.0, 1.0);

			// ---- 轨迹 i 上的一段拖尾 ----
			// 像素极角减去基角和整体旋转，归一化即该轨迹上的参数 t
			float t = fract((a - spin - base) / TWO_PI);

			// ⚠⚠⚠ age 必须是【非环绕】的：t_now - t，不许再套 fract。
			//   原来写 fract(t_now - t)，于是 t > t_now 的那一段（半径从最大往回收）
			//   age 也会变成小数 → 场上多出一层「反着走的轨迹线」（2026-11-07 用户逮到）。
			//   非环绕之后只画星头【后面】那一段，反向段直接不画。
			float age = t_now_i - t;

			if (age >= 0.0 && age <= trail_len) {
				float rc = max_radius * pow(clamp(t / max(spread_ratio, 0.001), 0.0, 1.0), spiral_p);
				float d = abs(r - rc);
				float tr = 1.0 - smoothstep(trail_width * 0.5, trail_width * 2.0, d);
				// 越靠近星头越亮，尾巴末端暗下去
				tr *= 1.0 - (age / max(trail_len, 0.0001)) * 0.72;
				trail_sum += tr;
				hue_acc += fract(hue_shift + t * 0.8 + float(i) / star_count) * tr;
			}

			// ---- 星头 ----
			float ang = spin + base + TWO_PI * t_now_i;
			float rs = max_radius * pow(clamp(t_now_i / max(spread_ratio, 0.001), 0.0, 1.0), spiral_p);
			vec2 sp = vec2(cos(ang), sin(ang)) * rs;
			float ds = length(p - sp);
			head_sum += 1.0 - smoothstep(star_size * 0.4, star_size, ds);
		}

		// 拖尾取各条轨迹贡献的平均色相
		float hue = (trail_sum > 0.001) ? (hue_acc / trail_sum) : fract(hue_shift + a / TWO_PI);
		vec3 edge = mix(hsv2rgb(vec3(hue, 0.72, 1.15)), vec3(1.0, 0.84, 0.30), enraged_mix);
		vec3 core = mix(vec3(1.0, 1.0, 0.96), vec3(1.0, 1.0, 0.86), enraged_mix);

		// ── 低血狂暴（用户 2026-11-07）：彩虹色全收掉，只剩太阳般的纯白暖光
		edge = mix(edge, vec3(1.0, 0.975, 0.90), pure_mix);
		core = mix(core, vec3(1.0, 1.0, 0.97), pure_mix);

		// 低血狂暴时拖尾也跟着抬（0.40 → 0.70），让它读起来是「一道纯光」而不是「淡白线」
		vec3 accum = edge * trail_sum * (0.40 + pure_mix * 0.30);
		accum += core * head_sum * 2.2;

		if (quality >= 1) {
			// 整体柔和外溢（代替原包要求的全局 glow）
			float glow = (1.0 - smoothstep(0.0, max_radius * 1.2, r)) * glow_strength;
			accum += edge * glow * pow(clamp(t_now / max(spread_ratio, 0.001), 0.0, 1.0), spiral_p);
		}

		accum *= alpha;
		// 低血狂暴：整体再亮一点（只抬 25%，彩虹的拖尾本来峰值就高，抬多了会糊）
		accum *= 1.0 + pure_mix * 0.25;

		float dither = (hash21(FRAGCOORD.xy + vec2(fract(TIME) * 97.0)) - 0.5) / 220.0;
		COLOR = vec4(max(accum + dither, vec3(0.0)), 1.0);
	}
}
