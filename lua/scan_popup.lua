-- scan_popup.lua (Search & Destroy)
-- The scan window ('xset scanwin on'): what the last scan saw, and where.
-- 'xset smartscan' decides which rows it is given and which are targets.
-- Dependencies: window.lua (xg_apply_fonts_to, xg_palette, xg_round_box).

require "movewindow"
require "scrollbar"

local SC_WIN      = "snd_sc"
local SC_W        = 340   -- default width
local SC_MIN_W    = 220
local SC_MIN_H    = 90
local SC_SB_W = 10
local _sb     = nil
local SC_PAD      = 6
local SC_INDENT   = 14
local SC_MAX_ROWS = 20    -- lines shown before the player sizes the window
local SC_BODY_HS  = "zz_snd_sc_body"

local _created = false
local _winfo   = nil
local _hits    = {}
local _room    = nil    -- where the scan was made
local _moved   = false  -- left that room, so the scan is cleared
local _width, _height   -- nil height: fit the list
local _scroll, _shown, _total = 0, 0, 0
local _drag_x, _drag_y, _resized

local function is_shown()
    return _created and WindowInfo(SC_WIN, 5) and true or false
end

local function load_size()
    if _width then return end
    _width  = tonumber(GetVariable and GetVariable("snd_sc_w")) or SC_W
    _height = tonumber(GetVariable and GetVariable("snd_sc_h"))
end

