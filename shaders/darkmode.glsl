// Dark mode for slide / whiteboard tutorials.
//
// Copyright (C) 2026 Manuj Chandra
// SPDX-License-Identifier: GPL-2.0-or-later
//
// 1. Find "paper": bright, near-neutral pixels.
// 2. Close the paper mask, so thin ink (text, arrows, outlines) counts as
//    lying on paper while anything thick (webcam, photo, code window, filled
//    button) stays outside it.
//    Narrow white areas connected to the page (between letters or legs) are
//    flood filled from it. White fully enclosed by thin ink (letter counters)
//    is reached by short hops, but never inside a large solid block such as a
//    webcam, next to a drawn face, or onto thin lettering in a button.
//    Solid drawn skin also stops ink around it from being absorbed.
//    Heavy black headlines count as ink too, unless a drawing, panel
//    or white text is attached to them.
// 3. On paper, split every pixel into "ink over white paper" and put the same
//    ink over dark paper. Neutral/dark ink is lifted to light, colours keep
//    their hue, and anti-aliasing is preserved because coverage is kept.
// 4. Off paper, pass the video through untouched.
//
// main.lua substitutes the @...@ parts below.

//!HOOK MAIN
//!BIND HOOKED
//!SAVE DM_MEAN
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 4
//!DESC dark mode: cell colours
vec4 hook() {
    // rgb: mean colour, a: 1 if the cell has a single bright colour,
    // 0.5 if it is a darker one.
    vec3 s = vec3(0.0), lo = vec3(1.0), hi = vec3(0.0);
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            vec3 c = HOOKED_tex(HOOKED_pos + vec2(x, y) * 0.33 / vec2(240.0, 135.0)).rgb;
            s += c; lo = min(lo, c); hi = max(hi, c);
        }
    s /= 9.0;
    vec3 d = hi - lo;
    float lo_ = min(s.r, min(s.g, s.b));
    return vec4(s, step(max(d.r, max(d.g, d.b)), 0.05) * (0.5 * step(0.40, lo_) + 0.5 * step(0.72, lo_)));
}

//!HOOK MAIN
//!BIND DM_MEAN
//!SAVE DM_FLAT
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 4
//!DESC dark mode: even areas
vec4 hook() {
    // A page keeps the same colour over a distance; a glow or a wall does not.
    vec4 c = DM_MEAN_tex(DM_MEAN_pos);
    vec3 d = abs(DM_MEAN_texOff(vec2(4.0, 0.0)).rgb - c.rgb);
    d = max(d, abs(DM_MEAN_texOff(vec2(-4.0, 0.0)).rgb - c.rgb));
    d = max(d, abs(DM_MEAN_texOff(vec2(0.0, 4.0)).rgb - c.rgb));
    d = max(d, abs(DM_MEAN_texOff(vec2(0.0, -4.0)).rgb - c.rgb));
    float flat_ = step(0.75, c.a) * (1.0 - smoothstep(0.007, 0.010, max(d.r, max(d.g, d.b))));
    return vec4(c.rgb * flat_, flat_);
}

