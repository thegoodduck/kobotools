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
            background = Blitbuffer.ColorRGB32(255, 235, 208, 0xFF),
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
        background = Blitbuffer.ColorRGB32(224, 112, 0, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Word of the Day =====
local TextBoxWidget = require("ui/widget/textboxwidget")
-- word|part of speech|definition|example sentence
local WORDS_TXT = [==[
abstruse|adjective|difficult to understand; obscure|His abstruse argument lost even the professors in the room.
acerbic|adjective|sharp or biting in tone or manner|Her acerbic wit made her feared at dinner parties.
adumbrate|verb|to outline or foreshadow something vaguely|The early chapters adumbrate the novel's central conflict.
aesthete|noun|a person who appreciates and cultivates beauty|The aesthete spent weekends haunting galleries and auctions.
ambivalent|adjective|having mixed or contradictory feelings about something|She felt deeply ambivalent about moving abroad.
anodyne|adjective|not likely to offend; bland, or (as a noun) a painkiller|The speech was so anodyne that nobody remembered it by evening.
apocryphal|adjective|of doubtful authenticity; widely told but probably untrue|The story about the general's horse is probably apocryphal.
arcane|adjective|understood by very few; mysterious|He spent hours on arcane questions of medieval grammar.
assuage|verb|to make an unpleasant feeling less intense|A cup of tea did little to assuage his anxiety.
attenuate|verb|to weaken or reduce the force, value or amount of something|Years of rain had attenuated the bridge's supports.
audacious|adjective|willing to take bold risks; daring|It was an audacious plan to cross the desert on foot.
avarice|noun|extreme greed for wealth or possessions|His avarice ruined the partnership within a year.
belie|verb|to contradict, or give a false impression of|Her calm manner belied the turmoil within.
bellicose|adjective|eager to fight; warlike|The bellicose rhetoric alarmed the neighbouring states.
blandishment|noun|a flattering statement used to coax or persuade someone|He resisted the salesman's blandishments.
bombastic|adjective|high-sounding but empty; pompous|The mayor's bombastic speech promised everything and said nothing.
cacophony|noun|a harsh, discordant mixture of sounds|The market was a cacophony of bells, shouts and engines.
cajole|verb|to persuade someone gently or with flattery|She cajoled her brother into helping with the move.
callow|adjective|inexperienced and immature|The callow junior analyst repeated the same mistake twice.
capricious|adjective|given to sudden changes of mood or behaviour|The capricious weather spoiled every picnic that summer.
castigate|verb|to reprimand someone severely|The editor castigated the reporter for careless errors.
caustic|adjective|bitingly critical or sarcastic; also corrosive|Her caustic review ended the actor's career.
chicanery|noun|trickery or deception used to achieve a goal|Legal chicanery delayed the verdict for years.
circumspect|adjective|cautious and careful, avoiding risk|Be circumspect when discussing money with strangers.
clandestine|adjective|kept secret, especially for illicit purposes|They held clandestine meetings in the back room of the bakery.
cogent|adjective|clear, logical and convincing|She made a cogent case for reforming the timetable.
complaisant|adjective|willing to please others and comply with their wishes|The complaisant assistant agreed to every request.
conflate|verb|to combine two distinct things into one|Do not conflate correlation with causation.
contumacious|adjective|stubbornly disobedient or rebellious|The contumacious witness refused to answer the court.
copious|adjective|abundant; plentiful|She took copious notes throughout the lecture.
corroborate|verb|to confirm or support a claim with evidence|Two witnesses corroborated his alibi.
credulous|adjective|too ready to believe things|Credulous readers accepted every claim in the tabloid.
cynosure|noun|a person or thing that is the centre of attention|The new painting became the cynosure of the exhibition.
dearth|noun|a scarcity or lack of something|There is a dearth of qualified nurses in rural areas.
debacle|noun|a sudden, complete failure; a fiasco|The product launch was a total debacle.
decorous|adjective|in keeping with good taste and propriety|The guests behaved in a decorous manner at the funeral.
deleterious|adjective|causing harm or damage|Smoking has deleterious effects on the lungs.
demagogue|noun|a leader who wins support by appealing to popular prejudice|The demagogue promised simple answers to complex problems.
diatribe|noun|a forceful, bitter verbal attack|He delivered a long diatribe against bureaucracy.
didactic|adjective|intended to teach, often in a preachy way|The novel was too didactic for my taste.
dilettante|noun|a person who dabbles in an art or subject without serious commitment|He was a dilettante who never finished anything he started.
disabuse|verb|to free someone from a mistaken belief|I had to disabuse him of the idea that the job was easy.
discursive|adjective|wandering from topic to topic without focus|Her discursive essay drifted far from the original question.
disingenuous|adjective|not candid; pretending to be ignorant or innocent|It was disingenuous of him to claim he had never heard of the scandal.
dissemble|verb|to conceal one's true motives or feelings|She learned to dissemble whenever her boss was in a bad mood.
ebullient|adjective|cheerful, confident and full of energy|The ebullient host greeted every guest with a hug.
eclectic|adjective|drawing on a broad and varied range of sources|Her record collection is wonderfully eclectic.
effervescent|adjective|lively and vivacious; also bubbling|Her effervescent personality filled the whole room.
egregious|adjective|outstandingly bad; shocking|It was an egregious error in the official report.
enervate|verb|to cause someone to feel drained of energy|The summer heat enervated everyone in the office.
ephemeral|adjective|lasting only a very short time|Fashions are ephemeral, while classics endure.
equivocal|adjective|open to more than one interpretation; ambiguous|His equivocal answer left everyone guessing.
erudite|adjective|having deep knowledge gained from study|The erudite professor could quote from any century.
esoteric|adjective|understood only by a small group with special knowledge|The jargon was esoteric to most of the readers.
exacerbate|verb|to make a problem or bad situation worse|Cutting the budget will only exacerbate the shortage.
facetious|adjective|treating serious matters with inappropriate humour|His facetious remark ruined the solemn moment.
fastidious|adjective|very attentive to detail; hard to please|She was fastidious about how the books were arranged.
fatuous|adjective|silly and pointless|His fatuous grin irritated everyone at the meeting.
fecund|adjective|producing abundant offspring, plants or ideas; fertile|The fecund imagination of the novelist produced dozens of plots.
fulsome|adjective|excessively and insincerely complimentary|The fulsome praise embarrassed the young architect.
garrulous|adjective|excessively talkative|The garrulous taxi driver told us his whole life story.
gregarious|adjective|fond of company; sociable|The gregarious cat greets every visitor at the door.
guile|noun|sly or cunning intelligence|He used guile rather than strength to win the game.
hackneyed|adjective|lacking freshness through overuse; trite|The film's plot was hackneyed and entirely predictable.
halcyon|adjective|calm, happy and carefree; idyllic|We remember the halcyon summers of our childhood.
hegemony|noun|dominance of one group or state over others|The empire sought hegemony over the entire region.
heterodox|adjective|not conforming to accepted opinion|Her heterodox theory was dismissed by the committee.
hubris|noun|excessive pride or self-confidence that invites downfall|Hubris led the general to ignore every warning.
iconoclast|noun|a person who attacks cherished beliefs or institutions|The architect was an iconoclast who rejected tradition.
idiosyncratic|adjective|peculiar to an individual; eccentric|His idiosyncratic spelling has become part of his charm.
imbroglio|noun|a complicated and embarrassing situation|The contract dispute became a legal imbroglio.
immutable|adjective|unchangeable|Some laws of physics are considered immutable.
impecunious|adjective|having little or no money|The impecunious poet lived in a tiny attic.
imperturbable|adjective|not easily upset or agitated|The imperturbable pilot landed the plane in a storm.
indefatigable|adjective|tireless in effort or persistence|The indefatigable volunteer organised every fundraiser.
ineffable|adjective|too great or extreme to be expressed in words|The view from the summit was ineffable.
inimical|adjective|tending to obstruct or harm; hostile|Excessive bureaucracy is inimical to creativity.
insipid|adjective|lacking flavour, force or interest|The insipid soup needed salt and pepper.
intransigent|adjective|refusing to compromise or change one's views|The union remained intransigent throughout the talks.
inveterate|adjective|settled in a habit or practice; confirmed|He is an inveterate traveller who has visited ninety countries.
laconic|adjective|using very few words|His laconic reply was simply "No."
lassitude|noun|a lack of energy or enthusiasm|A feeling of lassitude crept over him after the long flight.
loquacious|adjective|very talkative|The loquacious guide filled every silence with facts.
lugubrious|adjective|excessively mournful or gloomy|His lugubrious expression discouraged any cheer.
magnanimous|adjective|generous and forgiving, especially towards a rival|She was magnanimous in defeat, congratulating the winner.
malevolent|adjective|wishing harm on others|A malevolent glint appeared in the villain's eyes.
maudlin|adjective|foolishly and tearfully sentimental|After the third glass he became maudlin about his youth.
mendacious|adjective|not telling the truth; lying|The mendacious advertisement was withdrawn after complaints.
mercurial|adjective|subject to sudden and unpredictable changes of mood|The mercurial coach changed tactics every half hour.
meticulous|adjective|showing great attention to detail|She kept meticulous records of every single expense.
misanthrope|noun|a person who dislikes humanity in general|The old hermit was a lifelong misanthrope.
mollify|verb|to soothe or calm someone's anger|A sincere apology did much to mollify the customer.
morose|adjective|sullen, gloomy and bad-tempered|He grew morose after the team lost again.
munificent|adjective|very generous|The munificent donor funded the entire new library.
nefarious|adjective|wicked or criminal|The nefarious plot was foiled by a determined detective.
neophyte|noun|a beginner or newcomer to a subject or activity|As a neophyte sailor, he was seasick for days.
nonchalant|adjective|casually calm and unconcerned|She gave a nonchalant shrug and kept walking.
obdurate|adjective|stubbornly refusing to change one's mind|The obdurate councillor ignored every petition.
obfuscate|verb|to make something unclear or confusing on purpose|The report was designed to obfuscate the true costs.
obsequious|adjective|excessively eager to please or obey|The obsequious waiter bowed at every table.
obstreperous|adjective|noisy and difficult to control|The obstreperous crowd refused to leave the stadium.
occlude|verb|to block or obstruct a passage or view|Fog occluded the view of the harbour.
oracular|adjective|sounding wise or prophetic, often deliberately vague|His oracular pronouncements sounded profound but meant little.
ostentatious|adjective|showy in a way designed to impress|The ostentatious mansion had gold taps in every bathroom.
parsimonious|adjective|extremely unwilling to spend money|The parsimonious landlord never fixed the broken heating.
pedantic|adjective|excessively concerned with minor rules or details|Please don't be so pedantic about the wording.
pellucid|adjective|transparently clear; easy to understand|The lake was pellucid in the early morning light.
penurious|adjective|extremely poor; stingy|The penurious student lived on rice and lentils.
perfidious|adjective|deceitful and disloyal|The perfidious ally broke the treaty within a week.
perfunctory|adjective|done with minimal effort or interest|He gave the form a perfunctory glance.
pernicious|adjective|harmful, often in a gradual or subtle way|The pernicious rumour spread through the whole village.
pertinacious|adjective|persistent in holding to an opinion or course of action|Her pertinacious questioning finally uncovered the error.
philistine|noun|a person indifferent or hostile to culture and the arts|The critic called the mayor a philistine for cutting the arts budget.
phlegmatic|adjective|calm and not easily excited|The phlegmatic farmer took the flood in his stride.
pithy|adjective|concise and full of meaning|She gave a pithy summary of the entire meeting.
placate|verb|to make someone less angry|He tried to placate the furious neighbours with a cake.
platitude|noun|a trite, unoriginal remark|The speech was full of platitudes about hard work.
plethora|noun|an excess; a large amount of something|There is a plethora of options on the menu.
polemic|noun|a strong written attack on an opinion or doctrine|His book is a polemic against consumer culture.
pragmatic|adjective|dealing with things sensibly and realistically|We need a pragmatic solution, not an ideal one.
precipitate|adjective|done too hastily and without due thought|The precipitate decision left no time for consultation.
prevaricate|verb|to speak evasively, avoiding the truth|Stop prevaricating and answer the question.
propitious|adjective|giving a favourable chance; auspicious|The moment seemed propitious for launching the product.
prosaic|adjective|dull, ordinary and unimaginative|The prosaic office was a far cry from the poet's dreams.
puerile|adjective|childishly silly|His puerile jokes earned groans from the audience.
querulous|adjective|complaining in a whining manner|The querulous old man sent back his tea twice.
quiescent|adjective|quiet, inactive or temporarily dormant|The volcano had been quiescent for centuries.
recalcitrant|adjective|obstinately resisting authority or control|The recalcitrant teenager refused to clean his room.
recondite|adjective|little known and hard to understand|The recondite treatise was read by only a handful of scholars.
redoubtable|adjective|formidable and to be respected or feared|The redoubtable chess champion never lost at home.
remonstrate|verb|to protest or argue against something|She remonstrated with the referee over the decision.
reprobate|noun|an unprincipled person, especially one who lacks morals|The reprobate gambled away the family fortune.
rhetoric|noun|language designed to persuade, often with little substance|Politicians often rely on rhetoric rather than facts.
sagacious|adjective|having sound judgement and wisdom|The sagacious old judge rarely made a mistake.
salubrious|adjective|health-giving; pleasant and wholesome|The salubrious mountain air restored his strength.
sanguine|adjective|cheerfully optimistic, especially in difficult circumstances|She remained sanguine about the project's chances.
sardonic|adjective|grimly mocking or cynical|He gave a sardonic smile at the empty promises.
scintillating|adjective|sparkling; brilliantly lively or clever|The scintillating conversation lasted until dawn.
sedulous|adjective|diligent and persevering|A sedulous researcher, she checked every source twice.
sybaritic|adjective|devoted to luxury and sensual pleasure|They spent a sybaritic week at the spa.
tacit|adjective|understood without being stated outright|There was a tacit agreement never to mention the accident.
taciturn|adjective|reserved and saying little|The taciturn farmer barely spoke during the whole meal.
tenacious|adjective|holding firmly to something; persistent|The tenacious climber refused to give up.
tendentious|adjective|biased and designed to promote a particular view|The article was tendentious and ignored every other side.
tenuous|adjective|weak, slight or flimsy|The link between the two events was tenuous at best.
terse|adjective|brief, sparing in words and sometimes abrupt|His terse reply ended the discussion.
trenchant|adjective|incisive and forceful in expression|The critic's trenchant analysis exposed every flaw in the plan.
truculent|adjective|defiant and eager to fight|The truculent crowd shouted down the speaker.
ubiquitous|adjective|present or found everywhere|Smartphones have become ubiquitous in cities.
umbrage|noun|offence or resentment|She took umbrage at the suggestion that she was lazy.
unctuous|adjective|excessively flattering and smooth in manner|The unctuous salesman oiled his way through the whole meeting.
vacillate|verb|to waver between different opinions or courses of action|She vacillated between staying and leaving for months.
venal|adjective|willing to accept bribes; corrupt|The venal official sold permits to the highest bidder.
veracious|adjective|truthful|A veracious witness is a court's greatest asset.
vicarious|adjective|experienced through another person's actions or feelings|He got a vicarious thrill from watching the climbers.
vituperative|adjective|bitterly and cruelly abusive|The vituperative letter insulted every member of the board.
volatile|adjective|liable to change suddenly; explosive|The volatile market swung wildly all week.
winsome|adjective|attractive and charming in a delightful way|The winsome child won over the whole class.
wistful|adjective|sadly yearning for something lost or unattainable|She gave a wistful glance at the empty playground.
zealot|noun|a person who is fanatically devoted to a cause|The zealot would accept no compromise on any point.
abjure|verb|to renounce a belief or claim formally|He abjured all his former allegiances.
abrogate|verb|to repeal or cancel a law or agreement|The new government abrogated the treaty.
acquiesce|verb|to accept something reluctantly without protest|After long debate, the board acquiesced to the plan.
adulation|noun|excessive admiration or praise|The pop star basked in the adulation of her fans.
aplomb|noun|self-assured poise in difficult situations|She handled the press conference with remarkable aplomb.
approbation|noun|approval or praise|The new policy won general approbation from the public.
articulate|adjective|able to express ideas clearly and effectively|She is an articulate advocate for children.
auspicious|adjective|conducive to success; favourable|It was an auspicious start to the new season.
bucolic|adjective|relating to the pleasant aspects of rural life|We spent a bucolic afternoon on the farm.
cadence|noun|a rhythmic flow of sound or speech|The cadence of the poem was almost hypnotic.
canard|noun|an unfounded rumour or false story|The report was a canard, and the paper later retracted it.
choleric|adjective|easily angered; irritable|The choleric manager shouted at anyone who was late.
commiserate|verb|to express sympathy for someone in misfortune|Friends came round to commiserate with her.
contrite|adjective|feeling or showing sincere remorse|He wrote a contrite letter to his neighbours.
deference|noun|humble respect and submission to another's judgement|She showed deference to her elders.
denouement|noun|the final part of a story, where the threads are resolved|The denouement came in the very last chapter.
diffident|adjective|modest and lacking self-confidence|The diffident student rarely spoke up in class.
dogmatic|adjective|asserting opinions as if beyond question|Her dogmatic tone left no room for debate.
ennui|noun|listlessness and dissatisfaction from a lack of interest|Ennui set in during the long, rainy weeks.
entreat|verb|to ask someone earnestly or urgently|I entreat you to reconsider your decision.
epitome|noun|a perfect example of a quality or type|She is the epitome of grace under pressure.
expedient|adjective|convenient and practical, though not necessarily right|Lying seemed expedient at the time.
fallacious|adjective|based on a mistaken belief; deceptive|The argument was fallacious from the very start.
farrago|noun|a confused mixture of things|The lecture was a farrago of unrelated anecdotes.
feckless|adjective|irresponsible and lacking initiative|The feckless landlord ignored every repair request.
flippant|adjective|not showing proper seriousness or respect|Don't be flippant about his illness.
furtive|adjective|secretive, trying to avoid notice|He cast a furtive glance over his shoulder.
garish|adjective|obtrusively bright or showy|The garish wallpaper clashed with everything in the room.
gauche|adjective|lacking social polish; awkward|His gauche remark made the whole room go silent.
grandiloquent|adjective|pompous or extravagant in language|His grandiloquent toast went on for ten minutes.
harangue|noun|a lengthy, aggressive speech or lecture|The coach delivered a harangue at half-time.
hapless|adjective|unlucky and unfortunate|The hapless tourist missed every single train.
impetuous|adjective|acting quickly and rashly without thought|His impetuous decision cost him his entire savings.
impudent|adjective|rudely disrespectful|The impudent child talked back to the teacher.
incorrigible|adjective|incapable of being corrected or reformed|The incorrigible prankster struck again on Monday.
ingenuous|adjective|innocent and unsuspecting; trusting|Her ingenuous smile disarmed the interrogators.
insouciant|adjective|casually carefree and unconcerned|He was insouciant about the looming deadline.
intrepid|adjective|fearless and adventurous|The intrepid explorer crossed the glacier alone.
invective|noun|insulting, abusive language|The debate quickly descended into invective.
jejune|adjective|naive and simplistic; dull|The essay's jejune conclusions disappointed the reviewers.
jocular|adjective|fond of joking; playful|The jocular host kept everyone laughing all evening.
kowtow|verb|to behave with exaggerated submission towards someone|He refused to kowtow to the powerful committee.
languid|adjective|displaying a lack of energy or interest|She lay languid in the hammock all afternoon.
laudable|adjective|deserving praise and admiration|Her laudable effort raised thousands for charity.
legerdemain|noun|skilful use of the hands; sleight of hand|The magician's legerdemain fooled the entire audience.
lethargic|adjective|sluggish and lacking energy|The heat made everyone lethargic by mid-afternoon.
lionise|verb|to treat someone as a celebrity|The town lionised the returning Olympic champion.
loath|adjective|reluctant or unwilling|I am loath to disturb you, but it is urgent.
maelstrom|noun|a powerful, confused and turbulent situation|She was caught in a maelstrom of emotions.
mellifluous|adjective|sweet and smooth in sound|Her mellifluous voice filled the entire hall.
mendicant|noun|a person who lives by begging|The mendicant sat quietly on the cathedral steps.
mettle|noun|courage and determination when tested|The new recruits showed their mettle under fire.
minatory|adjective|threatening or menacing|The judge's minatory tone silenced the courtroom.
mordant|adjective|sharply critical and ironic|Her mordant wit cut through all the pretension.
nebulous|adjective|vague, unclear or ill-defined|The plan remained nebulous until the final meeting.
nemesis|noun|an unbeatable rival or the agent of someone's downfall|The detective's nemesis was a brilliant forger.
nostrum|noun|a remedy, especially one of doubtful value|The salesman peddled a nostrum that promised to cure everything.
oblique|adjective|indirect; not straightforward|He made an oblique reference to the scandal.
onerous|adjective|involving a great deal of effort or difficulty|The onerous paperwork took weeks to complete.
opprobrium|noun|public disgrace or harsh criticism|The scandal brought opprobrium on the entire agency.
ossify|verb|to become rigid and unable to change|Over decades the institution ossified and stopped evolving.
panacea|noun|a supposed cure for all ills or problems|There is no panacea for unemployment.
paragon|noun|a model of excellence or virtue|She was a paragon of professional integrity.
parlous|adjective|dangerous, precarious or uncertain|The company's finances were in a parlous state.
pedestrian|adjective|lacking inspiration; dull and ordinary|The novel was pedestrian and quickly forgotten.
perspicacious|adjective|having a keen mental insight|The perspicacious editor spotted the plagiarism at once.
petulant|adjective|childishly bad-tempered|The petulant customer slammed the door behind him.
piquant|adjective|pleasantly sharp in taste or interest|The sauce had a piquant tang of lime.
plaudits|noun|expressions of praise or applause|The director received plaudits from critics around the world.
portend|verb|to be a warning or sign of a future event|Dark clouds portend a storm.
preposterous|adjective|contrary to reason; absurd|The idea that pigs could fly seemed preposterous.
probity|noun|honesty and integrity|The auditor was known for absolute probity.
provenance|noun|the place of origin or documented history of ownership|The painting's provenance was carefully documented.
quixotic|adjective|idealistic to the point of being impractical|His quixotic plan to sail round the world on a raft amused everyone.
rancorous|adjective|bitter and resentful|The rancorous debate divided the family for years.
rapacious|adjective|aggressively greedy and grasping|The rapacious landlord raised the rent every month.
raucous|adjective|harsh and noisy|The raucous party kept the neighbours awake until dawn.
reticent|adjective|not revealing one's thoughts or feelings readily|She was reticent about her past.
sanction|verb|to give official permission or approval for|The committee sanctioned the building of a new park.
sententious|adjective|excessively moralising in speech|His sententious lectures bored the students to tears.
sycophant|noun|a person who flatters others to gain an advantage|The king's sycophants agreed with everything he said.
tantamount|adjective|equivalent in effect to something|Refusing to help would be tantamount to abandonment.
temerity|noun|excessive confidence; audacity|He had the temerity to question the professor in public.
timorous|adjective|timid and fearful|The timorous fawn stayed close to its mother.
toady|noun|a person who flatters someone in order to gain favour|The toady laughed at every joke the boss made.
unfeigned|adjective|genuine and sincere|She showed unfeigned delight at the gift.
upbraid|verb|to scold or reprimand someone|He upbraided himself for forgetting the anniversary.
vapid|adjective|dull, lacking liveliness or interest|The vapid talk show filled the hour with nothing at all.
verdant|adjective|green with grass or lush vegetation|The verdant valley stretched all the way to the horizon.
vexatious|adjective|causing annoyance or irritation|The vexatious delays made everyone impatient.
vitriolic|adjective|filled with bitter and cruel criticism|The vitriolic review ended in a personal attack.
zephyr|noun|a soft, gentle breeze|A zephyr stirred the curtains by the open window.
yen|noun|a strong desire or longing|She had a yen for travel and adventure.
zany|adjective|comically unconventional and eccentric|The zany comedian had the audience in tears.
]==]

local WORDS, BYNAME = {}, {}
for line in WORDS_TXT:gmatch("[^\n]+") do
    local w, p, d, e = line:match("^(.-)|(.-)|(.-)|(.*)$")
    if w then
        WORDS[#WORDS + 1] = { w = w, p = p, d = d, e = e }
        BYNAME[w] = #WORDS
    end
end
local N = #WORDS

-- deterministic word for a calendar day (multiplier is coprime with N, so the
-- sequence visits every word before repeating)
local function todayIndex()
    local t = os.date("*t")
    local day = math.floor(os.time({ year = t.year, month = t.month, day = t.day, hour = 12 }) / 86400)
    return ((day * 7919) % N) + 1
end

local function indent(r, side)
    return HorizontalGroup:new{ HorizontalSpan:new{ width = side }, r }
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordofday = function(on_close)
    local st = K.settings("wordofday")
    local FAV = {}
    if st then
        pcall(function()
            local f = st:readSetting("favs")
            if type(f) == "table" then FAV = f end
        end)
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("favs", FAV)
            st:flush()
        end)
    end
    local function favCount()
        local n = 0
        for k, v in pairs(FAV) do if v and BYNAME[k] then n = n + 1 end end
        return n
    end

    local L = K.layout(3)
    local W = L.W
    local side = L.side
    local cur
    local FAVPAGE = 6

    local function show(root, mode)
        if cur and cur ~= root then UIManager:close(cur) end
        cur = root
        UIManager:show(root)
        root:refresh(mode ~= "ui")
    end
    local function quit()
        if cur then UIManager:close(cur) end
        cur = nil
        on_close()
    end
    local function exitRow()
        local root
        return indent(K.row({ { text = "Exit", callback = function() root:exit() end } }, W - 2 * side, L.btn, L.gap, 36), side)
    end

    local buildWord, buildFavs

    -- ---- word view ----
    buildWord = function(idx)
        local w = WORDS[idx]
        local isToday = idx == todayIndex()
        local status = K.status(W, L.status, 34)
        status.set(string.format("Word %d of %d%s", idx, N, isToday and "  -  today" or ""))
        local tw = W - 2 * side
        local body = VerticalGroup:new{ align = "left" }
        body[#body + 1] = VerticalSpan:new{ width = math.floor(20 * L.u) }
        body[#body + 1] = indent(TextWidget:new{ text = w.w, face = Font:getFace("cfont", K.fs(92)), bold = true, max_width = tw }, side)
        body[#body + 1] = indent(TextWidget:new{ text = w.p, face = Font:getFace("cfont", K.fs(36)), max_width = tw }, side)
        body[#body + 1] = VerticalSpan:new{ width = math.floor(36 * L.u) }
        body[#body + 1] = indent(TextBoxWidget:new{ text = w.d, face = Font:getFace("cfont", K.fs(44)), width = tw }, side)
        body[#body + 1] = VerticalSpan:new{ width = math.floor(36 * L.u) }
        body[#body + 1] = indent(TextWidget:new{ text = "Example", face = Font:getFace("cfont", K.fs(32)), bold = true, max_width = tw }, side)
        body[#body + 1] = VerticalSpan:new{ width = math.floor(8 * L.u) }
        body[#body + 1] = indent(TextBoxWidget:new{ text = w.e, face = Font:getFace("cfont", K.fs(36)), width = tw }, side)

        local fav = FAV[w.w] and true or false
        local root
        local function nav(ni) show(buildWord(ni), "ui") end
        -- push the controls to the bottom of the screen
        local controlsH = 3 * (L.btn + L.gap)
        local spacerH = L.H - L.header - L.status - body:getSize().h - 2 * L.gap - controlsH - L.bottom
        root = K.root(L, {
            title = "Word of the Day", status = status, board = body,
            rows = {
                VerticalSpan:new{ width = math.max(0, spacerH) },
                indent(K.row({
                    { text = "< Prev", callback = function() nav(idx > 1 and idx - 1 or N) end },
                    { text = "Random", callback = function() nav(math.random(1, N)) end },
                    { text = "Next >", callback = function() nav(idx < N and idx + 1 or 1) end },
                }, W - 2 * side, L.btn, L.gap, 34), side),
                indent(K.row({
                    { text = fav and "Unfavourite" or "Favourite", callback = function()
                        FAV[w.w] = (not fav) or nil
                        save()
                        show(buildWord(idx), "ui")
                    end },
                    { text = "Favourites (" .. favCount() .. ")", callback = function() show(buildFavs(1), "full") end },
                }, W - 2 * side, L.btn, L.gap, 34), side),
                indent(K.row({
                    { text = "Today", callback = function() nav(todayIndex()) end },
                    { text = "Exit", callback = function() root:exit() end },
                }, W - 2 * side, L.btn, L.gap, 34), side),
            },
            on_close = on_close,
        })
        return root
    end

    -- ---- favourites list ----
    buildFavs = function(page)
        local list = {}
        for k, v in pairs(FAV) do if v and BYNAME[k] then list[#list + 1] = k end end
        table.sort(list)
        local pages = math.max(1, math.ceil(#list / FAVPAGE))
        if page > pages then page = pages end
        local status = K.status(W, L.status, 34)
        status.set(#list == 0 and "No favourites yet" or string.format("%d favourite%s", #list, #list == 1 and "" or "s"))
        local rows = {}
        local first = (page - 1) * FAVPAGE
        local rowH = math.floor(96 * L.u)
        local count = 0
        for i = first + 1, math.min(#list, first + FAVPAGE) do
            local name = list[i]
            local wi = BYNAME[name]
            count = count + 1
            rows[#rows + 1] = indent(K.row({
                { text = WORDS[wi].w .. "  (" .. WORDS[wi].p .. ")", callback = function() show(buildWord(wi), "full") end },
            }, W - 2 * side, rowH, L.gap, 34), side)
            rows[#rows + 1] = VerticalSpan:new{ width = L.gap }
        end
        local hint = TextWidget:new{
            text = #list == 0 and "Tap the Favourite button on a word to save it here." or string.format("Page %d of %d", page, pages),
            face = Font:getFace("cfont", K.fs(34)), max_width = W - 2 * side,
        }
        local board = K.board(W, math.floor(180 * L.u), function(self, bb, x, y)
            local s = hint:getSize()
            hint:paintTo(bb, x + math.floor((W - s.w) / 2), y + math.floor(40 * L.u))
        end)
        local root
        local navRow = indent(K.row({
            { text = "< Prev", callback = function() show(buildFavs(page > 1 and page - 1 or pages), "ui") end },
            { text = "Next >", callback = function() show(buildFavs(page < pages and page + 1 or 1), "ui") end },
        }, W - 2 * side, L.btn, L.gap, 34), side)
        local ctrlRow = indent(K.row({
            { text = "Word of the Day", callback = function() show(buildWord(todayIndex()), "full") end },
            { text = "Exit", callback = function() root:exit() end },
        }, W - 2 * side, L.btn, L.gap, 32), side)
        rows[#rows + 1] = navRow
        rows[#rows + 1] = VerticalSpan:new{ width = L.gap }
        rows[#rows + 1] = ctrlRow
        root = K.root(L, { title = "Favourites", status = status, board = board, rows = rows, on_close = on_close })
        return root
    end

    show(buildWord(todayIndex()), "full")
end

return WidgetContainer:extend{ name = "kt_wordofday", is_doc_only = false }
