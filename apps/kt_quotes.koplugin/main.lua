-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(255, 224, 224, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(208, 32, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====
-- ===== Quotes: public-domain quotes (authors died before 1950), favourites saved =====
local TextBoxWidget = require("ui/widget/textboxwidget")

-- { quote, author }. All authors died before 1950.
local QUOTES = {
    { "All the world's a stage, and all the men and women merely players.", "William Shakespeare" },
    { "To be, or not to be, that is the question.", "William Shakespeare" },
    { "This above all: to thine own self be true.", "William Shakespeare" },
    { "Cowards die many times before their deaths; the valiant never taste of death but once.", "William Shakespeare" },
    { "The fault, dear Brutus, is not in our stars, but in ourselves.", "William Shakespeare" },
    { "Brevity is the soul of wit.", "William Shakespeare" },
    { "We are such stuff as dreams are made on, and our little life is rounded with a sleep.", "William Shakespeare" },
    { "The course of true love never did run smooth.", "William Shakespeare" },
    { "Sweet are the uses of adversity.", "William Shakespeare" },
    { "There is nothing either good or bad, but thinking makes it so.", "William Shakespeare" },
    { "Neither a borrower nor a lender be.", "William Shakespeare" },
    { "Our doubts are traitors, and make us lose the good we oft might win, by fearing to attempt.", "William Shakespeare" },
    { "The evil that men do lives after them; the good is oft interred with their bones.", "William Shakespeare" },
    { "Give every man thy ear, but few thy voice.", "William Shakespeare" },
    { "Some are born great, some achieve greatness, and some have greatness thrust upon 'em.", "William Shakespeare" },
    { "Ripeness is all.", "William Shakespeare" },
    { "Better three hours too soon than a minute too late.", "William Shakespeare" },
    { "Early to bed and early to rise makes a man healthy, wealthy, and wise.", "Benjamin Franklin" },
    { "Well done is better than well said.", "Benjamin Franklin" },
    { "A penny saved is a penny earned.", "Benjamin Franklin" },
    { "Three may keep a secret, if two of them are dead.", "Benjamin Franklin" },
    { "In this world nothing can be said to be certain, except death and taxes.", "Benjamin Franklin" },
    { "I have sworn upon the altar of God eternal hostility against every form of tyranny over the mind of man.", "Thomas Jefferson" },
    { "With malice toward none, with charity for all, with firmness in the right, as God gives us to see the right, let us strive on to finish the work we are in.", "Abraham Lincoln" },
    { "A house divided against itself cannot stand.", "Abraham Lincoln" },
    { "Government of the people, by the people, for the people, shall not perish from the earth.", "Abraham Lincoln" },
    { "Give me liberty, or give me death!", "Patrick Henry" },
    { "These are the times that try men's souls.", "Thomas Paine" },
    { "If there is no struggle, there is no progress.", "Frederick Douglass" },
    { "Power concedes nothing without a demand. It never did and it never will.", "Frederick Douglass" },
    { "While there is a lower class, I am in it. While there is a criminal element, I am of it. While there is a soul in prison, I am not free.", "Eugene V. Debs" },
    { "Genius is one percent inspiration and ninety-nine percent perspiration.", "Thomas A. Edison" },
    { "The report of my death was an exaggeration.", "Mark Twain" },
    { "The difference between the almost right word and the right word is really a large matter. It's the difference between the lightning bug and the lightning.", "Mark Twain" },
    { "Truth is stranger than Fiction, but it is because Fiction is obliged to stick to possibilities; Truth isn't.", "Mark Twain" },
    { "Courage is resistance to fear, mastery of fear, not absence of fear.", "Mark Twain" },
    { "Whenever you find that you are on the side of the majority, it is time to pause and reflect.", "Mark Twain" },
    { "Let us be thankful for the fools. But for them the rest of us could not succeed.", "Mark Twain" },
    { "Put all your eggs in one basket, and then watch that basket.", "Mark Twain" },
    { "The human race has one really effective weapon, and that is laughter.", "Mark Twain" },
    { "Hitch your wagon to a star.", "Ralph Waldo Emerson" },
    { "Nothing great was ever achieved without enthusiasm.", "Ralph Waldo Emerson" },
    { "Whoso would be a man must be a nonconformist.", "Ralph Waldo Emerson" },
    { "Insist on yourself; never imitate.", "Ralph Waldo Emerson" },
    { "A foolish consistency is the hobgoblin of little minds.", "Ralph Waldo Emerson" },
    { "Shallow men believe in luck... Strong men believe in cause and effect.", "Ralph Waldo Emerson" },
    { "I went to the woods because I wished to live deliberately, to front only the essential facts of life, and see if I could not learn what it had to teach.", "Henry David Thoreau" },
    { "Our life is frittered away by detail. Simplify, simplify.", "Henry David Thoreau" },
    { "The mass of men lead lives of quiet desperation.", "Henry David Thoreau" },
    { "If a man does not keep pace with his companions, perhaps it is because he hears a different drummer.", "Henry David Thoreau" },
    { "I have never found the companion that was so companionable as solitude.", "Henry David Thoreau" },
    { "If one advances confidently in the direction of his dreams, and endeavors to live the life which he has imagined, he will meet with a success unexpected in common hours.", "Henry David Thoreau" },
    { "Beware of all enterprises that require new clothes.", "Henry David Thoreau" },
    { "I am large, I contain multitudes.", "Walt Whitman" },
    { "Hope is the thing with feathers that perches in the soul.", "Emily Dickinson" },
    { "Tell all the truth but tell it slant.", "Emily Dickinson" },
    { "I'm Nobody! Who are you?", "Emily Dickinson" },
    { "All that we see or seem is but a dream within a dream.", "Edgar Allan Poe" },
    { "Quoth the Raven, 'Nevermore.'", "Edgar Allan Poe" },
    { "To live is the rarest thing in the world. Most people exist, that is all.", "Oscar Wilde" },
    { "Experience is the name everyone gives to their mistakes.", "Oscar Wilde" },
    { "I can resist everything except temptation.", "Oscar Wilde" },
    { "We are all in the gutter, but some of us are looking at the stars.", "Oscar Wilde" },
    { "The truth is rarely pure and never simple.", "Oscar Wilde" },
    { "It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness...", "Charles Dickens" },
    { "Reflect upon your present blessings, of which every man has many, not on your past misfortunes, of which all men have some.", "Charles Dickens" },
    { "Please, sir, I want some more.", "Charles Dickens" },
    { "It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.", "Jane Austen" },
    { "I declare after all there is no enjoyment like reading!", "Jane Austen" },
    { "Begin at the beginning, and go on till you come to the end: then stop.", "Lewis Carroll" },
    { "Who in the world am I? Ah, that's the great puzzle!", "Lewis Carroll" },
    { "It's no use going back to yesterday, because I was a different person then.", "Lewis Carroll" },
    { "The world is so full of a number of things, I'm sure we should all be as happy as kings.", "Robert Louis Stevenson" },
    { "If you can keep your head when all about you are losing theirs and blaming it on you.", "Rudyard Kipling" },
    { "The female of the species is more deadly than the male.", "Rudyard Kipling" },
    { "When you have eliminated the impossible, whatever remains, however improbable, must be the truth.", "Arthur Conan Doyle" },
    { "Fairy tales are more than true: not because they tell us that dragons exist, but because they tell us that dragons can be beaten.", "G. K. Chesterton" },
    { "The best lack all conviction, while the worst are full of passionate intensity.", "W. B. Yeats" },
    { "Tread softly because you tread on my dreams.", "W. B. Yeats" },
    { "A thing of beauty is a joy for ever.", "John Keats" },
    { "Beauty is truth, truth beauty.", "John Keats" },
    { "If Winter comes, can Spring be far behind?", "Percy Bysshe Shelley" },
    { "Poets are the unacknowledged legislators of the world.", "Percy Bysshe Shelley" },
    { "She walks in beauty, like the night of cloudless climes and starry skies.", "Lord Byron" },
    { "To see a World in a Grain of Sand, and a Heaven in a Wild Flower.", "William Blake" },
    { "The road of excess leads to the palace of wisdom.", "William Blake" },
    { "The best-laid schemes o' mice an' men gang aft agley.", "Robert Burns" },
    { "Bliss was it in that dawn to be alive, but to be young was very heaven!", "William Wordsworth" },
    { "The Child is father of the Man.", "William Wordsworth" },
    { "I wandered lonely as a cloud.", "William Wordsworth" },
    { "'Tis better to have loved and lost than never to have loved at all.", "Alfred, Lord Tennyson" },
    { "Theirs not to reason why, theirs but to do and die.", "Alfred, Lord Tennyson" },
    { "Ah, but a man's reach should exceed his grasp, or what's a heaven for?", "Robert Browning" },
    { "God's in his heaven, all's right with the world!", "Robert Browning" },
    { "Hope springs eternal in the human breast.", "Alexander Pope" },
    { "To err is human, to forgive divine.", "Alexander Pope" },
    { "A little learning is a dangerous thing.", "Alexander Pope" },
    { "Full many a flower is born to blush unseen, and waste its sweetness on the desert air.", "Thomas Gray" },
    { "When a man is tired of London, he is tired of life.", "Samuel Johnson" },
    { "Man is born free, and everywhere he is in chains.", "Jean-Jacques Rousseau" },
    { "Against stupidity the gods themselves contend in vain.", "Friedrich Schiller" },
    { "Where they burn books, they will also, in the end, burn people.", "Heinrich Heine" },
    { "I think, therefore I am.", "Rene Descartes" },
    { "Not to laugh, not to lament, not to hate, but to understand.", "Baruch Spinoza" },
    { "The owl of Minerva spreads its wings only with the falling of the dusk.", "Georg Wilhelm Friedrich Hegel" },
    { "Knowing is not enough; we must apply. Willing is not enough; we must do.", "Johann Wolfgang von Goethe" },
    { "Dare to know! Have courage to use your own understanding.", "Immanuel Kant" },
    { "Two things fill the mind with ever new and increasing admiration and awe... the starry heavens above me and the moral law within me.", "Immanuel Kant" },
    { "Work keeps at bay three great evils: boredom, vice, and need.", "Voltaire" },
    { "The best is the enemy of the good.", "Voltaire" },
    { "Doubt is not a pleasant condition, but certainty is absurd.", "Voltaire" },
    { "The heart has its reasons which reason knows nothing of.", "Blaise Pascal" },
    { "Man is only a reed, the weakest in nature, but he is a thinking reed.", "Blaise Pascal" },
    { "All of humanity's problems stem from man's inability to sit quietly in a room alone.", "Blaise Pascal" },
    { "We suffer more often in imagination than in reality.", "Seneca" },
    { "It is not that we have a short time to live, but that we waste a lot of it.", "Seneca" },
    { "While we are postponing, life speeds by.", "Seneca" },
    { "Difficulties strengthen the mind, as labor does the body.", "Seneca" },
    { "The impediment to action advances action. What stands in the way becomes the way.", "Marcus Aurelius" },
    { "Waste no more time arguing about what a good man should be. Be one.", "Marcus Aurelius" },
    { "Very little is needed to make a happy life; it is all within yourself, in your way of thinking.", "Marcus Aurelius" },
    { "Men are disturbed not by things, but by the view which they take of things.", "Epictetus" },
    { "A journey of a thousand miles begins with a single step.", "Lao Tzu" },
    { "Those who know do not speak. Those who speak do not know.", "Lao Tzu" },
    { "To know what you know and what you do not know, that is true knowledge.", "Confucius" },
    { "All warfare is based on deception.", "Sun Tzu" },
    { "No man ever steps in the same river twice.", "Heraclitus" },
    { "The unexamined life is not worth living.", "Socrates, in Plato's Apology" },
    { "Death is nothing to us, since when we are, death has not come; and when death has come, we are not.", "Epicurus" },
    { "They can because they think they can.", "Virgil" },
    { "Seize the day, putting as little trust as possible in the future.", "Horace" },
    { "Abandon all hope, ye who enter here.", "Dante Alighieri" },
    { "In the land of the blind, the one-eyed man is king.", "Desiderius Erasmus" },
    { "No man is an island, entire of itself; every man is a piece of the continent, a part of the main.", "John Donne" },
    { "They also serve who only stand and wait.", "John Milton" },
    { "Better to reign in Hell, than serve in Heaven.", "John Milton" },
    { "Drink to me only with thine eyes, and I will pledge with mine.", "Ben Jonson" },
    { "Knowledge is power.", "Francis Bacon" },
    { "Reading maketh a full man, conference a ready man, and writing an exact man.", "Francis Bacon" },
    { "The life of man, solitary, poor, nasty, brutish, and short.", "Thomas Hobbes" },
    { "Freedom, Sancho, is one of the most precious gifts Heaven has bestowed on man.", "Miguel de Cervantes" },
    { "Lives of great men all remind us we can make our lives sublime.", "Henry Wadsworth Longfellow" },
    { "Call me Ishmael.", "Herman Melville" },
    { "The strongest man in the world is he who stands most alone.", "Henrik Ibsen" },
    { "A book must be the axe for the frozen sea within us.", "Franz Kafka" },
    { "Be patient toward all that is unsolved in your heart and try to love the questions themselves.", "Rainer Maria Rilke" },
    { "The real voyage of discovery consists not in seeking new landscapes, but in having new eyes.", "Marcel Proust" },
    { "Blessed is he who has found his work; let him ask no other blessedness.", "Thomas Carlyle" },
    { "Over himself, over his own body and mind, the individual is sovereign.", "John Stuart Mill" },
    { "Power tends to corrupt, and absolute power corrupts absolutely.", "Lord Acton" },
    { "There is no wealth but life.", "John Ruskin" },
    { "Man's mind, once stretched by a new idea, never regains its original dimensions.", "Oliver Wendell Holmes Sr." },
    { "Be regular and orderly in your life, so that you may be violent and original in your work.", "Gustave Flaubert" },
    { "It is never too late to be what you might have been.", "George Eliot" },
    { "To love another person is to see the face of God.", "Victor Hugo" },
}

-- paint blocks stacked and centred inside (x, y, w, h); parts = { {text=, px=, gap=}, ... }
local function stackText(bb, x, y, w, h, parts)
    local boxes, total = {}, 0
    for i, p in ipairs(parts) do
        local tb = TextBoxWidget:new{
            text = p.text, face = Font:getFace("cfont", K.fs(p.px)),
            width = w - 40, alignment = "center",
        }
        local gap = i > 1 and (p.gap or 0) or 0
        boxes[i] = { tb = tb, gap = gap, sz = tb:getSize() }
        total = total + gap + boxes[i].sz.h
    end
    local cy = y + math.floor((h - total) / 2)
    for _, b in ipairs(boxes) do
        cy = cy + b.gap
        b.tb:paintTo(bb, x + math.floor((w - b.sz.w) / 2), cy)
        cy = cy + b.sz.h
        b.tb:free()
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quotes = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("quotes")
    local favs = st and st:readSetting("favs") or {}
    if type(favs) ~= "table" then favs = {} end
    local idx = st and tonumber(st:readSetting("idx")) or 1
    if not idx or idx < 1 or idx > #QUOTES then idx = 1 end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("favs", favs)
            st:saveSetting("idx", idx)
            st:flush()
        end)
    end

    local L = K.layout(2)
    local BW, BH = L.W - 2 * L.side, L.board
    local status = K.status(L.W, L.status, 34)
    local root, favBtn

    local function cur() return QUOTES[idx][1] end

    local function redraw()
        local saved = favs[cur()]
        status.set(string.format("Quote %d of %d%s", idx, #QUOTES, saved and "   -   saved as favourite" or ""))
        K.setBtn(favBtn, saved and "Unfavourite" or "Favourite", saved)
        root:refresh()
    end

    local function go(i)
        idx = i
        save()
        redraw()
    end

    local function step(d)
        go((idx - 1 + d) % #QUOTES + 1)
    end

    local function randomQuote()
        local n = #QUOTES
        if n <= 1 then return end
        local r = math.random(n - 1)
        if r >= idx then r = r + 1 end
        go(r)
    end

    local function toggleFav()
        local q = cur()
        favs[q] = (not favs[q]) and true or nil
        save()
        redraw()
    end

    local function paint(_, bb, x, y)
        local q, a = QUOTES[idx][1], QUOTES[idx][2]
        local len = #q
        local px = len > 220 and 38 or (len > 140 and 46 or 54)
        stackText(bb, x, y, BW, BH, {
            { text = '"' .. q .. '"', px = px },
            { text = "- " .. a, px = 36, gap = 44 },
        })
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row1 = K.row({
        { text = "< Prev", callback = function() step(-1) end },
        { text = "Random", callback = randomQuote },
        { text = "Next >", callback = function() step(1) end },
    }, BW, L.btn, L.gap, 34)
    local row2 = K.row({
        { text = "Favourite", callback = toggleFav },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 34)
    favBtn = row2.buttons[1]

    root = K.root(L, {
        title = "Quotes", status = status,
        board = K.board(BW, BH, paint),
        rows = { indent(row1), indent(row2) }, on_close = on_close,
        on_swipe = function(dir)
            if dir == "west" then step(1) elseif dir == "east" then step(-1) end
        end,
    })
    UIManager:show(root)
    redraw()
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_quotes", is_doc_only = false }
