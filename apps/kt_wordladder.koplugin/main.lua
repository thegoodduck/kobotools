-- Word Ladder: Change one letter at a time to turn one word into another. Longer ladders every level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordladder = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordladder")
    local level = st:readSetting("level", 1)
    local W = K.words()
    local L, start, goal, sol, chain, G, won
    local function neighbours(w)
        local out = {}
        for i = 1, #w do
            local pre, post = w:sub(1, i - 1), w:sub(i + 1)
            for c = 97, 122 do
                local ch = string.char(c)
                if ch ~= w:sub(i, i) then local n = pre .. ch .. post; if W.set[n] then out[#out + 1] = n end end
            end
        end
        return out
    end
    local function setup()
        L = level <= 2 and 3 or (level <= 7 and 4 or 5)
        local want = math.min(7, 3 + math.floor(level / 3))
        local pool = W.byLen[L] or {}
        for _ = 1, 60 do
            local s = pool[math.random(#pool)]
            if K.niceWord(s) then
                local prev, dist, q, qi = { [s] = false }, { [s] = 0 }, { s }, 1
                local far = {}
                while qi <= #q do
                    local w = q[qi]; qi = qi + 1
                    if dist[w] >= want then break end
                    for _, n in ipairs(neighbours(w)) do
                        if dist[n] == nil then dist[n] = dist[w] + 1; prev[n] = w; q[#q + 1] = n; if dist[n] == want and K.niceWord(n) then far[#far + 1] = n end end
                    end
                end
                if #far > 0 then
                    start, goal = s, far[math.random(#far)]
                    sol = {}
                    local w = goal
                    while w do table.insert(sol, 1, w); w = prev[w] or nil end
                    break
                end
            end
        end
        chain = { start }
        won = false
    end
    local function status() G.set(won and ("Level " .. level .. " climbed in " .. (#chain - 1) .. " steps! ★ Next ▶") or string.format("Level %d · %s → %s · shortest is %d steps", level, start:upper(), goal:upper(), #sol - 1)) end
    local function paint(bb, x, y, w, h)
        local rows = {}
        for _, c in ipairs(chain) do rows[#rows + 1] = c end
        local showGoal = chain[#chain] ~= goal
        local n = #rows + (showGoal and 2 or 0)
        local rh = math.floor(math.min(110, (h - 20) / math.max(n, 6)))
        local ts = math.min(rh - 12, math.floor((w - 100) / L) - 12)
        local ox = x + math.floor((w - (ts + 12) * L) / 2)
        local function row(word, ry, prevWord, kind)
            for i = 1, L do
                local ch = word:sub(i, i)
                local changed = prevWord and prevWord:sub(i, i) ~= ch
                local match = ch == goal:sub(i, i)
                local bg = kind == "goal" and K.C.navy or (match and K.C.green or (changed and K.C.orange or K.C.lblue))
                K.rrect(bb, ox + (i - 1) * (ts + 12), ry, ts, rh - 12, bg, 12)
                K.drawText(bb, ch:upper(), math.floor((rh - 12) * 0.6), ox + (i - 1) * (ts + 12), ry, ts, rh - 12, (kind == "goal" or match or changed) and K.WHITE or K.BLACK, true)
            end
        end
        for i, wd in ipairs(rows) do row(wd, y + 10 + (i - 1) * rh, rows[i - 1], i == #rows and won and "goal" or nil) end
        if showGoal then
            K.drawText(bb, "⋮", 40, x, y + 10 + #rows * rh, w, rh, K.GRAY, true)
            row(goal, y + 10 + (#rows + 1) * rh, nil, "goal")
        end
    end
    local function try(t)
        t = (t or ""):lower():gsub("%s", "")
        local last = chain[#chain]
        if #t ~= L then K.info("Use a " .. L .. "-letter word.") return end
        local diff = 0
        for i = 1, L do if t:sub(i, i) ~= last:sub(i, i) then diff = diff + 1 end end
        if diff ~= 1 then K.info("Change exactly one letter of " .. last:upper() .. ".") return end
        if not W.set[t] then K.info(t:upper() .. " isn't in the dictionary.") return end
        chain[#chain + 1] = t
        if t == goal then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    G = K.game{ keep = { app = "wordladder",
        get = function() if won then return nil end return { s = start, g = goal, sol = sol, ch = chain, lv = level, L = L } end,
        set = function(t) if t.lv ~= level or type(t.s) ~= "string" or type(t.g) ~= "string" or type(t.sol) ~= "table" or type(t.ch) ~= "table" or #t.ch < 1 or #t.s ~= t.L then return false end start, goal, sol, chain, L, won = t.s, t.g, t.sol, t.ch, t.L, false end },
        title = "Word Ladder", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "Next word…", callback = function() if not won then K.input("Change one letter of " .. chain[#chain]:upper(), "", try) end end },
          { text = "Undo", callback = function() if #chain > 1 and not won then table.remove(chain); status(); G.redraw() end end },
          { text = "Hint", callback = function()
              -- next word on a shortest path from the current word
              local cur = chain[#chain]
              local prev, q, qi = { [cur] = false }, { cur }, 1
              while qi <= #q do local w = q[qi]; qi = qi + 1; if w == goal then break end for _, n in ipairs(neighbours(w)) do if prev[n] == nil then prev[n] = w; q[#q + 1] = n end end end
              if prev[goal] == nil then K.info("No path from here — try Undo.") return end
              local w = goal
              while prev[w] and prev[w] ~= cur do w = prev[w] end
              K.info("Try: " .. w:upper())
          end },
          { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordladder", is_doc_only = false }
