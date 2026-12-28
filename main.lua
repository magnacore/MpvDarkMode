-- DarkMode: turn white slides dark without inverting colours or video.
--
-- Copyright (C) 2026 Manuj Chandra
-- SPDX-License-Identifier: GPL-2.0-or-later

local mp = require "mp"
local msg = require "mp.msg"
local utils = require "mp.utils"

local opts = {
    key = "D",          -- toggle shortcut
    enabled = false,    -- start with dark mode on
    background = 0.09,  -- what white becomes (0 = black)
    text = 0.90,        -- what black becomes (1 = white)
}
require("mp.options").read_options(opts, "darkmode")

local function fill(template, vars)
    return (template:gsub("%$(%u+)", vars))
end

local PASS = [[
//!HOOK MAIN
//!BIND $SRC
$BIND//!SAVE $DST
//!WIDTH $SRC.w
//!HEIGHT $SRC.h
//!COMPONENTS $N
//!DESC dark mode: $OP $STRIDE
$EDGE
vec4 hook() {
    float r = floor($RADIUS.0 * $SRC_size.y / $LINES.0 + 0.5);
    float s = clamp(r - $DONE.0, 0.0, $STRIDE.0);
    vec2 v = $SRC_tex($SRC_pos).$CH;
    if ($EARLY && $HASTAIL == 0)
        return vec4(v, 0.0, 1.0);
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0) continue;
            vec2 o = vec2(x, y) * s;
            vec2 t = $TAP($SRC_pos + o * $SRC_pt).$CH;
$ROUND            v = $OP(v, t);
        }
$TAIL    return vec4(v, 0.0, 1.0);
}
]]

-- Second channel: same thing with the corners cut off.
local ROUND = [[
            if (x * y != 0 && s > 1.0)
                t.g = $TAP($SRC_pos + floor(o * 0.67 + 0.5) * $SRC_pt).g;
]]

-- Shrinking treats what is outside the frame like what is along its edge.
-- Otherwise a dark margin next to a slide would pass for thin ink.
local EDGE = [[
vec4 tap(vec2 p) {
    vec2 q = clamp(p, 0.5 * $SRC_pt, 1.0 - 0.5 * $SRC_pt);
    vec2 out_ = step(0.5 * $SRC_pt, abs(p - q));
    if (out_.x + out_.y == 0.0)
        return $SRC_tex(p);
    vec2 along = out_.x > 0.0 ? vec2(0.0, $SRC_pt.y) : vec2($SRC_pt.x, 0.0);
    float r = $RADIUS.0 * $SRC_size.y / $LINES.0;
    vec4 v = vec4(0.0);
    for (int i = -5; i <= 5; i++)
        v = max(v, $ORIG_tex(q + along * float(i) * r / 5.0));
    return v;
}
]]