//!HOOK MAIN
//!BIND DM_FLAT
//!SAVE DM_FLATS
//!WIDTH 30
//!HEIGHT 17
//!COMPONENTS 4
//!DESC dark mode: even areas, summed
vec4 hook() {
    vec4 s = vec4(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            s += DM_FLAT_tex(DM_FLAT_pos + ((vec2(x, y) + 0.5) / 4.0 - 0.5) / vec2(30.0, 17.0));
    return s / 16.0;
}

//!HOOK MAIN
//!BIND DM_FLATS
//!SAVE DM_FRAME
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 4
//!DESC dark mode: page colour
vec4 hook() {
    // rgb: the page colour, a: is there a page at all. Start from the
    // brightest even areas and settle on the colour most of them share.
    vec3 page = vec3(1.0);
    float area = 0.0;
    for (int i = 0; i < 3; i++) {
        vec4 s = vec4(0.0);
        area = 0.0;
        for (int y = 0; y < 17; y++)
            for (int x = 0; x < 30; x++) {
                vec4 v = DM_FLATS_tex((vec2(x, y) + 0.5) / vec2(30.0, 17.0));
                if (v.a <= 0.001) continue;
                vec3 c = v.rgb / v.a;
                vec3 d = abs(c - page);
                float k = i == 0 ? pow(min(c.r, min(c.g, c.b)), 16.0)
                                 : 1.0 - smoothstep(0.05, 0.08, max(d.r, max(d.g, d.b)));
                s += v * k;
                area += v.a * k;
            }
        if (s.a > 0.0)
            page = s.rgb / s.a;
    }
    return vec4(page, smoothstep(0.012, 0.022, area / 510.0));
}

//!HOOK MAIN
//!BIND DM_MEAN
//!BIND DM_FRAME
//!SAVE DM_DRIFT
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 2
//!DESC dark mode: drifting colours
vec4 hook() {
    // r: the colour changes slowly here, g: it is even or the page colour.
    vec4 c = DM_MEAN_tex(DM_MEAN_pos);
    if (c.a < 0.25)
        return vec4(0.0);
    float drift = 0.0, even = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 o = i < 2 ? vec2(float(i) * 8.0 - 4.0, 0.0) : vec2(0.0, float(i) * 8.0 - 20.0);
        vec4 t = DM_MEAN_texOff(o);
        vec3 d = abs(t.rgb - c.rgb);
        float e = max(d.r, max(d.g, d.b));
        if (t.a < 0.25 || e > 0.08) // text or an edge, says nothing
            continue;
        drift += step(0.010, e);
        even += step(e, 0.010);
    }
    vec3 d = abs(c.rgb - DM_FRAME_tex(vec2(0.5)).rgb);
    float page = step(max(d.r, max(d.g, d.b)), 0.05);
    float wall = (1.0 - page) * step(0.5, drift);
    return vec4(wall, max(page, step(0.5, even) * (1.0 - wall)), 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_DRIFT
//!BIND DM_FRAME
//!SAVE DM_WALL0
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 2
//!DESC dark mode: find walls
vec4 hook() {
    // The pale wall behind a presenter can be as bright as the page, but its
    // colour drifts all over, where a page or panel is even.
    if (DM_FRAME_tex(vec2(0.5)).a <= 0.0)
        return vec4(0.0);
    vec2 s = vec2(0.0);
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++)
            s += DM_DRIFT_texOff(vec2(x, y) * 2.0).rg;
    // r: mostly drifting, g: a lot of it, more than the shadow of a box.
    return vec4(smoothstep(0.45, 0.60, s.r / max(s.r + s.g, 1.0)) * smoothstep(8.0, 16.0, s.r),
                smoothstep(48.0, 58.0, s.r), 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_WALL0
//!BIND DM_DRIFT
//!BIND DM_FRAME
//!SAVE DM_WALL
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 1
//!DESC dark mode: large walls
vec4 hook() {
    float wall = DM_WALL0_tex(DM_WALL0_pos).r, big = 0.0, here = 0.0;
    // Next to the page, or in a corner, go by what is right here.
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            here += DM_DRIFT_texOff(vec2(x, y)).r;
    wall = max(wall, smoothstep(1.5, 3.5, here));
    if (wall <= 0.0)
        return vec4(0.0);
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++)
            big = max(big, DM_WALL0_texOff(vec2(x, y) * 3.5).g);
    return vec4(wall * big);
}

//!HOOK MAIN
//!BIND HOOKED
//!BIND DM_FRAME
//!BIND DM_WALL
//!SAVE DM_PAPER
//!WIDTH HOOKED.w HOOKED.w 2600 > 1 + /
//!HEIGHT HOOKED.h HOOKED.w 2600 > 1 + /
//!COMPONENTS 4
//!DESC dark mode: find paper
vec3 at(vec2 p) {
    // Encodes often carry a few black pixels along the frame edge; skip them.
    vec2 trim = 4.5 * max(1.0, HOOKED_size.x / 1920.0) * HOOKED_pt;
    return HOOKED_tex(clamp(p, trim, 1.0 - trim)).rgb;
}

vec4 hook() {
    // r: paper, g: skin of a drawn person, b: soft neutral shade (a shadow),
    // a: 0 coloured, 0.5 grey, 1 black.
    vec4 frame = DM_FRAME_tex(vec2(0.5));
    if (frame.a <= 0.0)
        return vec4(0.0);
    vec3 c = at(HOOKED_pos) / frame.rgb; // from here on the page is white
    float lo = min(c.r, min(c.g, c.b)), hi = max(c.r, max(c.g, c.b));
    // Lighter than the page is not page: white headlines next to cream cards.
    float white = smoothstep(0.72, 0.86, lo) * (1.0 - smoothstep(1.06, 1.10, hi));
    // Pale skin in drawings is warm: r > g > b. Yellow and pink tints are not.
    float warm = smoothstep(0.024, 0.036, min(c.r - c.g, c.g - c.b));
    float person = warm * smoothstep(0.60, 0.75, c.r) * (1.0 - smoothstep(0.40, 0.50, c.r - c.b));
    float soft_ = smoothstep(0.30, 0.40, lo) * (1.0 - smoothstep(0.05, 0.08, hi - lo))
                * step(lo, 0.97);
    if (soft_ > 0.0) {
        float r = 1.5 * max(1.0, HOOKED_size.y / 1080.0), y = c.g, d = 0.0;
        d = max(d, abs(at(HOOKED_pos + vec2(r, 0.0) * HOOKED_pt).g / frame.g - y));
        d = max(d, abs(at(HOOKED_pos - vec2(r, 0.0) * HOOKED_pt).g / frame.g - y));
        d = max(d, abs(at(HOOKED_pos + vec2(0.0, r) * HOOKED_pt).g / frame.g - y));
        d = max(d, abs(at(HOOKED_pos - vec2(0.0, r) * HOOKED_pt).g / frame.g - y));
        soft_ *= 1.0 - smoothstep(0.03, 0.06, d);
    }
    vec3 off = abs(c - 1.0);
    float page = 1.0 - DM_WALL_tex(HOOKED_pos).r * smoothstep(0.05, 0.08, max(off.r, max(off.g, off.b)));
    white *= page;
    soft_ *= page;
    float black = 1.0 - smoothstep(0.18, 0.24, hi);
    return vec4(white, person, soft_, (1.0 - smoothstep(0.08, 0.16, hi - lo)) * (0.5 + 0.5 * black));
}

//!HOOK MAIN
//!BIND DM_PAPER
//!SAVE DM_LOW
//!WIDTH DM_PAPER.w 8 /
//!HEIGHT DM_PAPER.h 8 /
//!COMPONENTS 2
//!DESC dark mode: local paper density
vec4 hook() {
    vec2 s = vec2(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++) {
            vec2 w = DM_PAPER_tex(DM_PAPER_pos + DM_PAPER_pt * (vec2(x, y) * 2.0 - 3.0)).rg;
            s += vec2(w.r * (1.0 - w.g), w.g);
        }
    s /= 16.0;
    // The soft rim of red or orange lettering looks like skin, but is thin.
    return vec4(s.r, s.g * smoothstep(0.15, 0.40, s.g), 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_LOW
//!SAVE DM_BLUR
//!WIDTH DM_LOW.w
//!HEIGHT DM_LOW.h
//!COMPONENTS 4
//!DESC dark mode: neighbourhood
vec4 hook() {
    // r: how much of the surroundings is paper, g: 0 close to a drawn person,
    // b: 0 on solid skin, a: 1 on and right next to solid skin.
    float s = 0.0, w = 0.0, person = 0.0, near = 0.0, area = 0.0;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            float v = DM_LOW_texOff(vec2(x, y)).g;
            near = max(near, v);
            area += v / 9.0;
        }
    // The blurred rim of a small red or orange sign fills a cell or two.
    area = smoothstep(0.25, 0.40, area);
    vec2 r = vec2(DM_LOW_size.y / 135.0 * 1.25) * DM_LOW_pt;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float k = exp(-0.25 * float(x * x + y * y));
            s += k * DM_LOW_tex(DM_LOW_pos + vec2(x, y) * r).r;
            person += k * DM_LOW_tex(DM_LOW_pos + vec2(x, y) * r * 4.0).g;
            w += k;
        }
    return vec4(s / w, 1.0 - smoothstep(0.015, 0.05, person / w),
                1.0 - smoothstep(0.2, 0.4, area * smoothstep(0.5, 0.8, DM_LOW_tex(DM_LOW_pos).g)),
                area * smoothstep(0.3, 0.6, near));
}

//!HOOK MAIN
//!BIND DM_MEAN
//!BIND DM_DRIFT
//!SAVE DM_PATCH
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 3
//!DESC dark mode: even patches
vec4 hook() {
    // Page has even patches somewhere. White titles on a dark background and
    // white parts of photos do not. r: four by two cells, g: two by four,
    // b: three by three.
    vec3 v = vec3(1.0), even = vec3(0.0);
    for (int y = -1; y <= 2; y++)
        for (int x = -1; x <= 2; x++) {
            vec2 c = vec2(DM_MEAN_texOff(vec2(x, y)).a, DM_DRIFT_texOff(vec2(x, y)).g);
            vec3 on = vec3(y == 0 || y == 1, x == 0 || x == 1, max(x, y) <= 1);
            v = min(v, mix(vec3(1.0), vec3(c.x), on));
            even += c.y * on;
        }
    return vec4(step(0.75, v) * step(3.5, even), 1.0);
}

//!HOOK MAIN
//!BIND DM_PATCH
//!SAVE DM_SPREAD
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 2
//!DESC dark mode: even patches, wider
vec4 hook() {
    // r: the oblong patches and one more cell around, g: the square ones.
    vec2 v = vec2(0.0);
    for (int y = -3; y <= 3; y++)
        for (int x = -3; x <= 3; x++) {
            vec3 c = DM_PATCH_texOff(vec2(x, y)).rgb;
            if (x <= 2 && y >= -2 && y <= 1)
                v.r = max(v.r, c.r);
            if (y <= 2 && x >= -2 && x <= 1)
                v.r = max(v.r, c.g);
            v.g = max(v.g, c.b);
        }
    return vec4(v, 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_PATCH
//!BIND DM_SPREAD
//!SAVE DM_START
//!WIDTH 240
//!HEIGHT 135
//!COMPONENTS 1
//!DESC dark mode: where the page may start
vec4 hook() {
    // Either in a narrow patch with a square one within some 130 pixels, or
    // between square ones to the left and right, or above and below, at most
    // some 200 pixels away. A white object in a drawing on the page has that,
    // a white area in a large picture does not.
    float v = DM_SPREAD_tex(DM_SPREAD_pos).r, both = 0.0;
    if (v > 0.0) {
        float large = 0.0;
        for (int y = -2; y <= 2; y++)
            for (int x = -2; x <= 2; x++)
                large = max(large, DM_SPREAD_texOff(vec2(x, y) * 7.0).g);
        v *= large;
    }
    if (v < 0.5) {
        vec4 ends = vec4(0.0);
        for (float k = 2.0; k <= 26.0; k += 2.0)
            ends = max(ends, vec4(DM_PATCH_texOff(vec2(-k, 0.0)).b, DM_PATCH_texOff(vec2(0.0, -k)).b,
                                  DM_PATCH_texOff(vec2(k, 0.0)).b, DM_PATCH_texOff(vec2(0.0, k)).b));
        vec2 e = min(ends.xy, ends.zw);
        both = max(e.x, e.y);
    }
    return vec4(max(v, both));
}

//!HOOK MAIN
//!BIND DM_PAPER
//!BIND DM_BLUR
//!BIND DM_START
//!SAVE DM_SEED
//!WIDTH DM_PAPER.w 2 /
//!HEIGHT DM_PAPER.h 2 /
//!COMPONENTS 3
//!DESC dark mode: drop light text on dark fills
vec4 hook() {
    // White lettering inside a button or terminal is bright too, but little
    // of its neighbourhood is; real paper is mostly paper.
    // r: confident paper, g: all white, b: soft shade. Half size from here on.
    vec3 p = DM_PAPER_tex(DM_PAPER_pos).rgb;
    vec4 n = DM_BLUR_tex(DM_PAPER_pos);
    p.r *= 1.0 - p.g * n.a; // pale skin is not paper
    return vec4(p.r * smoothstep(0.42, 0.55, n.r) * step(0.5, DM_START_tex(DM_PAPER_pos).r), p.rb, 1.0);
}

//!HOOK MAIN
//!BIND DM_SEED
//!SAVE DM_CORE
//!WIDTH DM_SEED.w
//!HEIGHT DM_SEED.h
//!COMPONENTS 2
//!DESC dark mode: white wider than a pen stroke
vec4 hook() {
    // r: where flooding may start, g: wide white. Page is always wide; without
    // this, a letter near the rim of a label would let the flood in.
    vec2 m = DM_SEED_tex(DM_SEED_pos).rg;
    if (m.g <= 0.0)
        return vec4(0.0);
    float scale = min(DM_SEED_size.y / 540.0, 1.0); // strokes shrink with the video
    float v = m.g;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            v = min(v, DM_SEED_texOff(vec2(x, y) * scale).g);
    return vec4(min(m.r, v), v, 0.0, 1.0);
}

@FLOOD@
@BLOCKS@
@PAGE@
@CLOSE@
@BOLD@
//!HOOK MAIN
//!BIND HOOKED
//!BIND DM_B
//!BIND DM_PAPER
//!BIND DM_PAGE
//!BIND DM_TILE
//!BIND DM_BOLD
//!BIND DM_BLUR
//!BIND DM_NEAR
//!BIND DM_FRAME
//!DESC dark mode: recolour
#define DARK  vec3(@BACKGROUND@)
#define LIGHT @TEXT@

// x: is this position page, y: is it a shadow (or plain page).
vec2 paper(vec2 p) {
    vec2 m = DM_B_tex(p).rg;
    vec3 gate = DM_PAGE_tex(p).gba;
    vec4 w = DM_PAPER_tex(p);
    w.r *= 1.0 - w.g * DM_BLUR_tex(p).a;
    vec2 b = DM_BOLD_tex(p).rg;
    float shade = w.b * gate.z, bold = max(min(2.0 * w.a, 1.0) * b.r, w.r * b.g);
    return vec2(smoothstep(0.3, 0.7, max(max(min(m.r, m.g), bold), max(w.r * gate.y, shade))), shade);
}

float lowest(vec3 c) { return min(c.r, min(c.g, c.b)); }

// c: the pixel, n: the same relative to the page colour.
vec3 relight(vec3 c, vec3 n) {
    // Coverage of the ink; the small toe hides compression noise near white.
    float a = 1.0 - lowest(n);
    vec3 ink = (n - (1.0 - a)) / max(a, 1e-4);
    float cover = a * smoothstep(0.0, 0.10, a);
    // Lift black to LIGHT, then keep dark hues readable.
    ink += (1.0 - max(ink.r, max(ink.g, ink.b))) * LIGHT;
    float y = dot(ink, vec3(0.2126, 0.7152, 0.0722));
    ink = mix(ink, vec3(1.0), clamp((0.42 - y) / max(1.0 - y, 1e-4), 0.0, 1.0));
    vec3 res = mix(DARK, ink, cover);
    // Vivid colours that already read well on dark stay exactly as they are.
    float vivid = smoothstep(0.45, 0.75, max(n.r, max(n.g, n.b)) - lowest(n));
    float gain = dot(c - res, vec3(0.2126, 0.7152, 0.0722));
    return mix(res, c, vivid * smoothstep(0.0, 0.05, gain));
}

vec4 hook() {
    vec4 src = HOOKED_tex(HOOKED_pos);
    vec4 frame = DM_FRAME_tex(vec2(0.5));
    float on = frame.a;
    if (on <= 0.0)
        return src;

    vec3 c = clamp(src.rgb, 0.0, 1.0);
    vec2 m = paper(HOOKED_pos);
    vec2 trim = 4.5 * max(1.0, HOOKED_size.x / 1920.0) * HOOKED_pt;
    if (m.x > 0.5)
        c = clamp(HOOKED_tex(clamp(HOOKED_pos, trim, 1.0 - trim)).rgb, 0.0, 1.0);
    vec3 n = clamp(c / frame.rgb, 0.0, 1.0);
    vec3 res = relight(c, n);
    // A shadow stays a shadow: darker than the page, not a glow around things.
    // Split it into the colour of the surface and how much light it gets. Grey
    // that is very light or has nothing around to cast a shadow is a panel.
    float light = max(n.r, max(n.g, n.b));
    float shade = m.y * DM_NEAR_tex(HOOKED_pos).r * (1.0 - smoothstep(0.93, 0.98, light));
    if (shade > 0.0)
        res = mix(res, relight(c / light, n / light) * pow(light, 3.0), shade);
    res = mix(c, res, m.x);
    if (DM_TILE_tex(HOOKED_pos).r > 0.999) // nothing but page around here
        return vec4(mix(src.rgb, res, on), src.a);

    // Outlines of kept objects are blended with white in the source. Undo
    // that blend against the colour just inside, or a bright fringe remains.
    float lo = m.x, hi = m.x;
    vec2 g = vec2(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 d = vec2(i < 2 ? -1.0 : 1.0, i % 2 == 0 ? -1.0 : 1.0);
        float v = paper(HOOKED_pos + d * 1.5 * HOOKED_pt).x;
        lo = min(lo, v);
        hi = max(hi, v);
        g += d * v;
    }
    float edge = smoothstep(0.2, 0.8, hi - lo) * step(1e-3, dot(g, g));
    if (edge > 0.0) {
        vec3 obj = clamp(HOOKED_tex(HOOKED_pos - normalize(g) * 2.5 * HOOKED_pt).rgb, 0.0, 1.0);
        float a = clamp((1.0 - lowest(n)) / max(1.0 - lowest(obj / frame.rgb), 0.05), 0.0, 1.0);
        res = mix(res, mix(DARK, obj, a), edge);
    }
    return vec4(mix(src.rgb, res, on), src.a);
}
