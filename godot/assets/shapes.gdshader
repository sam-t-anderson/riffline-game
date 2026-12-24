shader_type canvas_item;
// Puts the points of shapes.gd's two shapes in place, many circles or lines in one go, exactly where the engine would
// put them for its own smooth lines; and colours the parts of pads.gd's one. Everything else that's drawn with it stays
// as it is.
// UV: x = which point along the line, y = 10 + which line of points round a circle, or 21 + which end of a line.
// For a pad: x = which part, y = 31: its colour, 30: see-through, 29: see-through black.

float narrower(float wide) {  // what the engine makes of a smooth line's width, so that it doesn't look wider with its soft sides
	return wide <= 2.5 ? wide * 0.5 : wide <= 5.0 ? wide * 0.5 + (wide - 2.5) / 2.5 * (wide * 0.5 - 0.625) : wide - 0.625;
}

void vertex() {
	if (UV.y > 28.0) {
		// A silicone pad, matte, in a dark well, lit in a colour. COLOR: the light's, and how strong it is.
		// INSTANCE_CUSTOM: its bar's colour; 1 when it's pressed, 2 more with a bar.
		vec3 light = COLOR.rgb;
		float lit = COLOR.a;
		bool bar = INSTANCE_CUSTOM.w > 1.5;
		bool pressed = INSTANCE_CUSTOM.w - (bar ? 2.0 : 0.0) > 0.5;
		vec3 body = mix(vec3(30.0, 26.0, 46.0) / 255.0, light, lit);
		int part = int(UV.x + 0.5);
		bool shown = true;
		vec4 c = vec4(0.0, 0.0, 0.0, 0.5);  // 0: the well
		if (part == 1) {  // its glow
			c = vec4(light, 0.2 * lit);
			shown = lit > 0.05;
		} else if (part == 2) {  // its darker lower edge
			c = vec4(body * 0.7, 1.0);
		} else if (part == 3) {
			c = vec4(body, 1.0);
		} else if (part == 4) {  // the line round it
			c = vec4(mix(body, vec3(1.0), 0.4), 0.7);
			shown = !pressed;
		} else if (part == 5) {  // the same while it's pressed
			c = vec4(1.0);
			shown = pressed;
		} else if (part == 6) {
			c = vec4(INSTANCE_CUSTOM.rgb, 1.0);
			shown = bar;
		}
		COLOR = UV.y < 29.5 ? vec4(0.0) : vec4(c.rgb, UV.y < 30.5 ? 0.0 : c.a);
		VERTEX = shown ? VERTEX : vec2(0.0);
		UV = vec2(0.0);
	} else if (UV.y > 19.0) {
		// A line. VERTEX: which side of its middle, and 1 for the outside of the soft side.
		float i = UV.x;
		float end = UV.y - 21.0;
		float wide = narrower(abs(INSTANCE_CUSTOM.w));
		float soft = 1.25 * min(wide, 1.0);
		float away = VERTEX.x * (wide * 0.5 + VERTEX.y * soft);
		if (INSTANCE_CUSTOM.w < 0.0) {
			// Straight. INSTANCE_CUSTOM: how long, how strong it is at either end, minus its width.
			VERTEX = vec2(min(i, 1.0) + end * soft / INSTANCE_CUSTOM.x, away);
			COLOR.a *= i < 0.5 ? INSTANCE_CUSTOM.y : INSTANCE_CUSTOM.z;
		} else {
			// Curved round a point. INSTANCE_CUSTOM: the angle to either end (in two parts: it's kept in few digits), how far off, its width.
			float step = (INSTANCE_CUSTOM.x + INSTANCE_CUSTOM.y) / 6.0;
			float at = (i - 6.0) * step;
			float across = i < 0.5 ? at + step * 0.5 : i > 11.5 ? at - step * 0.5 : at;  // the ends are cut square
			float corner = i < 0.5 || i > 11.5 ? 1.0 : 1.0 / cos(step * 0.5);
			VERTEX = vec2(sin(at), cos(at)) + (end * soft * vec2(cos(across), -sin(across))
				- away * corner * vec2(sin(across), cos(across))) / INSTANCE_CUSTOM.z;
		}
		UV = vec2(0.0);
	} else if (UV.y > 9.0) {
		// A circle. INSTANCE_CUSTOM: half its width and height, how wide the line is (0: none), points round (and 1000 when it's filled).
		float line = UV.y - 10.0;
		vec2 r = INSTANCE_CUSTOM.xy;
		float wide = narrower(INSTANCE_CUSTOM.z);
		float n = INSTANCE_CUSTOM.w;
		bool filled = n > 999.5;
		n -= filled ? 1000.0 : 0.0;
		if (line < 0.5 ? !filled : wide <= 0.0) {
			VERTEX = vec2(0.0);
		} else {
			float i = UV.x > n - 0.5 ? 0.0 : UV.x;
			float turn = TAU / n;
			vec2 at = vec2(cos(i * turn), sin(i * turn));
			if (line > 0.5) {  // out from the middle of the corner, as far as keeps the line's width
				vec2 a = normalize((at - vec2(cos((i - 1.0) * turn), sin((i - 1.0) * turn))) * r);
				vec2 b = normalize((vec2(cos((i + 1.0) * turn), sin((i + 1.0) * turn)) - at) * r);
				vec2 corner = vec2(a.y + b.y, -a.x - b.x) / (1.0 + dot(a, b));
				corner *= min(1.0, 3.0 / length(corner));  // (no spikes)
				float away = wide * 0.5 + (line < 1.5 || line > 3.5 ? 1.25 * min(wide, 1.0) : 0.0);
				at += corner * (line < 2.5 ? away : -away) / r;
			}
			VERTEX = at;
		}
		UV = vec2(0.0);
	}
}