-- Morphology in 3x3-tap passes with growing strides, which add up to `radius`
-- (in pixels of a `lines` high mask). Yields the passes and the final texture.
-- `orig` is the mask before growing, if that is not names[1].
-- `tile` names a coarse map that is 1 where a "min" pass has nothing to do.
local function morph(names, ops, strides, radius, lines, round, tile, epilogue, orig)
    local passes, n = {}, 0
    for i, op in ipairs(ops) do
        local done = 0
        for j, stride in ipairs(strides) do
            local last = i == #ops and j == #strides
            local vars = {
                SRC = names[n == 0 and 1 or 2 + (n - 1) % 2], DST = names[2 + n % 2],
                OP = op, STRIDE = tostring(stride), RADIUS = tostring(radius),
                LINES = tostring(lines), DONE = tostring(done), N = round and "2" or "1",
                CH = round and "rg" or "rr", TAIL = last and epilogue and epilogue.code or "", HASTAIL = last and epilogue and "1" or "0",
                BIND = last and epilogue and epilogue.bind or tile and "//!BIND " .. tile .. "\n" or "",
                EARLY = op == "max" and "min(v.r, v.g) >= 1.0"
                    or tile and tile .. "_tex(" .. "$SRC_pos).r > 0.999"
                    or "max(v.r, v.g) <= 0.0",
            }
            vars.TAP, vars.EDGE = vars.SRC .. "_tex", ""
            if op == "min" then
                vars.TAP, vars.ORIG = "tap", orig or names[1]
                vars.EDGE = fill(EDGE, vars)
                if not vars.BIND:find(vars.ORIG .. "\n", 1, true) then
                    vars.BIND = vars.BIND .. "//!BIND " .. vars.ORIG .. "\n"
                end
            end
            vars.EARLY, vars.TAIL = fill(vars.EARLY, vars), fill(vars.TAIL, vars)
            vars.ROUND = round and fill(ROUND, vars) or ""
            passes[#passes + 1] = fill(PASS, vars)
            done = done + stride
            n = n + 1
        end
    end
    return table.concat(passes, "\n"), names[2 + (n - 1) % 2]
end

-- Flood fill along columns, then rows: carry "known" (r, b) through open runs
-- (g, a), doubling the distance each pass (Kogge-Stone), up to twice
-- the last stride.
local FLOOD = [[
//!HOOK MAIN
$BIND//!BIND $OVER
//!SAVE $DST
//!WIDTH $OVER.w
//!HEIGHT $OVER.h
//!COMPONENTS 4
//!DESC dark mode: flood $AXIS $STRIDE
float open(vec4 m) { return smoothstep(0.5, 0.8, $THROUGH); }
vec4 hook() {
    vec2 o = vec2($AXIS) * $STRIDE.0 * $OVER_pt;
    if ($STRIDE == 1) {
        float w = open($OVER_tex($OVER_pos));
        float a = open($OVER_tex($OVER_pos - o));
        float b = open($OVER_tex($OVER_pos + o));
        vec3 k = vec3($SRC_tex($SRC_pos).r, $SRC_tex($SRC_pos - o).r, $SRC_tex($SRC_pos + o).r);
        if ($SECOND == 1)
            k = max(k, vec3($SRC_tex($SRC_pos).b, $SRC_tex($SRC_pos - o).b, $SRC_tex($SRC_pos + o).b));
        return vec4(max(k.x, w * k.y), w * a, max(k.x, w * k.z), w * b);
    }
    vec4 v = $SRC_tex($SRC_pos);
    if (max(v.g, v.a) <= 0.0)
        return v;
    vec2 a = $SRC_tex($SRC_pos - o).rg;
    vec2 b = $SRC_tex($SRC_pos + o).ba;
    return vec4(max(v.r, v.g * a.r), v.g * a.g, max(v.b, v.a * b.r), v.a * b.g);
}
]]

-- start: texture with the known places, over/through: where it can spread.
local function flood_axis(out, start, over, through, axis, second, strides)
    local src = start
    for _, stride in ipairs(strides) do
        local dst = "DM_F" .. (#out % 2)
        out[#out + 1] = fill(FLOOD, {
            SRC = src, DST = dst, AXIS = axis, STRIDE = tostring(stride),
            SECOND = second and "1" or "0", OVER = over, THROUGH = through,
            BIND = "//!BIND " .. src .. "\n",
        })
        src = dst
    end
    return src
end

local function flood_passes(start, over, through, result, strides)
    local out = {}
    local src = flood_axis(out, start, over, through, "0, 1", false, strides)
    src = flood_axis(out, src, over, through, "1, 0", true, strides)
    out[#out + 1] = fill([[
//!HOOK MAIN
//!BIND $SRC
//!SAVE $RESULT
//!WIDTH $SRC.w
//!HEIGHT $SRC.h
//!COMPONENTS 1
//!DESC dark mode: flood result
vec4 hook() {
    // One pixel wider, to take in the soft pixels around the filled area.
    vec4 v = vec4(0.0);
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            v = max(v, $SRC_tex($SRC_pos + vec2(x, y) * $SRC_pt));
    return vec4(max(v.r, v.b));
}
]], {SRC = src, RESULT = result})
    return table.concat(out, "\n")
