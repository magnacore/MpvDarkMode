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
            vec2 t = $SRC_tex($SRC_pos + o * $SRC_pt).$CH;
$ROUND            v = $OP(v, t);
        }
$TAIL    return vec4(v, 0.0, 1.0);
}
]]

-- Second channel: same thing with the corners cut off.
local ROUND = [[
            if (x * y != 0 && s > 1.0)
                t.g = $SRC_tex($SRC_pos + floor(o * 0.67 + 0.5) * $SRC_pt).g;
]]

-- Morphology in 3x3-tap passes with growing strides, which add up to `radius`
-- (in pixels of a `lines` high mask). Yields the passes and the final texture.
-- `tile` names a coarse map that is 1 where a "min" pass has nothing to do.
local function morph(names, ops, strides, radius, lines, round, tile, epilogue)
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
            vars.EARLY, vars.TAIL = fill(vars.EARLY, vars), fill(vars.TAIL, vars)
            vars.ROUND = round and fill(ROUND, vars) or ""
            passes[#passes + 1] = fill(PASS, vars)
            done = done + stride
            n = n + 1
        end
    end
    return table.concat(passes, "\n"), names[2 + (n - 1) % 2]
end

-- Flood fill along columns, then rows: carry "known paper" (r, b) through runs
-- of white (g, a), doubling the distance each pass (Kogge-Stone), up to 62 px.
local FLOOD = [[
//!HOOK MAIN
$BIND//!BIND DM_SEED
//!SAVE $DST
//!WIDTH DM_SEED.w
//!HEIGHT DM_SEED.h
//!COMPONENTS 4
//!DESC dark mode: flood $AXIS $STRIDE
vec4 hook() {
    vec2 o = vec2($AXIS) * $STRIDE.0 * DM_SEED_pt;
    if ($STRIDE == 1) {
        float w = smoothstep(0.5, 0.8, DM_SEED_tex(DM_SEED_pos).g);
        float a = smoothstep(0.5, 0.8, DM_SEED_tex(DM_SEED_pos - o).g);
        float b = smoothstep(0.5, 0.8, DM_SEED_tex(DM_SEED_pos + o).g);
        vec3 k = vec3($SRC_tex($SRC_pos).r, $SRC_tex($SRC_pos - o).r, $SRC_tex($SRC_pos + o).r);
        if ($SECOND == 1)
            k = max(k, vec3($SRC_tex($SRC_pos).b, $SRC_tex($SRC_pos - o).b, $SRC_tex($SRC_pos + o).b));
        return vec4(max(k.x, w * k.y), w * a, max(k.x, w * k.z), w * b);
    }
    vec4 v = $SRC_tex($SRC_pos);
    vec2 a = $SRC_tex($SRC_pos - o).rg;
    vec2 b = $SRC_tex($SRC_pos + o).ba;
    return vec4(max(v.r, v.g * a.r), v.g * a.g, max(v.b, v.a * b.r), v.a * b.g);
}
]]

local function flood_passes()
    local out, src = {}, "DM_CORE"
    for second, axis in ipairs({"0, 1", "1, 0"}) do
        for _, stride in ipairs({1, 2, 4, 8, 16}) do
            local dst = "DM_F" .. (#out % 2)
            out[#out + 1] = fill(FLOOD, {
                SRC = src, DST = dst, AXIS = axis, STRIDE = tostring(stride),
                SECOND = tostring(second - 1),
                BIND = src == "DM_SEED" and "" or "//!BIND " .. src .. "\n",
            })
            src = dst
        end
    end
    out[#out + 1] = fill([[
//!HOOK MAIN
//!BIND $SRC
//!SAVE DM_FLOOD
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
]], {SRC = src})
    return table.concat(out, "\n")
end

-- Hop from known paper to enclosed white at most ~22 px away.
-- r, g: page, b: is white at this position part of the page at all?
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
//!COMPONENTS 3
//!DESC dark mode: recover enclosed paper
vec4 hook() {
    vec2 n = DM_BLUR_tex(DM_SEED_pos).rg;
    float hop = n.g * smoothstep(0.3, 0.7, $BLOCKS_tex($BLOCKS_pos).r)
              * smoothstep(0.2, 0.6, $GROWN_tex($GROWN_pos).r);
    // Thin white (lettering) needs clearly white surroundings to be page.
    float seed = smoothstep(0.42, 0.55, n.r);
    float sure = smoothstep(0.55, 0.65, n.r);
    if (hop > 0.0 || seed > sure) {
        float core = 0.0;
        for (int y = -1; y <= 1; y++)
            for (int x = -1; x <= 1; x++)
                core = max(core, DM_CORE_texOff(vec2(x, y) * 1.5).g);
        core = smoothstep(0.3, 0.6, core);
        hop *= core;
        seed = max(seed * core, sure);
    }
    float gate = max(seed, max(DM_FLOOD_tex(DM_FLOOD_pos).r, hop));
    return vec4(vec2(DM_SEED_tex(DM_SEED_pos).g * gate), gate, 1.0);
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
    local shrink, mask = morph({"DM_A", "DM_B", "DM_A"}, {"min"}, {1, 3, 4}, 8, 540, true, "DM_TILE")
    assert(mask == "DM_B")
    local close = grow .. "\n" .. TILE .. "\n" .. shrink
    return {
        FLOOD = flood_passes(), BLOCKS = QUARTER .. blocks,
        PAGE = hop_passes(block_tex), CLOSE = close,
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
