-- Durak: the great Russian card game. Attack, beat with higher cards or trumps — and don't be the "fool" left holding cards.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.durak = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local function rank(c) return (c - 1) % 9 + 6 end
    local function suit(c) return math.floor((c - 1) / 9) + 1 end
    local RN = { [6] = "6", [7] = "7", [8] = "8", [9] = "9", [10] = "10", [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
    local function kr(c) local r = rank(c) return r == 14 and 1 or r end -- rank for K.card (ace = 1)
    local function name(c) return RN[rank(c)] .. K.SUITS[suit(c)] end
    local function beats(s, d, a)
        if suit(d) == suit(a) then return rank(d) > rank(a) end
        return suit(d) == s.trump and suit(a) ~= s.trump
    end
    local function sortHand(s, h)
        table.sort(h, function(a, b)
            local ta, tb = suit(a) == s.trump and 1 or 0, suit(b) == s.trump and 1 or 0
            if ta ~= tb then return ta < tb end
            if suit(a) ~= suit(b) then return suit(a) < suit(b) end
            return rank(a) < rank(b)
        end)
    end
    local function copyS(s)
        local n = D.copy1(s)
        n.hands = { D.copy1(s.hands[1]), D.copy1(s.hands[2]) }
        n.deck, n.log = D.copy1(s.deck), D.copy1(s.log)
        n.tab = {}
        for i, p in ipairs(s.tab) do n.tab[i] = { a = p.a, d = p.d } end
        return n
    end
    local function say(s, t) table.insert(s.log, 1, t) while #s.log > 3 do table.remove(s.log) end end
    local function who(p) return p == 1 and "You" or "Computer" end
    local function open(s) for i, p in ipairs(s.tab) do if not p.d then return i, p end end end
    local function ranksOnTable(s)
        local r = {}
        for _, p in ipairs(s.tab) do r[rank(p.a)] = true; if p.d then r[rank(p.d)] = true end end
        return r
    end
    local function moves(s)
        local out = {}
        if s.res then return out end
        local def = 3 - s.att
        if open(s) then
            local _, p = open(s)
            for _, c in ipairs(s.hands[def]) do if beats(s, c, p.a) then out[#out + 1] = { beat = c } end end
            out[#out + 1] = { take = true }
            return out
        end
        local unbeatenRoom = #s.hands[def] > 0 and #s.tab < 6
        if #s.tab == 0 then
            for _, c in ipairs(s.hands[s.att]) do out[#out + 1] = { add = c } end
        else
            if unbeatenRoom then
                local r = ranksOnTable(s)
                for _, c in ipairs(s.hands[s.att]) do if r[rank(c)] then out[#out + 1] = { add = c } end end
            end
            out[#out + 1] = { done = true }
        end
        return out
    end
    local function refill(s)
        for _, p in ipairs({ s.att, 3 - s.att }) do
            while #s.hands[p] < 6 and #s.deck > 0 do s.hands[p][#s.hands[p] + 1] = table.remove(s.deck) end
            sortHand(s, s.hands[p])
        end
    end
    local function endBout(s)
        refill(s)
        if #s.deck == 0 then
            local e1, e2 = #s.hands[1] == 0, #s.hands[2] == 0
            if e1 and e2 then s.res = 0 elseif e1 then s.res = 1 elseif e2 then s.res = 2 end
        end
        if not s.res and #s.hands[s.att] == 0 then s.att = 3 - s.att end
        s.turn = s.att
    end
    local function play(s, m)
        local n = copyS(s)
        local def = 3 - s.att
        local function remove(p, c) for i, x in ipairs(n.hands[p]) do if x == c then table.remove(n.hands[p], i) return end end end
        if m.add then
            remove(s.att, m.add)
            n.tab[#n.tab + 1] = { a = m.add }
            say(n, string.format("%s %s %s", who(s.att), #s.tab == 0 and "attacks with" or "adds", name(m.add)))
            n.turn = def
        elseif m.beat then
            remove(def, m.beat)
            local _, p = open(n)
            p.d = m.beat
            say(n, string.format("%s beat%s %s with %s", who(def), def == 1 and "" or "s", name(p.a), name(m.beat)))
            n.turn = s.att
            if #n.hands[def] == 0 or #n.tab >= 6 then -- nothing more can be added: bout over
                say(n, "All beaten — cards discarded")
                n.tab = {}
                n.att = def
                endBout(n)
            end
        elseif m.take then
            for _, p in ipairs(n.tab) do n.hands[def][#n.hands[def] + 1] = p.a; if p.d then n.hands[def][#n.hands[def] + 1] = p.d end end
            say(n, string.format("%s pick%s up %d card%s", who(def), def == 1 and "" or "s", #s.tab * 2 - (open(s) and 1 or 0), "s"))
            n.tab = {}
            endBout(n)
        elseif m.done then
            say(n, "Beaten — " .. (def == 1 and "you attack next" or "the computer attacks next"))
            n.tab = {}
            n.att = def
            endBout(n)
        end
        return n
    end
    local function over(s) return s.res end
    local function cost(s, c) return rank(c) + (suit(c) == s.trump and 12 or 0) end
    local function ai(s, level)
        local ms = moves(s)
        if #ms == 1 then return ms[1] end
        if level == 1 then
            local nt = {}
            for _, m in ipairs(ms) do if not m.take and not m.done then nt[#nt + 1] = m end end
            if #nt > 0 and math.random() < 0.85 then return nt[math.random(#nt)] end
            return ms[math.random(#ms)]
        end
        local late = #s.deck == 0
        local best, bv
        if open(s) then
            bv = math.huge
            for _, m in ipairs(ms) do if m.beat then
                local v = cost(s, m.beat)
                if v < bv then bv, best = v, m end
            end end
            -- keep the big trumps early in the game when only one or two cards are on the table
            if not best or (not late and bv >= 24 and #s.tab <= 2 and #s.deck > 8 and level == 3) then return { take = true } end
            return best
        end
        bv = math.huge
        for _, m in ipairs(ms) do if m.add then
            local v = cost(s, m.add)
            if #s.tab == 0 then
                -- lead with low non-trumps; pairs are good leads
                local same = 0
                for _, c in ipairs(s.hands[s.att]) do if rank(c) == rank(m.add) then same = same + 1 end end
                v = v - same * 0.8
            end
            if v < bv then bv, best = v, m end
        end end
        if #s.tab > 0 and best then
            -- throw in only cheap cards, or anything once the deck is gone
            if not late and cost(s, best.add) > (level == 3 and 11 or 12) then return { done = true } end
        end
        return best or { done = true }
    end
    local function geo(w, h)
        local cw = math.floor(math.min(w / 6.8, h / 5.6))
        return cw, math.floor(cw * 1.4)
    end
    local function handX(w, n, cw, i)
        local step = n > 1 and math.min(cw + 8, (w - 24 - cw) / (n - 1)) or 0
        return 12 + (i - 1) * step, step
    end
    D.run{
        app = "durak", title = "Durak", color = K.C.red, on_close = on_close, square = false, single_mode = true, version = 1,
        names = { "You", "Computer" }, ai = ai, max_plies = 3000,
        rules = "36 cards (6 to Ace). The bottom card of the deck sets the TRUMP suit and stays visible. Everyone holds 6 cards and refills to 6 after each bout (attacker first) while the deck lasts.\n\nThe attacker plays a card. The defender must beat it with a higher card of the same suit, or with any trump (a trump can only be beaten by a higher trump). Then the attacker may throw in more cards of a RANK already on the table — up to 6 attack cards, and never more than the defender holds.\n\nIf the defender beats everything (attacker taps Done) the cards are discarded and the defender attacks next. If the defender can't or won't beat a card, they Take everything on the table and the attacker attacks again.\n\nOnce the deck is empty, players who run out of cards are out. The last one left holding cards is the durak — the fool.\n\nTap a card to attack, add or beat. Take / Done are on the table.",
        new = function()
            local deck = {}
            for c = 1, 36 do deck[c] = c end
            D.shuffle(deck)
            local s = { hands = { {}, {} }, tab = {}, log = {} }
            s.trumpCard = deck[1]
            s.trump = suit(deck[1])
            for i = 1, 6 do s.hands[1][i] = table.remove(deck); s.hands[2][i] = table.remove(deck) end
            s.deck = deck
            sortHand(s, s.hands[1]); sortHand(s, s.hands[2])
            local low, att = 99, math.random(2)
            for p = 1, 2 do for _, c in ipairs(s.hands[p]) do if suit(c) == s.trump and rank(c) < low then low, att = rank(c), p end end end
            s.att, s.turn = att, att
            say(s, string.format("Trump: %s. %s", K.SUITS[s.trump], att == 1 and "You have the lowest trump — attack!" or "The computer attacks first."))
            return s
        end,
        moves = moves, play = play, over = over,
        status = function(s)
            local t = K.SUITS[s.trump] .. " trumps · deck " .. #s.deck
            if s.turn == 1 then t = t .. (open(s) and " · beat it or Take" or (#s.tab > 0 and " · add a card or Done" or " · attack")) end
            return t
        end,
        result_text = function(s, r)
            if r == 0 then return "Both out together — a draw" end
            return r == 1 and "You're out — the computer is the durak! ★" or "You're the durak (left holding cards)"
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cw, ch = geo(w, h)
            local fs = math.floor(cw * 0.22)
            K.fill(bb, x, y, w, h, K.C.felt)
            -- computer's hand
            local n2 = #s.hands[2]
            for i = 1, n2 do K.card(bb, x + 12 + (i - 1) * math.min(cw * 0.45, (w - 2 * cw) / math.max(n2, 1)), y + 10, cw * 0.75, ch * 0.75, 1, 1, false) end
            K.drawTextL(bb, n2 .. " cards" .. (s.att == 2 and " · attacking" or " · defending"), fs, x + 12, y + 16 + ch * 0.75, K.WHITE, true)
            -- deck and trump
            local dx = x + w - cw * 1.5
            if #s.deck > 0 then
                K.card(bb, dx - cw * 0.3, y + 10 + cw * 0.25, ch * 0.75, cw * 0.75, kr(s.trumpCard), suit(s.trumpCard), true)
                if #s.deck > 1 then K.card(bb, dx, y + 10, cw * 0.75, ch * 0.75, 1, 1, false) end
            end
            K.drawTextL(bb, string.format("deck %d  %s", #s.deck, K.SUITS[s.trump]), fs, dx - cw * 0.3, y + 16 + ch * 0.75, (s.trump == 2 or s.trump == 3) and K.C.lred or K.WHITE, true)
            -- table
            local ty = y + ch * 0.75 + fs * 2.5
            for i, p in ipairs(s.tab) do
                local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
                local tx = x + 20 + col * (cw * 1.5)
                local yy = ty + row * (ch * 1.25)
                local function card(c, ox, oy) K.card(bb, tx + ox, yy + oy, cw, ch, kr(c), suit(c), true) end
                card(p.a, 0, 0)
                if p.d then card(p.d, cw * 0.35, ch * 0.25) end
            end
            -- action buttons on the table
            local bx, bw, bh = x + w - cw * 2.2, cw * 2, fs * 2.2
            local by = ty + ch * 0.2
            local mine = s.turn == 1 and not s.res and not ctx.thinking()
            if mine and open(s) then
                K.rrect(bb, bx, by, bw, bh, K.C.yellow, 10); K.drawText(bb, "Take", fs * 1.1, bx, by, bw, bh, K.BLACK, true)
            elseif mine and #s.tab > 0 then
                K.rrect(bb, bx, by, bw, bh, K.C.yellow, 10); K.drawText(bb, "Done", fs * 1.1, bx, by, bw, bh, K.BLACK, true)
            end
            -- your hand (position needed for the log)
            local hy = y + h - ch - 10
            local label_y = hy - ch * 0.12 - fs * 1.3
            -- log: as many lines as fit between the table and the hand label, newest first
            local table_bottom = ty + ((#s.tab > 3) and 2.55 or (#s.tab > 0 and 1.3 or 0)) * ch
            local lh = fs * 1.2
            local nfit = math.max(0, math.min(#s.log, math.floor((label_y - table_bottom - 6) / lh)))
            local ly = label_y - 6 - nfit * lh
            for i = 1, nfit do
                K.drawTextL(bb, s.log[i], math.floor(fs * (i == 1 and 0.95 or 0.8)), x + 12, ly, i == 1 and K.WHITE or K.C.lgreen, i == 1)
                ly = ly + lh
            end
            local legal = {}
            if mine then for _, m in ipairs(moves(s)) do if m.add then legal[m.add] = true elseif m.beat then legal[m.beat] = true end end end
            for i, c in ipairs(s.hands[1]) do
                local hx = handX(w, #s.hands[1], cw, i)
                K.card(bb, x + hx, hy - (legal[c] and ch * 0.12 or 0), cw, ch, kr(c), suit(c), true, legal[c])
            end
            K.drawTextL(bb, s.att == 1 and "you attack" or "you defend", fs, x + 12, label_y, K.C.lyellow, true)
        end,
        tap = function(s, ui, tx, ty, w, h)
            if s.turn ~= 1 then return end
            local cw, ch = geo(w, h)
            local fs = math.floor(cw * 0.22)
            local tyy = ch * 0.75 + fs * 2.5
            local bx, bw, bh, by = w - cw * 2.2, cw * 2, fs * 2.2, tyy + ch * 0.2
            local ms = moves(s)
            if tx >= bx and tx <= bx + bw and ty >= by and ty <= by + bh then
                for _, m in ipairs(ms) do if m.take or m.done then return m end end
            end
            local hy = h - ch - 10
            if ty >= hy - ch * 0.15 then
                local n = #s.hands[1]
                for i = n, 1, -1 do
                    local hx = handX(w, n, cw, i)
                    if tx >= hx and tx < hx + cw then
                        local c = s.hands[1][i]
                        for _, m in ipairs(ms) do if m.add == c or m.beat == c then return m end end
                        return
                    end
                end
            end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_durak", is_doc_only = false }