end

-- Same, but only what lies between two known places, one on either side.
local function gap_passes(start, over, through, result, strides)
    local out, save = {}, [[
//!HOOK MAIN
//!BIND $SRC
$BIND//!SAVE $RESULT
//!WIDTH $SRC.w
//!HEIGHT $SRC.h
//!COMPONENTS 1
//!DESC dark mode: gaps
vec4 hook() {
    vec4 v = $SRC_tex($SRC_pos);
    return vec4(max(min(v.r, v.b), $OTHER));
}
]]
    local src = flood_axis(out, start, over, through, "0, 1", false, strides)
    out[#out + 1] = fill(save, {SRC = src, RESULT = result .. "0", BIND = "", OTHER = "0.0"})
    src = flood_axis(out, start, over, through, "1, 0", false, strides)
    out[#out + 1] = fill(save, {
        SRC = src, RESULT = result, BIND = "//!BIND " .. result .. "0\n",
        OTHER = result .. "0_tex(" .. src .. "_pos).r",
    })
    return "\n" .. table.concat(out, "\n") .. "\n"
end

-- Hop from known paper to enclosed white at most ~22 px away.
-- r, g: page, b: is white at this position part of the page at all, a: is shade?
local HOP = [[

//!HOOK MAIN
//!BIND DM_SEED
//!BIND DM_CORE
//!BIND DM_BLUR
//!BIND DM_FLOOD
//!BIND $GROWN
//!BIND $BLOCKS
//!SAVE DM_PAGE
//!WIDTH DM_SEED.w
//!HEIGHT DM_SEED.h
//!COMPONENTS 4
//!DESC dark mode: recover enclosed paper
vec4 hook() {
    vec2 n = DM_BLUR_tex(DM_SEED_pos).rg;
    float hop = n.g * smoothstep(0.3, 0.7, $BLOCKS_tex($BLOCKS_pos).r)
              * smoothstep(0.2, 0.6, $GROWN_tex($GROWN_pos).r);
    // Thin white (lettering) needs clearly white surroundings to be page,
    // and not to be part of a large solid block, such as a picture.
    float near = smoothstep(0.3, 0.7, $BLOCKS_tex($BLOCKS_pos).r);
    float seed = near * smoothstep(0.42, 0.55, n.r);
    float sure = near * smoothstep(0.55, 0.65, n.r);
    if (hop > 0.0 || seed > sure) {
        float core = 0.0;
        for (int y = -1; y <= 1; y++)
            for (int x = -1; x <= 1; x++)
                core = max(core, DM_CORE_texOff(vec2(x, y) * 1.5).g);
        core = smoothstep(0.3, 0.6, core);
        hop *= core;
        seed = max(seed * core, sure);
    }
    hop = smoothstep(0.5, 0.8, hop); // all or nothing, or drawings turn see-through
    float flood = DM_FLOOD_tex(DM_FLOOD_pos).r;
    float gate = max(seed, max(flood, hop));
    vec2 w = DM_SEED_tex(DM_SEED_pos).gb;
    return vec4(vec2(max(w.x * gate, smoothstep(0.4, 0.6, w.y * flood))), gate, flood);
}
]]

local function hop_passes(blocks)
    local grow, near = morph({"DM_FLOOD", "DM_H1", "DM_H2"}, {"max"}, {1, 3, 6}, 10, 540)
    return grow .. fill(HOP, {GROWN = near, BLOCKS = blocks})
end

local QUARTER = [[
//!HOOK MAIN
//!BIND DM_FLOOD
//!SAVE DM_Q0
//!WIDTH DM_FLOOD.w 2 /
//!HEIGHT DM_FLOOD.h 2 /
//!COMPONENTS 1
//!DESC dark mode: quarter size
vec4 hook() {
    vec2 o = 0.5 * DM_FLOOD_pt;
    return vec4(max(max(DM_FLOOD_tex(DM_FLOOD_pos + o).r, DM_FLOOD_tex(DM_FLOOD_pos - o).r),
                    max(DM_FLOOD_tex(DM_FLOOD_pos + vec2(o.x, -o.y)).r,
                        DM_FLOOD_tex(DM_FLOOD_pos + vec2(-o.x, o.y)).r)));
}

]]

