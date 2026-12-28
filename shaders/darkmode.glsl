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
// 3. On paper, split every pixel into "ink over white paper" and put the same
//    ink over dark paper. Neutral/dark ink is lifted to light, colours keep
//    their hue, and anti-aliasing is preserved because coverage is kept.
// 4. Off paper, pass the video through untouched.
//
// main.lua substitutes the @...@ parts below.

//!HOOK MAIN
//!BIND HOOKED
//!SAVE DM_PAPER
//!WIDTH HOOKED.w HOOKED.w 2600 > 1 + /
//!HEIGHT HOOKED.h HOOKED.w 2600 > 1 + /
//!COMPONENTS 4
//!DESC dark mode: find paper
vec4 hook() {
    // Encodes often carry a few black pixels along the frame edge; skip them.
    vec2 trim = 4.5 * max(1.0, HOOKED_size.x / 1920.0) * HOOKED_pt;
    vec3 c = HOOKED_tex(clamp(HOOKED_pos, trim, 1.0 - trim)).rgb;
    float white = smoothstep(0.72, 0.86, min(c.r, min(c.g, c.b)));
    // Pale skin in drawings is warm: r > g > b. Yellow and pink tints are not.
    float skin = smoothstep(0.024, 0.036, min(c.r - c.g, c.g - c.b));
    // Skin of any lightness, to recognise drawn people; orange is too vivid.
    float person = smoothstep(0.024, 0.036, min(c.r - c.g, c.g - c.b))
                 * smoothstep(0.60, 0.75, c.r) * (1.0 - smoothstep(0.40, 0.50, c.r - c.b));
    float warm = smoothstep(0.010, 0.020, min(c.r - c.g, c.g - c.b));
    return vec4(white, white * skin, person, white * warm);
}

