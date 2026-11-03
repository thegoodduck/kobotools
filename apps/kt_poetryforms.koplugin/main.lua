-- Poetry Forms: Guide to poetic forms: sonnet, villanelle, ghazal, sestina and more, with rhyme schemes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.poetryforms = function(on_close)
    local K = require("ktkit")
    K.reference("Poetry Forms", { { name = "Forms", items = {
        { "Haiku", "3 lines, 5-7-5 syllables. Traditionally about nature and a season, with a 'cutting' moment of contrast." },
        { "Tanka", "5 lines, 5-7-5-7-7 syllables. A haiku with a two-line turn, often personal." },
        { "Limerick", "5 lines, AABBA. Lines 1, 2, 5 have three stresses, lines 3–4 two. Comic, ends on a punchline." },
        { "Shakespearean sonnet", "14 lines of iambic pentameter: ABAB CDCD EFEF GG. The final couplet turns or resolves the argument." },
        { "Petrarchan sonnet", "14 lines: an octave ABBAABBA posing a problem, a sestet CDECDE or CDCDCD answering it. The shift is the 'volta'." },
        { "Villanelle", "19 lines: five tercets and a quatrain, rhyming ABA ABA ABA ABA ABA ABAA. Line 1 and line 3 repeat alternately as refrains and close the poem together. (Example: Dylan Thomas, 'Do not go gentle…')" },
        { "Ghazal", "Couplets (5–15), each complete in itself. Both lines of the first couplet end with a refrain word; every later couplet's second line ends with it too. The poet often names themself in the last couplet." },
        { "Sestina", "Six stanzas of six lines plus a three-line envoi. No rhyme: the six end-words rotate in the pattern 123456 → 615243 → 364125 → 532614 → 451362 → 246531." },
        { "Pantoum", "Quatrains where lines 2 and 4 of each stanza become lines 1 and 3 of the next. The last stanza repeats the very first line." },
        { "Cinquain", "5 lines of 2-4-6-8-2 syllables (Adelaide Crapsey)." },
        { "Acrostic", "The first letters of each line spell a word. Try the Acrostic Poems app." },
        { "Free verse", "No fixed metre or rhyme; shape comes from line breaks, rhythm and images." },
        { "Ode", "A lyric poem of praise addressed to a person or thing, often elevated in tone." },
        { "Elegy", "A reflective poem of mourning, moving from grief towards consolation." },
        { "Blackout poem", "Make a poem by blacking out words on an existing page. See the Blackout Poetry app." },
    } } }, on_close, { font_size = 28 })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_poetryforms", is_doc_only = false }