-- 1 where everything within at least 16 px is page.
local TILE = [[
//!HOOK MAIN
//!BIND DM_A
//!SAVE DM_TILE0
//!WIDTH DM_A.w 8 /
//!HEIGHT DM_A.h 8 /
//!COMPONENTS 1
//!DESC dark mode: tiles
vec4 hook() {
    vec2 v = vec2(1.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            v = min(v, DM_A_tex(DM_A_pos + DM_A_pt * (vec2(x, y) * 2.0 - 3.0)).rg);
    return vec4(min(v.r, v.g));
}

//!HOOK MAIN
//!BIND DM_TILE0
//!SAVE DM_TILE
//!WIDTH DM_TILE0.w
//!HEIGHT DM_TILE0.h
//!COMPONENTS 1
//!DESC dark mode: tiles, margin
vec4 hook() {
    float v = 1.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++)
            v = min(v, DM_TILE0_texOff(vec2(x, y)).r);
    return vec4(v);
}
]]

-- Headlines: solid black shapes up to 72 px thick are ink as well, unless
-- something that is not a letter is attached to them: skin or solid colour (a
-- drawing), a grey panel, or white lettering (a button, glossy hair). A
-- dark gap between two thicker things is no letter either. Those are looked for at low resolution and spread through the connected dark shape.
local BOLD_IN = [[
//!HOOK MAIN
//!BIND DM_PAGE
//!SAVE DM_P0
//!WIDTH DM_PAGE.w 2 /
//!HEIGHT DM_PAGE.h 2 /
//!COMPONENTS 1
//!DESC dark mode: quarter size page
vec4 hook() {
    // The maximum keeps narrow gaps between letters open.
    vec2 o = 0.5 * DM_PAGE_pt;
    float v = max(max(DM_PAGE_tex(DM_PAGE_pos + o).r, DM_PAGE_tex(DM_PAGE_pos - o).r),
                  max(DM_PAGE_tex(DM_PAGE_pos + vec2(o.x, -o.y)).r, DM_PAGE_tex(DM_PAGE_pos + vec2(-o.x, o.y)).r));
    return vec4(v);
}

//!HOOK MAIN
//!BIND DM_P0
//!SAVE DM_P3
//!WIDTH DM_P0.w
//!HEIGHT DM_P0.h
//!COMPONENTS 1
//!DESC dark mode: part shapes that barely touch
vec4 hook() {
    float v = 0.0;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            v = max(v, DM_P0_texOff(vec2(x, y)).r);
    return vec4(v);
}

//!HOOK MAIN
//!BIND DM_PAPER
//!BIND DM_PAGE
//!BIND DM_CORE
//!BIND DM_B
//!BIND DM_TILE
//!SAVE DM_N0
//!WIDTH DM_PAPER.w 8 /
//!HEIGHT DM_PAPER.h 8 /
//!COMPONENTS 4
//!DESC dark mode: not a letter
vec4 hook() {
    // r: thin white lettering (the holes in heavy letters are wide), g: skin, b: solid colour, a: light grey
    vec4 s = vec4(0.0);
    if (DM_TILE_tex(DM_PAPER_pos).r > 0.999)
        return s;
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++) {
            vec2 p = DM_PAPER_pos + DM_PAPER_pt * (vec2(x, y) * 2.0 - 3.0);
            vec4 w = DM_PAPER_tex(p);
            vec2 g = DM_PAGE_tex(p).ba;
            vec2 o = 1.5 * DM_CORE_pt;
            float wide = max(max(DM_CORE_tex(p + o).g, DM_CORE_tex(p - o).g),
                             max(DM_CORE_tex(p + vec2(o.x, -o.y)).g, DM_CORE_tex(p + vec2(-o.x, o.y)).g));
            wide = smoothstep(0.3, 0.6, max(wide, DM_CORE_tex(p).g));
            s += vec4(w.r * (1.0 - w.g) * (1.0 - g.x) * (1.0 - wide), w.g, (1.0 - smoothstep(0.3, 0.5, w.a)) * (1.0 - DM_B_tex(p).r),
                      w.b * (1.0 - g.y) * (1.0 - w.r));
        }
    return s / 16.0;
}

//!HOOK MAIN
//!BIND DM_N0
//!BIND DM_BLUR
//!SAVE DM_N1
//!WIDTH DM_N0.w
//!HEIGHT DM_N0.h
//!COMPONENTS 2
//!DESC dark mode: not a letter, area
vec4 hook() {
    vec4 s = vec4(0.0);
    float r = DM_N0_size.y / 135.0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++)
            s += DM_N0_texOff(vec2(x, y) * r);
    s = smoothstep(vec4(0.09, 0.10, 0.25, 0.20), vec4(0.15, 0.20, 0.45, 0.35), s / 25.0);
    // Clothes of a drawn person stand on their own, other colour (a selection,
    // a banner) may just touch a headline and has to be on two sides of it.
    float clothes = s.b * (1.0 - DM_BLUR_tex(DM_N0_pos).g);
    return vec4(max(max(s.r, s.g), max(s.a, clothes)), s.b, 0.0, 1.0);
}

]]