-- A heading for each direction, then what is there, like entries counted.
local function list_lines()
    local out, seen, where = {}, {}, nil
    for _, h in ipairs(_hits) do
        if h.where ~= where then
            where, seen = h.where, {}
            -- A door can come before any direction's heading.
            if where ~= "" then out[#out+1] = { heading = tostring(where) .. ":" } end
        end
        local text = (h.tag and ("[" .. h.tag .. "] ") or "") .. (h.text or h.mob)
        local key = text .. (h.lit and "*" or "")
        if seen[key] then
            seen[key].count = seen[key].count + 1
        else
            seen[key] = { text = text, lit = h.lit, count = 1, tag = h.tag, runs = h.runs }
            out[#out+1] = seen[key]
        end
    end
    return out
end

-- What to say when the scan has nobody to list.
local function empty_note()
    if _moved then
        -- An unmapped room may only have been looked at again.
        return (tostring(_room) == "-1" and "Scan cleared" or "You have moved") .. " - scan again."
    end
    return "No targets visible."
end

local function luminance(c)    -- 0xBBGGRR
    return 0.299 * (c % 256) + 0.587 * (math.floor(c / 256) % 256)
         + 0.114 * (math.floor(c / 65536) % 256)
end

-- jump: a new scan, so start where the first target is.
local draw
function draw(jump)
    local normal, bold, small = xg_apply_fonts_to(SC_WIN)
    local P = xg_palette()
    local lh = Theme.TextHeight(SC_WIN, normal)
    local row_h = lh + 4
    local _, top = Theme.BodyMetrics(SC_WIN, normal, lh, 1)
    load_size()
    local width = _width

    local list = list_lines()
    local anyone = false
    for _, h in ipairs(_hits) do anyone = anyone or not h.door end
    -- Doors alone: still say nobody was found.
    if not anyone and #list > 0 then
        table.insert(list, 1, { note = empty_note() })
    end
    _total = #list
    local footer = 0
    local height, shown
    if _height then
        -- Never too short for a heading, a line and the scroll note.
        height = math.max(_height, top + 8 + 3 * row_h)
        shown = math.max(1, math.floor((height - top - 8) / row_h) - footer)
    else
        shown = math.min(math.max(1, _total), SC_MAX_ROWS)
    end
    local cut = _total > shown
    if cut then
        if not _height then footer = footer + 1 else shown = math.max(1, shown - 1) end
    end
    height = height or (top + 4 + (shown + footer) * row_h + 4)

    if jump then
        _scroll = 0
        for i, l in ipairs(list) do
            if l.lit then
                if i > shown then _scroll = i - math.min(shown, 2) end
                break
            end
        end
    end
    _scroll = math.max(0, math.min(_scroll, _total - shown))
    _shown = shown

    WindowResize(SC_WIN, width, height, P.bg)
    WindowRectOp(SC_WIN, miniwin.rect_fill, 0, 0, width, height, P.bg)

    WindowDeleteHotspot(SC_WIN, SC_BODY_HS)
    WindowAddHotspot(SC_WIN, SC_BODY_HS, 0, top, width, height, "", "", "", "", "snd_sc_menu",
        "", miniwin.cursor_arrow or 0, 0)
    if WindowScrollwheelHandler then
        WindowScrollwheelHandler(SC_WIN, SC_BODY_HS, "snd_sc_scroll")
    end

    local edge = width - (cut and SC_SB_W + 4 or 0)
    local y = top + 4
    if _total == 0 then
        WindowText(SC_WIN, small, empty_note(), SC_PAD, y + 2, edge - SC_PAD, 0, P.dim, false)
        y = y + row_h
    end
    -- 'target' lists only targets, so there is nothing to pick out.
    local colour = not (type(scan_mode) == "function" and scan_mode() == "target")
                   and type(scan_highlight) == "function" and scan_highlight()
    -- Scrolled into the middle of a direction: its heading takes the top line.
    local view = {}
    for i = _scroll + 1, math.min(_total, _scroll + shown) do view[#view+1] = list[i] end
    local first = _scroll + 1
    if view[1] and not view[1].heading and not view[1].note and shown > 1 then
        for i = _scroll, 1, -1 do
            if list[i].heading then
                view[1], first = list[i], first + 1
                break
            end
        end
    end
    for _, l in ipairs(view) do
        if l.note then
            WindowText(SC_WIN, small, l.note, SC_PAD, y + 2, edge - SC_PAD, 0, P.dim, false)
        elseif l.heading then
            WindowText(SC_WIN, bold, l.heading, SC_PAD, y + 2, edge - SC_PAD, 0, P.muted, false)
        else
            local ink, behind = P.text, nil
            if l.lit and colour then
                local fill = ColourNameToRGB(colour)    -- 0xBBGGRR
                WindowRectOp(SC_WIN, miniwin.rect_fill, 2, y, edge - 2, y + row_h, fill)
                behind = luminance(fill)
                ink = behind > 140 and 0x000000 or 0xFFFFFF
            end
            local x = SC_PAD + SC_INDENT
            local right = edge - SC_PAD
            -- The count keeps its place when a long name is cut short.
            local many = l.count > 1 and (" x" .. l.count) or ""
            local room = right - (many ~= "" and WindowTextWidth(SC_WIN, normal, many) or 0)
            local rest = l.text
            local function piece(s, c)
                -- A right edge of 0 would mean "the window's", so skip instead.
                if x < room then WindowText(SC_WIN, normal, s, x, y + 2, room, 0, c, false) end
                x = x + WindowTextWidth(SC_WIN, normal, s)
                rest = rest:sub(#s + 1)
            end
            if l.runs then
                if l.tag then piece("[" .. l.tag .. "] ", ink) end
                for _, r in ipairs(l.runs) do
                    local c = r.colour
                    if behind and math.abs(luminance(c) - behind) < 60 then c = ink end
                    piece(r.text, c)
                end
            end
            if x < room then WindowText(SC_WIN, normal, rest, x, y + 2, room, 0, ink, false) end
            if many ~= "" then
                local after = math.min(room, x + WindowTextWidth(SC_WIN, normal, rest))
                WindowText(SC_WIN, normal, many, after, y + 2, 0, 0, ink, false)
            end
        end
        y = y + row_h
    end
    if cut then
        WindowText(SC_WIN, small, first .. "-" .. math.min(_total, _scroll + shown) .. " of " .. _total .. " - scroll", SC_PAD, y + 2,
                   edge - SC_PAD, 0, P.dim, false)
        y = y + row_h
    end
    if cut and ScrollBar then
        local x = width - SC_SB_W - 3
        -- Ending above the resize grip, which would otherwise lie under its arrow.
        if not _sb then
            _sb = ScrollBar.new(SC_WIN, "sc", x, top + 2, x + SC_SB_W, height - 17)
            _sb:addUpdateCallback(nil, function(step) _scroll = step - 1; draw() end)
        else
            _sb:setRect(x, top + 2, x + SC_SB_W, height - 17)
        end
        _sb:setScroll(_scroll + 1, shown, _total, true)
        _sb:draw(true)
    elseif _sb then
        _sb.keepscrolling = ""   -- a held arrow would draw it again
        _sb:unInit()
        _sb = nil
    end
    Theme.DressWindow(SC_WIN, normal, snd_title("SnD Scan"))
    if Theme.AddResizeTag then
        Theme.AddResizeTag(SC_WIN, 1, nil, nil,
            "snd_sc_resize_dn", "snd_sc_resize_mv", "snd_sc_resize_up")
    end

    -- Left of Window Dock's own button when there is one.
    local right = width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(SC_WIN, "0mwdock_" .. SC_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(SC_WIN, normal, "[x]") - 6
    local ty = math.max(0, math.floor((top - lh) / 2))
    xg_round_box(SC_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(SC_WIN, normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    WindowDeleteHotspot(SC_WIN, "snd_sc_close")
    WindowAddHotspot(SC_WIN, "snd_sc_close", x1, 0, right, top, "", "", "", "",
        "snd_sc_close_click", "Close the scan window", miniwin.cursor_hand, 0)

    Repaint()
end

function snd_sc_scroll(flags)
    local step = bit.band(flags or 0, 0x100) ~= 0 and 3 or -3
    local to = math.max(0, math.min(_total - _shown, _scroll + step))
    if to == _scroll then return end
    _scroll = to
    if _sb then _sb.step = to + 1 end
    draw()
end

function snd_sc_resize_dn()
    _drag_x, _drag_y = WindowInfo(SC_WIN, 17), WindowInfo(SC_WIN, 18)
    _resized = false
end

function snd_sc_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local x, y = WindowInfo(SC_WIN, 17), WindowInfo(SC_WIN, 18)
    if x == _drag_x and y == _drag_y then return end
    _resized = true
    _width  = math.max(SC_MIN_W, _width + x - _drag_x)
    _height = math.max(SC_MIN_H, (_height or WindowInfo(SC_WIN, 4)) + y - _drag_y)
    _drag_x, _drag_y = x, y
    draw()
end

function snd_sc_resize_up()
    if not _resized then return end
    SetVariable("snd_sc_w", tostring(_width))
    SetVariable("snd_sc_h", tostring(_height))
    draw()
    SaveState()
end

function snd_sc_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(SC_WIN, flags)
end

function scan_popup_reset()
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(SC_WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
end

-- hits: { { where = "2 North", mob = "...", text = "(I) ...", tag = "CP",
-- lit = true }, ... } from one scan. Every scan opens the window, so an empty
-- result is not mistaken for a broken window.
function scan_popup_show(hits)
    _hits = hits or {}
    _room, _moved = gmcp("room.info.num"), false
    if not _created then
        load_size()
        local sx = tonumber(GetInfo(281)) or 1920
        _winfo = movewindow.install(SC_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_sc_menu },
            { x = math.max(0, sx - _width - 40), y = 380 })
        -- A place saved for a narrower window can hang off the right edge.
        local left = math.max(0, math.min(_winfo.window_left, sx - _width))
        local sy = tonumber(GetInfo(280)) or 1080
        local top = math.max(0, math.min(_winfo.window_top, sy - SC_MIN_H))
        _winfo.window_left, _winfo.window_top = left, top
        WindowCreate(SC_WIN, left, top, _width, 100,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    local was = is_shown()
    WindowShow(SC_WIN, true)
    draw(true)
    if not was and type(z_order_boost) == "function" then z_order_boost(SC_WIN) end
end

function scan_popup_on_room(rmid)
    -- Unmapped rooms all report -1, so any arrival there counts as a move.
    local same = tostring(rmid) == tostring(_room) and tostring(rmid) ~= "-1"
    if _moved or same or not is_shown() then return end
    _hits, _moved = {}, true
    draw()
end

function scan_popup_hide()
    _hits = {}
    if is_shown() then WindowShow(SC_WIN, false) end
end

function snd_sc_close_click(flags)
    if snd_sc_menu(flags) then return end
    scan_popup_hide()
end

function scan_popup_save_state()
    if _created then movewindow.save_state(SC_WIN) end
end

function scan_popup_destroy()
    if not _created then return end
    if WindowInfo(SC_WIN, 1) then WindowDelete(SC_WIN) end
    _created, _sb = false, nil
end