//!HOOK MAIN
//!BIND DM_PAPER
//!SAVE DM_LOW
//!WIDTH DM_PAPER.w 8 /
//!HEIGHT DM_PAPER.h 8 /
//!COMPONENTS 4
//!DESC dark mode: local paper density
vec4 hook() {
    vec4 s = vec4(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            s += DM_PAPER_tex(DM_PAPER_pos + DM_PAPER_pt * (vec2(x, y) * 2.0 - 3.0));
    return s / 16.0;
}

//!HOOK MAIN
//!BIND DM_LOW
//!SAVE DM_FRAME
//!WIDTH 1
//!HEIGHT 1
//!COMPONENTS 2
//!DESC dark mode: is there a slide at all
vec4 hook() {
    vec2 s = vec2(0.0);
    for (int y = 0; y < 18; y++)
        for (int x = 0; x < 32; x++)
            s += DM_LOW_tex((vec2(x, y) + 0.5) / vec2(32.0, 18.0)).ra;
    s /= 576.0;
    // If that much of the frame is warm white, it is a beige page, not skin.
    return vec4(smoothstep(0.06, 0.14, s.r), smoothstep(0.20, 0.35, s.g), 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_LOW
//!BIND DM_FRAME
//!SAVE DM_BLUR
//!WIDTH DM_LOW.w
//!HEIGHT DM_LOW.h
//!COMPONENTS 3
//!DESC dark mode: neighbourhood
vec4 hook() {
    // r: how much of the surroundings is paper, g: 0 close to a drawn person,
    // b: 0 on solid skin.
    float beige = DM_FRAME_tex(vec2(0.5)).g;
    float s = 0.0, w = 0.0, person = 0.0;
    vec2 r = vec2(DM_LOW_size.y / 135.0 * 1.25) * DM_LOW_pt;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++) {
            float k = exp(-0.25 * float(x * x + y * y));
            vec2 d = DM_LOW_tex(DM_LOW_pos + vec2(x, y) * r).rg;
            s += k * (d.r - d.g * (1.0 - beige));
            w += k;
            person += k * DM_LOW_tex(DM_LOW_pos + vec2(x, y) * r * 4.0).b;
        }
    return vec4(s / w, 1.0 - smoothstep(0.015, 0.05, person / w) * (1.0 - beige),
                1.0 - smoothstep(0.5, 0.8, DM_LOW_tex(DM_LOW_pos).b) * (1.0 - beige), 1.0);
}

//!HOOK MAIN
//!BIND DM_PAPER
//!BIND DM_BLUR
//!BIND DM_FRAME
//!SAVE DM_SEED
//!WIDTH DM_PAPER.w 2 /
//!HEIGHT DM_PAPER.h 2 /
//!COMPONENTS 2
//!DESC dark mode: drop light text on dark fills
vec4 hook() {
    // White lettering inside a button or terminal is bright too, but little
    // of its neighbourhood is; real paper is mostly paper.
    // r: confident paper, g: all white. Half size from here on.
    vec2 p = DM_PAPER_tex(DM_PAPER_pos).rg;
    float white = p.r - p.g * (1.0 - DM_FRAME_tex(vec2(0.5)).g);
    return vec4(white * smoothstep(0.42, 0.55, DM_BLUR_tex(DM_PAPER_pos).r), white, 0.0, 1.0);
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
//!HOOK MAIN
//!BIND HOOKED
//!BIND DM_B
//!BIND DM_PAPER
//!BIND DM_PAGE
//!BIND DM_TILE
//!BIND DM_FRAME
//!DESC dark mode: recolour
#define DARK  vec3(@BACKGROUND@)
#define LIGHT @TEXT@

float paper(vec2 p, float beige) {
    vec2 m = DM_B_tex(p).rg;
    vec2 w = DM_PAPER_tex(p).rg;
    float white = (w.r - w.g * (1.0 - beige)) * DM_PAGE_tex(p).b;
    return smoothstep(0.3, 0.7, max(min(m.r, m.g), white));
}

float lowest(vec3 c) { return min(c.r, min(c.g, c.b)); }

vec3 relight(vec3 c) {
    // Coverage of the ink; the small toe hides compression noise near white.
    float a = 1.0 - lowest(c);
    vec3 ink = (c - (1.0 - a)) / max(a, 1e-4);
    float cover = a * smoothstep(0.0, 0.10, a);
    // Lift black to LIGHT, then keep dark hues readable.
    ink += (1.0 - max(ink.r, max(ink.g, ink.b))) * LIGHT;
    float y = dot(ink, vec3(0.2126, 0.7152, 0.0722));
    ink = mix(ink, vec3(1.0), clamp((0.42 - y) / max(1.0 - y, 1e-4), 0.0, 1.0));
    vec3 res = mix(DARK, ink, cover);
    // Vivid colours that already read well on dark stay exactly as they are.
    float vivid = smoothstep(0.45, 0.75, max(c.r, max(c.g, c.b)) - lowest(c));
    float gain = dot(c - res, vec3(0.2126, 0.7152, 0.0722));
    return mix(res, c, vivid * smoothstep(0.0, 0.05, gain));
}

vec4 hook() {
    vec4 src = HOOKED_tex(HOOKED_pos);
    vec2 frame = DM_FRAME_tex(vec2(0.5)).rg;
    float on = frame.r;
    if (on <= 0.0)
        return src;

    vec3 c = clamp(src.rgb, 0.0, 1.0);
    float m = paper(HOOKED_pos, frame.g);
    vec2 trim = 4.5 * max(1.0, HOOKED_size.x / 1920.0) * HOOKED_pt;
    if (m > 0.5)
        c = clamp(HOOKED_tex(clamp(HOOKED_pos, trim, 1.0 - trim)).rgb, 0.0, 1.0);
    vec3 res = mix(c, relight(c), m);
    if (DM_TILE_tex(HOOKED_pos).r > 0.999) // nothing but page around here
        return vec4(mix(src.rgb, res, on), src.a);

    // Outlines of kept objects are blended with white in the source. Undo
    // that blend against the colour just inside, or a bright fringe remains.
    float lo = m, hi = m;
    vec2 g = vec2(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 d = vec2(i < 2 ? -1.0 : 1.0, i % 2 == 0 ? -1.0 : 1.0);
        float v = paper(HOOKED_pos + d * 1.5 * HOOKED_pt, frame.g);
        lo = min(lo, v);
        hi = max(hi, v);
        g += d * v;
    }
    float edge = smoothstep(0.2, 0.8, hi - lo) * step(1e-3, dot(g, g));
    if (edge > 0.0) {
        vec3 obj = clamp(HOOKED_tex(HOOKED_pos - normalize(g) * 2.5 * HOOKED_pt).rgb, 0.0, 1.0);
        float a = clamp((1.0 - lowest(c)) / max(1.0 - lowest(obj), 0.05), 0.0, 1.0);
        res = mix(res, mix(DARK, obj, a), edge);
    }
    return vec4(mix(src.rgb, res, on), src.a);
}