local THICK = [[

//!HOOK MAIN
//!BIND $CLOSED
//!BIND DM_N1
//!SAVE DM_THICK
//!WIDTH $CLOSED.w
//!HEIGHT $CLOSED.h
//!COMPONENTS 2
//!DESC dark mode: too thick
vec4 hook() {
    // r: thick or solid colour, g: thick
    float thick = 1.0 - $CLOSED_tex($CLOSED_pos).r;
    return vec4(max(thick, DM_N1_tex(DM_N1_pos).g), thick, 0.0, 1.0);
}

//!HOOK MAIN
//!BIND DM_THICK
//!SAVE DM_NEAR
//!WIDTH DM_THICK.w 2 /
//!HEIGHT DM_THICK.h 2 /
//!COMPONENTS 1
//!DESC dark mode: where shadows may be
vec4 hook() {
    float v = 0.0;
    vec2 r = vec2(DM_THICK_size.y / 270.0 * 5.0) * DM_THICK_pt;
    for (int y = -4; y <= 4; y++)
        for (int x = -4; x <= 4; x++)
            v = max(v, DM_THICK_tex(DM_THICK_pos + vec2(x, y) * r).g
                       * (1.0 - smoothstep(2.0, 4.5, length(vec2(x, y)))));
    return vec4(v);
}

]]

local BOLD = [[

//!HOOK MAIN
//!BIND $CLOSED
//!BIND DM_VETO
//!BIND DM_GAP
//!BIND DM_PAPER
//!SAVE DM_BOLD
//!WIDTH DM_P0.w
//!HEIGHT DM_P0.h
//!COMPONENTS 2
//!DESC dark mode: headlines
vec4 hook() {
    // Stay clear of the rim of the page.
    float bold = 1.0;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            bold = min(bold, $CLOSED_texOff(vec2(x, y)).r);
    bold *= (1.0 - max(DM_VETO_tex(DM_VETO_pos).r, DM_GAP_tex(DM_GAP_pos).r));
    if (bold <= 0.0)
        return vec4(0.0);
    // r: black and its soft rim, g: also the holes in the letters.
    float black = 0.0;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            black = max(black, DM_PAPER_tex($CLOSED_pos + vec2(x, y) * $CLOSED_pt).a);
    bold = smoothstep(0.3, 0.7, bold);
    return vec4(bold * smoothstep(0.6, 0.9, black), bold, 0.0, 1.0);
}
]]

local function bold_passes()
    local close, closed = morph({"DM_P0", "DM_P1", "DM_P2"}, {"max", "min"}, {1, 3, 5}, 9, 270)
    return BOLD_IN .. close .. fill(THICK, {CLOSED = closed})
        .. flood_passes("DM_N1", "DM_P3", "1.0 - m.r", "DM_VETO", {1, 2, 4, 8, 16, 32, 64})
        .. gap_passes("DM_THICK", "DM_P3", "1.0 - m.r", "DM_GAP", {1, 2, 4, 8, 16, 32, 64}) .. fill(BOLD, {CLOSED = closed})
end

local function generated_passes()
    -- Blocks: at least 128 px in both directions at 1080p.
    local blocks, block_tex = morph({"DM_Q0", "DM_Q1", "DM_Q2"}, {"max", "min"}, {1, 3, 9, 3}, 16, 270)
    -- Closing: absorb ink up to 28 px thick into the page. Shrinking goes one
    -- step further, so the soft outline of a kept object stays with the object;
    -- the final pass hands white pixels back to the page at full precision.
    local grow, grown = morph({"DM_PAGE", "DM_A", "DM_B"}, {"max"}, {1, 3, 3}, 7, 540, true, nil, {
        bind = "//!BIND DM_BLUR\n",
        code = "    v *= DM_BLUR_tex($SRC_pos).b;\n",
    })
    assert(grown == "DM_A")
    local shrink, mask = morph({"DM_A", "DM_B", "DM_A"}, {"min"}, {1, 3, 4}, 8, 540, true, "DM_TILE", nil, "DM_PAGE")
    assert(mask == "DM_B")
    local close = grow .. "\n" .. TILE .. "\n" .. shrink
    return {
        -- Shadows are page too.
        FLOOD = flood_passes("DM_CORE", "DM_SEED", "max(m.g, m.b)", "DM_FLOOD", {1, 2, 4, 8, 16, 32, 64}),
        BLOCKS = QUARTER .. blocks,
        PAGE = hop_passes(block_tex), CLOSE = close, BOLD = bold_passes(),
    }
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

-- mpv caches shaders by path, so the settings are part of the file name.
local function build_shader()
    local source = utils.join_path(mp.get_script_directory(), "shaders/darkmode.glsl")
    local code = read_file(source)
    if not code then return nil, "cannot read " .. source end
    local bg = ("%.3f"):format(math.max(0, math.min(1, opts.background)))
    local text = ("%.3f"):format(math.max(0, math.min(1, opts.text)))
    local parts = generated_passes()
    parts.BACKGROUND, parts.TEXT = bg, text
    code = code:gsub("@(%u+)@", parts)

    local dir = mp.command_native({"expand-path", "~~cache/"})
    if dir == "" then -- mpv --no-config
        dir = os.getenv("TMPDIR") or os.getenv("TEMP") or "/tmp"
    elseif not utils.file_info(dir) then
        mp.command_native({name = "subprocess", args = {"mkdir", "-p", dir}, playback_only = false})
    end
    local path = utils.join_path(dir, ("darkmode-%s-%s.glsl"):format(bg, text))
    if read_file(path) ~= code then
        local f, err = io.open(path, "wb")
        if not f then return nil, err end
        f:write(code)
        f:close()
    end
    return path
end

local shader
local active = false

local function set(on, quiet)
    if on and not shader then
        local err
        shader, err = build_shader()
        if not shader then
            msg.error(err)
            mp.osd_message("Dark mode failed: " .. err, 4)
            return
        end
    end
    if on ~= active then
        mp.commandv("change-list", "glsl-shaders", on and "append" or "remove", shader)
        active = on
    end
    if quiet then return end
    local vo = mp.get_property("current-vo", "")
    if on and vo ~= "" and not vo:match("^gpu") and vo ~= "libmpv" then
        mp.osd_message("Dark mode needs vo=gpu or vo=gpu-next (current: " .. vo .. ")", 4)
    else
        mp.osd_message("Dark mode: " .. (on and "on" or "off"))
    end
end

mp.add_key_binding(opts.key, "toggle", function() set(not active) end)
if opts.enabled then set(true, true) end
