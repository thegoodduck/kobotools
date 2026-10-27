-- Story data for "Skerry Light". Edit/extend freely: rooms, items, actions, hints, endings.
--
-- rooms[id]   = { name, region, desc, extra = { {flags=..., text=...} }, exits = { north = "id" | {to=,flags=,has=,blocked=} }, points }
-- items[id]   = { name, desc, loc = room|nil, take = false?, points, take_text, hidden, alt = {flag=, name=, desc=} }
-- actions     = { id, at = room, label, has/hasnot/here/near = {items}, flags = {flag=bool},
--                 text, set = {flag=val}, give = {items}, take = {items}, place = {item=room},
--                 score, once = false (repeatable), go = room, ending = id, ask = {answer=, wrong=} }
-- Conditions (has/hasnot/here/near/flags) are shared by actions, hints, exits and room extras.
local D = {}

D.title = "Skerry Light"
D.start = "jetty"
D.max_score = 100

D.intro = [[SKERRY LIGHT
A story in a storm

For three nights the people of the mainland have watched the dark place on the horizon where Skerry Light ought to be. The harbour master sent a telegram. The Commissioners sent two letters. Nobody answered, and so the family sent you.

Pike the ferryman ran you across the tide race at dusk, swearing every yard of the way. "The packet Marigold passes the Rock tonight, Wren," he shouted over the engine, "and she steers by that flash. Light or no light, I'm back at first light. And stay off the causeway once the tide turns."

Your uncle Tobias has kept this light for thirty-one years. You know lamps a little, and him a great deal. You do not know why he would let the lamp go dark. Tonight you mean to find out, and, if you can, to light it.]]

D.rooms = {
    -- ===================== shore =====================
    jetty = {
        name = "Stone Jetty", region = "Shore",
        desc = [[Pike's boat is already a smear of lantern light sliding back toward the mainland, and the sound of its engine goes with it. Around you the jetty runs wet and black into a sea that is working itself up to something. Spray comes over the seaward wall in sheets and drains away between the stones.

North, worn steps climb toward the island. To the east a squat boathouse hunkers against the wind.]],
        exits = { north = "landing_steps", east = "boathouse" },
    },
    boathouse = {
        name = "Boathouse", region = "Shore",
        desc = [[Salt and tar and old rope. A clinker-built dinghy sits on its trolley at the head of a slipway, bow pointed at a pair of big doors that rattle on their bolts every time the wind gusts. Nets hang from the rafters like grey curtains. A ladder climbs into the loft. The jetty is back to the west.]],
        exits = { west = "jetty", up = "loft" },
    },
    loft = {
        name = "Boathouse Loft", region = "Shore",
        desc = [[A low, slanting space under the roof that smells of tar and mouse. Glass floats from old nets, a broken lobster pot, a coil of fishing line gone green. On a shelf under the eaves, out of reach of the damp, sits a red tin box stencilled SIGNAL. The ladder leads down.]],
        exits = { down = "boathouse" },
    },
    landing_steps = {
        name = "Landing Steps", region = "Shore",
        desc = [[Forty rough steps climb from the jetty through a cleft in the rock, an iron handrail furred with salt beside them. At the top the whole island opens out: flattened grass, a path along the spine of the rock, a cottage with dark windows. And above it all the tower, tall and pale against a sky only a little less black than itself.

There is no light in it. That is the whole trouble.

The jetty lies south. A gap in the rocks leads west down to a shingle beach, and the path runs on north.]],
        exits = { south = "jetty", west = "beach", north = "cliff_path" },
    },
    beach = {
        name = "Shingle Beach", region = "Shore",
        desc = [[A crescent of grey stones that clack and hiss every time a wave drags back. The storm has been busy here: tangles of kelp, a splintered crate, and a drift of bleached driftwood piled against the cliff foot where the last high tide left it.

To the south a long wet ribbon of flat stone runs out across the water toward the mainland, its far end lost in the rain. The steps are back east.]],
        exits = { east = "landing_steps", south = "causeway" },
    },
    causeway = {
        name = "The Causeway", region = "Shore",
        desc = [[The old causeway is only a path of flat stones laid by long-dead masons. At low water you can walk it to the mainland in twenty minutes. This is not low water. The sea slides over the stones in long, thoughtful sheets, and the lights of the shore swim somewhere ahead in the murk, much farther away than they were this afternoon.

The beach lies to the north.]],
        exits = { north = "beach" },
    },

    -- ===================== island =====================
    cliff_path = {
        name = "Cliff Path", region = "Island",
        desc = [[The path follows the spine of the island, a thread of beaten earth between thrift and bare rock. To the east the ground ends in a ledge above the open sea. To the west a low wall encloses a patch of leaning stones. North, the cottage and the tower huddle together behind a yard wall. The landing steps are south.]],
        exits = { south = "landing_steps", north = "yard", east = "windy_edge", west = "graveyard" },
    },
    graveyard = {
        name = "Keepers' Graves", region = "Island",
        desc = [[A scrap of walled ground where the island buries its keepers. A dozen weathered stones lean toward the sea, their words half eaten by salt. The largest is the oldest: JOSIAH PELL, FIRST KEEPER OF THIS LIGHT. HE KEPT IT BURNING.

The turf beside Pell's stone is a different green from the rest. Someone has disturbed it, and patted it flat again, more than once. The gate opens east onto the path.]],
        exits = { east = "cliff_path" },
    },
    windy_edge = {
        name = "Windy Ledge", region = "Island",
        desc = [[The island ends here. A flat shelf of rock, scoured of everything but lichen, tilts out over a drop; far below, the sea explodes against the foot of the cliff, and the spray reaches you even up here. Set into the rock is a fat iron ring, and beside it the head of a stair cut into the cliff face, or what is left of it. Several steps have fallen away into the dark. The path lies west.]],
        extra = {
            { flags = { rope_tied = true }, text = [[Your rope is knotted to the iron ring and hangs down the cliff beside the broken stair.]] },
        },
        exits = {
            west = "cliff_path",
            down = { to = "cliff_stair", flags = { rope_tied = true },
                blocked = [[The cut stair is missing half its steps. Without a rope you would only get down the fast way, and not alive.]] },
        },
    },
    cliff_stair = {
        name = "Cut Stair", region = "Island",
        desc = [[Narrow steps hacked into the cliff, slick with weed. Where the sea has taken the stair you go hand over hand down your rope, boots scrabbling, with the waves booming below like a giant knocking. At the bottom the cliff opens into the black mouth of a sea cave. Up is the ledge.]],
        exits = { up = "windy_edge", down = "sea_cave" },
    },

    -- ===================== caves =====================
    sea_cave = {
        name = "Cave Mouth", region = "Caves",
        desc = [[A high, echoing mouth in the rock, floored with wet shingle. The sea is already pushing in, gurgling around the stones, and every wave comes a little farther than the last. The grey light, such as there is, dies within a dozen paces.

To the east a passage leads into the dark. To the south a ledge of rock curls around a quiet pool. The stair goes up.]],
        exits = {
            up = "cliff_stair", south = "tide_pool",
            east = { to = "cave_inner", has = { "lantern" }, flags = { lantern_lit = true },
                blocked = [[The passage beyond is utterly black. You would break your ankle in three steps. You need a light, and a proper one that a draught will not blow out.]] },
        },
    },
    tide_pool = {
        name = "Tide Pool Ledge", region = "Caves",
        desc = [[A shelf of rock holds a pool the size of a bath, dead calm while the cave around it roars. Anemones open and close like small red mouths. A crab the colour of rust regards you and does not move. Through the clear water you can see a few old coins and a corroded knife blade: offerings, or accidents. The cave mouth is back north.]],
        exits = { north = "sea_cave" },
    },
    cave_inner = {
        name = "Smugglers' Hollow", region = "Caves", points = 2,
        desc = [[The passage widens into a dry, domed chamber, its ledges worn smooth by generations of backsides. Your lantern throws a wobbling gold circle over broken barrel staves, a rusted grapple, and the ghost of a fire-pit blackened into the roof. Nothing here has seen daylight for a hundred years, except, lately, the man in the corner. The way out is west.]],
        extra = {
            { flags = { chest_open = false },
              text = [[Against the back wall stands an iron-bound sea chest, as big as a child's coffin, with a brass combination lock of four little wheels set into its hasp.]] },
            { flags = { chest_open = true },
              text = [[The iron-bound sea chest stands open, its lid thrown back.]] },
            { flags = { uncle_rescued = false },
              text = [[Propped against the chest, wrapped in a ruined oilskin, is a man. His eyes are open and he is watching you.]] },
        },
        exits = { west = "sea_cave" },
    },

    -- ===================== yard and outbuildings =====================
    yard = {
        name = "Keeper's Yard", region = "Island",
        desc = [[A rectangle of cobbles hemmed by the cottage to the east and a walled kitchen garden to the west. At the head of the yard, to the north, the lighthouse goes up and up, whitewashed stone, until the rain eats it. A bronze plaque is bolted beside the tower door. The cliff path lies south.]],
        extra = {
            { flags = { tower_open = false }, text = [[The tower door is shut: heavy oak, studded with iron, and locked.]] },
            { flags = { tower_open = true }, text = [[The tower door stands open on darkness and the smell of paraffin.]] },
        },
        exits = {
            south = "cliff_path", east = "hall", west = "garden",
            north = { to = "tower_foot", flags = { tower_open = true },
                blocked = [[The tower door is locked, and it is a lot of oak to argue with. The keeper must have a key somewhere. Keepers always do.]] },
        },
    },
    garden = {
        name = "Kitchen Garden", region = "Island",
        desc = [[Walls of dry stone keep the worst of the wind off a few rows of cabbages and leeks, flattened but unbowed. Bean poles lie scattered like spilled matchsticks. To the north stands a small brick building with a tall iron chimney: the fog-signal house. A tool shed leans against the west wall, its door hanging by one hinge. The yard is east.]],
        exits = { east = "yard", north = "fog_house", west = "tool_shed" },
    },
    tool_shed = {
        name = "Tool Shed", region = "Island",
        desc = [[Spades, rakes, a scythe wrapped in sacking, jars of nails sorted by a mind that liked order. Cobwebs hang like lace. A workbench runs along one wall, with the outline of each tool painted on the boards in white, so that you can see at a glance what has been taken. The garden is east.]],
        exits = { east = "garden" },
    },
    fog_house = {
        name = "Fog-Signal House", region = "Island",
        desc = [[Brick-floored and surprisingly dry, the little house is nearly filled by a squat iron engine with a flywheel, and a great brass horn bolted to the roof above it. A lever hangs from a chain: when the fog comes in, someone has to work it. Today the engine is cold and smells of grease. There are shelves of old coffee tins, a calendar three years out of date, and a toolbox open on the bench. The garden is south.]],
        exits = { south = "garden" },
    },

    -- ===================== cottage =====================
    hall = {
        name = "Cottage Hall", region = "Cottage",
        desc = [[A narrow flagged hall that smells of woodsmoke and wet wool. Coats hang on pegs, boots stand in a row sorted by size, and a barometer in a carved case has dropped its needle past STORMY into the unmarked part of the dial. A storm lantern hangs from a hook beside the door.

A door leads north to the parlour and another east to the kitchen. A steep stair climbs to the bedroom. The yard is west.]],
        exits = { west = "yard", north = "parlour", east = "kitchen", up = "bedroom" },
    },
    parlour = {
        name = "Parlour", region = "Cottage",
        desc = [[A small, tidy room that has been lived in alone for a long time. Two chairs, one for company and one for use; a rag rug; a bookcase of tide-tables and seed catalogues. A desk stands with its flap down, and on it a ledger bound in black cloth lies open beside a cold pipe. A ship in a bottle sits on the mantel. The stool by the desk is on its side, as though somebody got up in a hurry. The hall is south.]],
        exits = { south = "hall" },
    },
    kitchen = {
        name = "Kitchen", region = "Cottage",
        desc = [[A big, low kitchen dominated by a black iron range, stone cold. A deal table is laid for one: a plate, a cup, a knife, a heel of bread gone hard as slate. There is a trapdoor in the floor with a worn brass ring, and a narrow door leads north to the pantry. The hall is west.]],
        extra = {
            { flags = { range_lit = true }, text = [[The range glows now, a rectangle of orange behind its bars, and the room smells of warm iron and woodsmoke.]] },
            { flags = { uncle_rescued = true },
              text = [[Tobias sits in the chair beside the range, wrapped in the blanket, his bad ankle propped on a stool. He looks at you, then at the ceiling, as if he could see through it to the lamp.]] },
        },
        exits = { west = "hall", north = "pantry", down = "cellar" },
    },
    pantry = {
        name = "Pantry", region = "Cottage",
        desc = [[A cold stone cupboard of a room: shelves of jars, a ham in muslin, a crock of salt, sacks of oats, a smell of apples. On the highest shelf, behind the vinegar, sits a flat steel flask with a label in cramped handwriting: MEDICINAL. FOR EMERGENCIES ONLY. T.M. The kitchen is south.]],
        exits = { south = "kitchen" },
    },
    cellar = {
        name = "Root Cellar", region = "Cottage",
        desc = [[A low vault beneath the cottage, cold as a held breath. Potatoes in sand, a rack of home-made bottles, and the dry-rot smell of a place nobody has bothered about for a long time. A grey square of light falls through the trapdoor. In a corner between a rusting mangle and a pile of sacks stands a long-spouted can. The ladder leads up to the kitchen.]],
        exits = { up = "kitchen" },
    },
    bedroom = {
        name = "Keeper's Bedroom", region = "Cottage",
        desc = [[A narrow room under the slope of the roof, almost monastic. An iron bedstead is made up tight as a drum, and the pillow still holds the shape of a head from three nights ago. On the chest of drawers stands a tin-framed photograph: a younger Tobias with his arm around a woman who is laughing at the camera, and behind them the tower, wearing a banner that reads LENS COMPLETE.

Rain taps on the skylight like impatient fingers. A hatch in the ceiling opens onto a ladder. The stairs lead down.]],
        exits = { down = "hall", up = "attic" },
    },
    attic = {
        name = "Attic", region = "Cottage",
        desc = [[Hot-smelling dust and a slope of beams. Steamer trunks, a headless tailor's dummy, coastal charts pinned to the rafters. A small round window looks out over the sea, and in front of it, on a brass tripod, stands a ship's telescope. In the middle of the floor sits a battered leather trunk, clasped but not locked. The ladder leads down.]],
        exits = { down = "bedroom" },
    },

    -- ===================== tower =====================
    tower_foot = {
        name = "Tower Foot", region = "Tower",
        desc = [[The base of the tower is a round room of massive stone, ringed with hooks and shelves, with an iron spiral stair coiling up through the middle. A low arch in the wall opens on steps leading down to the oil store. The air smells of paraffin and cold iron. The door to the yard is south.]],
        exits = { south = "yard", up = "stair_low", down = "oil_store" },
    },
    oil_store = {
        name = "Oil Store", region = "Tower",
        desc = [[A vaulted cellar in the tower's foundations, whitewashed, lined with racks of copper-bound barrels. One big cask, chalked PARAFFIN - LAMP, lies on a wooden cradle with a brass spigot in its belly and a drip tray beneath. The spigot handle is seized solid with age and salt, and a thin brown crust has grown around it. The steps lead up.]],
        extra = {
            { flags = { spigot_free = true }, text = [[The spigot turns freely now, and a faint sheen of oil glistens on the drip tray.]] },
        },
        exits = { up = "tower_foot" },
    },
    stair_low = {
        name = "Lower Stair", region = "Tower",
        desc = [[The stair wheels upward in an iron spiral, each tread worn to a shallow dish by a century of boots. A slit window every quarter-turn shudders in its frame. You count the steps out of habit. The stair runs down to the tower foot and up toward the watch room.]],
        exits = { down = "tower_foot", up = "watch_room" },
    },
    watch_room = {
        name = "Watch Room", region = "Tower",
        desc = [[A round chamber a little more than halfway up the tower. At its centre stands the heart of the Light: a tall iron frame carrying the clockwork that turns the great lens. A heavy weight hangs on its chain, a train of brass gears the size of dinner plates sits locked behind a brake lever, and a squat governor with two brass balls waits motionless. Out of the side of the gear train juts a square steel stub, the winding square.

A tall stool, a speaking tube, a logbook shelf with no logbook. The stair leads down and up.]],
        extra = {
            { flags = { clock_wound = true }, text = [[The weight now hangs high on its chain, humming faintly, held by the brake.]] },
        },
        exits = { down = "stair_low", up = "stair_high" },
    },
    stair_high = {
        name = "Upper Stair", region = "Tower",
        desc = [[Higher up, the wind has a voice: a long, hollow moan that rises and falls inside the tower like a monster breathing in a bottle. The stair is narrower here. Through a slit window you can see nothing at all, only black and the white scribble of surf. Above you the stair ends in a trapdoor with light, or the ghost of light, around its edge. Down goes back to the watch room.]],
        exits = { down = "watch_room", up = "lantern_room" },
    },
    lantern_room = {
        name = "Lantern Room", region = "Tower", points = 2,
        desc = [[You climb out through the trapdoor into a glass cage on top of the world. The storm batters the panes like fists, and the whole room hums. In the middle stands the great lens, a beehive of prisms taller than you, floating on a trough of mercury, each facet holding a tiny stormy copy of the night. At its heart sits the burner: a brass chimney with an empty mantle holder, and a reservoir with its cap off, cold and dry.

A brake lever sticks out from the base of the lens. A door in the glass leads east to the gallery. The stair goes down.]],
        extra = {
            { flags = { mantle_fitted = true }, text = [[A new mantle sits on the burner, ghost-white and fragile.]] },
            { flags = { oil_in = true }, text = [[The reservoir is full and gleaming.]] },
            { flags = { lamp_lit = true, clock_wound = false },
              text = [[The lamp burns, white-gold and steady. The lens does not turn. It throws one fixed beam into the storm, like a window left lit in a house.]] },
            { flags = { lamp_lit = true, clock_wound = true },
              text = [[The lamp burns, white-gold, inside the lens. Only the brake holds it back.]] },
        },
        exits = { down = "stair_high", east = "gallery" },
    },
    gallery = {
        name = "Gallery", region = "Tower",
        desc = [[A narrow iron balcony wrapped around the lantern room. The wind screams along it, and rain flies sideways. You hold the rail with both hands. Far below, the surf is a pale lace around the black rock. Out to the north-east, small and yellow, tilting through the rain, a ship's lights are moving toward the island. The lantern room is west.]],
        exits = { west = "lantern_room" },
    },
}

D.items = {
    rope = {
        name = "rope", loc = "boathouse", points = 1,
        desc = [[A thick coil of manila rope, stiff with salt but sound. Fifty feet, you would guess, and an honest weight over one shoulder.]],
    },
    oars = {
        name = "oars", loc = "boathouse",
        desc = [[A pair of ash oars, the blades worn pale. Heavy, but you could manage them, if you had to.]],
    },
    flares = {
        name = "signal flares", loc = "loft", points = 1,
        desc = [[Three red distress flares in waxed paper, their fuses crisp and dry. The tin sealed them well.]],
        take_text = [[You prise the lid off the tin and lift out three red flares in waxed paper. Dry as bone.]],
    },
    driftwood = {
        name = "driftwood", loc = "beach", points = 1,
        desc = [[A bundle of salt-bleached sticks, light and silvery and almost dry on the inside. It will burn with blue and green flames.]],
        take_text = [[You gather an armful of the driest driftwood you can find from the top of the pile.]],
    },
    spade = {
        name = "spade", loc = "tool_shed", points = 1,
        desc = [[A long-handled spade with a polished blade. Someone has been using it recently, and put it back in a hurry: there is still mud in the socket.]],
    },
    spanner = {
        name = "spanner", loc = "fog_house", points = 1,
        desc = [[A big adjustable spanner, greasy and heavy, with the initials T.M. scratched into the handle.]],
    },
    oil_can = {
        name = "empty oil can", loc = "cellar", points = 1,
        desc = [[A long-spouted two-gallon can of galvanised tin. Empty, and it smells of old paraffin.]],
    },
    oil_full = {
        name = "full oil can",
        desc = [[A two-gallon can, full of clean lamp paraffin and heavy as a bad decision. Carry it carefully.]],
    },
    tinderbox = {
        name = "tinderbox", loc = "kitchen", points = 1,
        desc = [[A biscuit tin with a screw-top lid, holding a flint, a steel striker and a nest of charred rag. Whoever last used it was careful to keep it dry.]],
    },
    lantern = {
        name = "storm lantern", loc = "hall", points = 1,
        desc = [[A sturdy hurricane lantern with a wire guard and a glass chimney. The reservoir is full and the wick is trimmed, but it is cold and unlit.]],
        take_text = [[You lift the storm lantern from its hook. It is heavier than it looks, and full.]],
        alt = { flag = "lantern_lit", name = "lit storm lantern",
            desc = [[The storm lantern burns with a steady yellow flame behind its glass, throwing a small circle of warm light. It would take a hurricane to put it out. Possibly this one.]] },
    },
    coat = {
        name = "oilskin coat", loc = "hall", points = 1,
        desc = [[A stiff yellow oilskin coat with a sou'wester hat sewn to the collar. It smells of fish, and it is exactly what the sea does not get through.]],
        take_text = [[You shrug on the oilskin coat. It is enormous, and it smells of fish, and you have never been so glad of anything.]],
    },
    logbook = {
        name = "keeper's logbook", loc = "parlour",
        desc = [[A black cloth ledger, the keeper's daily record. The last entries are in Tobias's square, careful hand. (Use "Read the logbook" to read them.)]],
    },
    blanket = {
        name = "wool blanket", loc = "bedroom", points = 1,
        desc = [[A thick grey wool blanket, scratchy and warm, smelling of lavender and woodsmoke.]],
    },
    flask = {
        name = "medicinal flask", loc = "pantry", points = 2,
        desc = [[A flat steel flask. It sloshes. A sniff of the neck makes your eyes water and your opinion of your uncle improve.]],
    },
    key = {
        name = "tower key",
        desc = [[A heavy iron key, as long as your hand, wrapped in oilcloth to keep the rust off. It is stamped SKERRY LIGHT, and has been well looked after.]],
    },
    crank = {
        name = "brass crank",
        desc = [[A long brass winding handle, polished by the hands of a hundred winters, with a square socket at one end. This is what the clockwork has been missing.]],
    },
    mantle = {
        name = "spare mantle",
        desc = [[A spare incandescent mantle, a fragile white sock of ash and silk, wrapped in tissue. Breathe on it wrong and it crumbles. It is meant to glow white-hot on the burner.]],
    },
}

D.actions = {
    -- ----- shore -----
    { id = "launch_ok", at = "boathouse", label = "Launch the dinghy and row out",
      has = { "oars", "flares", "coat" }, ending = "small_light", score = 0,
      text = [[You drag the dinghy down the slip with the doors banging open behind you, and the first wave to reach you fills your boots. Then the boat floats and you are in it, oars in the rowlocks and the oilskin streaming, pulling for open water with the island's black shoulder on your left.

It is the worst half hour of your life. Twice a wave comes aboard. Once you lose an oar and catch it again by luck. But there, finally, rising and falling on the swell, are the lights of a ship, and you fumble the lid off the tin and strike the first flare.]] },
    { id = "launch_nocoat", at = "boathouse", label = "Try to launch the dinghy",
      has = { "oars", "flares" }, hasnot = { "coat" }, once = false,
      text = [[You get as far as the slipway, and the cold takes you by the throat. In shirtsleeves you would last twenty minutes out there before your hands stopped working. You need something to keep the sea off you. The cottage hall had a row of coats.]] },
    { id = "look_dinghy", at = "boathouse", label = "Inspect the dinghy", once = false,
      text = [[A stout little clinker dinghy, tarred and sound. The oarlocks are in place, but the oars are not, and nobody in their right mind would take it out on a night like this. Nobody in their right mind, or somebody with a very good reason.]] },
    { id = "wade", at = "causeway", label = "Wade out toward the mainland", ending = "causeway",
      text = [[You tell yourself the water is only shin deep, and that the mainland lights are not so very far. The first fifty steps are almost easy.

Then a wave you did not see comes out of the dark and takes your legs away.]] },
    { id = "dig", at = "graveyard", label = "Dig beside Pell's stone", has = { "spade" }, flags = { dug = false },
      set = { dug = true }, give = { "key" }, score = 6,
      text = [[The turf comes up easily, and the earth beneath it is loose as porridge, hardly packed at all. Eighteen inches down, the spade rings on tin. You scrape away the dirt and lift out a flat biscuit tin sealed with wax. Inside, wrapped in oilcloth, is an iron key stamped SKERRY LIGHT.

"HE KEPT IT BURNING," says the headstone, with what you choose to read as approval.]] },
    -- ----- island -----
    { id = "tie_rope", at = "windy_edge", label = "Tie the rope to the iron ring", has = { "rope" }, flags = { rope_tied = false },
      set = { rope_tied = true }, take = { "rope" }, score = 4,
      text = [[You pass the rope through the ring twice and tie it off with the only knot your uncle ever taught you, a bowline, "the king of knots." The loose end snakes down over the edge and is lost in the dark and the spray. You tug it. It holds.

A frayed stub of the old rope, rotted through, still hangs on the ring beside yours.]] },
    { id = "read_plaque", at = "yard", label = "Read the bronze plaque", once = false, score = 1,
      text = [[Letters cast deep in the bronze, green at the edges:

SKERRY LIGHT
ERECTED 1868 BY THE COMMISSIONERS OF THE COAST
THAT THEY WHO GO DOWN TO THE SEA MAY SEE]] },
    { id = "unlock_door", at = "yard", label = "Unlock the tower door", has = { "key" }, flags = { tower_open = false },
      set = { tower_open = true }, score = 4,
      text = [[The key goes in stiffly and turns with a clunk you feel in your elbow. The door swings inward on well-oiled hinges, and the smell of paraffin and cold stone comes out to meet you.]] },
    -- ----- caves -----
    { id = "talk_uncle", at = "cave_inner", label = "Speak to Tobias", flags = { uncle_rescued = false }, once = false, score = 4,
      text = [["Wren?" The voice is a rasp, but it is his. "Is it you, or have I finally cracked my head open for good?"

Tobias Marl, keeper of Skerry Light for thirty-one years, tries to sit up and thinks better of it. His left ankle is bent the wrong way, and there is dried blood in his white hair.

"Three days," he says. "The stair went out from under me. I came down for the spare crank, the old one's shearing, and the chest has the new one in it. But the numbers won't come, Wren. Knocked loose, up here." He taps his skull. "It's a year. A year that's written somewhere on the tower."

His eyes find yours. "The lamp. It's out, isn't it? The Marigold's due tonight. She steers by our flash." He lets his head fall back against the wood. "Get me warm. Get me out of this hole. Then get that light turning."]] },
    { id = "give_blanket", at = "cave_inner", label = "Give Tobias the blanket", has = { "blanket" }, flags = { uncle_rescued = false },
      set = { uncle_warm = true }, take = { "blanket" }, score = 2,
      text = [[You tuck the blanket around his shoulders. He lets out a long breath, and for the first time a little colour creeps back into his grey face. "That's better," he says. "Much better."]] },
    { id = "give_flask", at = "cave_inner", label = "Give Tobias the flask", has = { "flask" }, flags = { uncle_rescued = false },
      set = { uncle_fed = true }, take = { "flask" }, score = 2,
      text = [[He takes the flask in both shaking hands and drinks. "My emergency flask," he says, and coughs, and very nearly smiles. "And if this isn't one, I don't know what is." The shaking in his hands eases.]] },
    { id = "rescue", at = "cave_inner", label = "Help Tobias out of the cave", flags = { uncle_rescued = false, uncle_warm = true, uncle_fed = true },
      set = { uncle_rescued = true }, go = "kitchen", score = 8,
      text = [[It takes ten minutes, all your strength, and a good deal of language that neither of you will mention later. But with his arm over your shoulders and your rope in his good hand, Tobias hauls himself up the cut stair as if he has been doing it all his life, and you follow, shoving. At the top you half carry him along the path and in through the cottage door, and ease him into the chair by the range.

"Go," he says, pushing you away. "The light."]] },
    { id = "chest", at = "cave_inner", label = "Open the sea chest", flags = { chest_open = false }, once = false,
      set = { chest_open = true }, place = { crank = "cave_inner" }, score = 8,
      ask = { prompt = "Four-digit combination:", answer = "1868",
          wrong = [[You spin the four brass wheels to your guess. The lock clicks, and does nothing. The hasp holds firm. The numbers must be written down somewhere you have been, or are about to go.]] },
      text = [[The four wheels line up and the lock falls open with a click like a cracking knuckle. The lid is heavy. Inside, lying on a bed of oilcloth, is a long brass winding handle, as bright as the day it was made.]] },
    -- ----- cottage -----
    { id = "read_log", at = nil, label = "Read the logbook", near = { "logbook" }, once = false, score = 3,
      text = [[You turn to the last pages of the keeper's logbook.

MON. Wind SW 6, rising. Lamp trimmed, lens turning sweet. Marigold due Thursday week.

WED. The winding crank is worn to nothing. The square will shear next time I lean on it. The spare is in the old chest in the smugglers' cave, where Pell's people hid it after the thefts. Combination is the year they raised the tower, same as ever. Go down Thursday if the glass holds.

THU. Glass falling like a stone. Going down now, before it blows. If I am slow, the key to the tower is where it always is: under Pell's stone, the ground is soft there. Rope on the ring.

There are no more entries.]] },
    { id = "stoke", at = "kitchen", label = "Kindle the range", has = { "driftwood", "tinderbox" }, flags = { range_lit = false },
      set = { range_lit = true }, take = { "driftwood" }, score = 4,
      text = [[You rake out the dead ash, build a nest of driftwood shavings in the firebox, and strike the flint. The third spark takes. A little blue flame creeps along the wood, then a yellow one, and then the range begins to tick and breathe like something waking. The kitchen starts, very slowly, to feel like a place someone lives.]] },
    { id = "light_lantern", at = "kitchen", label = "Light the lantern from the range", has = { "lantern" }, flags = { range_lit = true, lantern_lit = false },
      set = { lantern_lit = true }, score = 3,
      text = [[You twist a spill of kindling in the fire, lift the chimney of the lantern and touch the flame to the wick. It catches, wavers, steadies. The storm lantern glows warm yellow. With the chimney down it will not blow out.]] },
    { id = "bed", at = "bedroom", label = "Lie down and rest until morning", ending = "morning",
      text = [[You tell yourself that you have been awake since five, that an unlit lighthouse is the Commissioners' problem, and that the dawn will sort things out. The bed is the most comfortable thing you have ever lain on. The rain on the skylight is a lullaby.]] },
    { id = "telescope", at = "attic", label = "Look through the telescope", once = false,
      text = [[You swing the brass telescope toward the north-east window and squint into the eyepiece. Rain streaks across the glass, and for a long moment you see only black. Then the swell lifts, and there she is: a steamer, three tall funnels and a double row of portholes, ploughing down the coast under a plume of smoke. Her bow is pointed straight at the island.

The paint on her bow reads MARIGOLD. She is perhaps two hours away.]] },
    { id = "trunk", at = "attic", label = "Open the trunk", flags = { trunk_open = false },
      set = { trunk_open = true }, place = { mantle = "attic" }, score = 2,
      text = [[The clasps are stiff but unlocked. Inside, packed in tissue as carefully as a christening gown, lie a folded oilcloth, a tin of lens polish, and a small cardboard box marked MANTLE, SPARE, DO NOT BREATHE ON.]] },
    -- ----- tower -----
    { id = "spigot", at = "oil_store", label = "Free the jammed spigot with the spanner", has = { "spanner" }, flags = { spigot_free = false },
      set = { spigot_free = true }, score = 4,
      text = [[You fit the spanner over the stubborn handle and lean on it with your full weight. For a moment nothing happens. Then something gives with a crack like a pistol shot, and the crust breaks and falls away. The handle swings free. A thread of clear oil beads at the brass lip.]] },
    { id = "fill_can", at = "oil_store", label = "Fill the can from the cask", has = { "oil_can" }, flags = { spigot_free = true },
      take = { "oil_can" }, give = { "oil_full" }, score = 4,
      text = [[You set the can under the spigot and open it. The oil comes out in a smooth gold rope and the can gets heavy fast. You close the spigot before the can is quite full, because it has a long way to go, and you wipe your hands on a rag that smells of every lighthouse that ever was.]] },
    { id = "wind", at = "watch_room", label = "Wind the clockwork with the crank", has = { "crank" }, flags = { clock_wound = false },
      set = { clock_wound = true }, take = { "crank" }, score = 6,
      text = [[The crank slides onto the winding square as if the two had never been apart. You brace your feet and heave. The first turns are easy; the weight begins to rise on its chain, link by link. By the hundredth turn your shoulders burn. By the two hundredth you are making noises like a pump. But the gears begin to hum and the governor's brass balls shiver, and when at last you set the brake the whole machine holds, trembling, wound as tight as a spring, ready.]] },
    { id = "wind_no", at = "watch_room", label = "Examine the winding square", hasnot = { "crank" }, flags = { clock_wound = false }, once = false,
      text = [[The square steel stub is bare and bright where a handle used to fit. Without something to turn it, the clockwork is a very large paperweight. And without the clockwork, the lens will not turn.]] },
    { id = "mantle", at = "lantern_room", label = "Fit the new mantle on the burner", has = { "mantle" }, flags = { mantle_fitted = false },
      set = { mantle_fitted = true }, take = { "mantle" }, score = 3,
      text = [[Holding your breath, you slide the paper-thin mantle over the burner and tie it off with its little asbestos thread. It sits there, a ghost of a thing, waiting to be told it is a star.]] },
    { id = "fill_lamp", at = "lantern_room", label = "Fill the reservoir with oil", has = { "oil_full" }, flags = { oil_in = false },
      set = { oil_in = true }, take = { "oil_full" }, score = 3,
      text = [[You pour the oil in a slow, steady stream, and the reservoir drinks it up with a glug, glug, glug. When the gauge-glass shows full you screw the cap down and wipe your hands. All the lamp lacks now is a flame.]] },
    { id = "light_lamp_ok", at = "lantern_room", label = "Light the lamp from the lantern", has = { "lantern" },
      flags = { lantern_lit = true, mantle_fitted = true, oil_in = true, lamp_lit = false, clock_wound = true },
      set = { lamp_lit = true }, score = 6,
      text = [[You raise the chimney, hold the wick of your lantern to the burner and open the vapour valve. There is a soft cough, a pop, and then a blaze of white light so fierce that you stagger back with your arm over your eyes. The mantle glows like a small sun. The lens drinks it and turns it into a sheaf of silver bars that lie across the storm.

The lens is still, held by the brake. All it needs is for you to let it go.]] },
    { id = "light_lamp_steady", at = "lantern_room", label = "Light the lamp from the lantern", has = { "lantern" },
      flags = { lantern_lit = true, mantle_fitted = true, oil_in = true, lamp_lit = false, clock_wound = false },
      set = { lamp_lit = true }, score = 6,
      text = [[You raise the chimney, hold the wick of your lantern to the burner and open the vapour valve. There is a soft cough, a pop, and then a blaze of white light so fierce that you stagger back with your arm over your eyes.

It is magnificent, and it is wrong. The beam is steady. It does not sweep, it does not flash. Skerry is known along this coast for three white flashes every twenty seconds, and you remember your uncle's logbook, and the clockwork in the watch room, and you suddenly understand what a fixed light looks like from the sea: it looks like a lamp in a window. It looks like a harbour.]] },
    { id = "release_a", at = "lantern_room", label = "Release the lens brake", flags = { lamp_lit = true, clock_wound = true, uncle_rescued = true },
      ending = "keepers_light", text = "" },
    { id = "release_b", at = "lantern_room", label = "Release the lens brake", flags = { lamp_lit = true, clock_wound = true, uncle_rescued = false },
      ending = "lone_keeper", text = "" },
    { id = "wait", at = "lantern_room", label = "Wait and watch the ship", flags = { lamp_lit = true, clock_wound = false }, ending = "false_harbour",
      text = [[You stand at the glass and watch. The distant lights come on, steadily, steadily. You tell yourself that the captain knows these waters, and that no fixed light could possibly fool him, and the ship turns her bow toward your lamp.]] },
    -- ----- gallery -----
    { id = "watch_ship", at = "gallery", label = "Watch the ship", once = false,
      text = [[The ship's lights roll and climb, roll and climb, a little closer than they were. You can almost hear her engines in the gaps between the gusts. She is heading for the point where the Skerry flash should be, and the dark place where it is not.]] },
    { id = "gallery_flare", at = "gallery", label = "Fire a flare from the gallery", has = { "flares" }, once = false,
      text = [[You hold the flare over the rail and strike it. It gives a hiss and a spray of red, and the wind snatches the whole burning thing sideways and puts it out in the sea before it has gone fifty yards. The ship, as far as you can tell, does not so much as blink. A flare is a small voice in a very large storm. It would take a flare fired much closer to her, from the water itself.]] },
    { id = "horn", at = "fog_house", label = "Pull the fog-horn lever", once = false,
      text = [[You haul on the lever and the engine coughs once, deep in its iron chest, and falls silent. No fuel. Not that it would matter: no horn made could carry against this gale.]] },
    { id = "barometer", at = "hall", label = "Tap the barometer", once = false,
      text = [[You tap the glass. The needle gives a shiver and sinks another sullen hair's breadth. It has gone past STORMY into the unlabelled part of the dial, where somebody has added, in pencil, "Lord help us."]] },
}

D.hints = {
    { flags = { tower_open = false, dug = false }, hasnot = { "spade" },
      text = "The tower door is locked. The keeper's logbook (in the parlour, in the cottage) says where the key is kept. You will need something to dig with." },
    { flags = { tower_open = false, dug = false }, has = { "spade" },
      text = "Pell's headstone in the graveyard, west of the cliff path. The turf there is soft." },
    { flags = { tower_open = false, dug = true }, text = "You have the key. Take it to the tower door in the yard." },
    { flags = { range_lit = false }, text = "The kitchen range is cold. You need something dry to burn (the shingle beach, west of the landing steps) and something to strike a light (the kitchen)." },
    { flags = { lantern_lit = false }, text = "Light the storm lantern (from the hall) at the glowing range in the kitchen." },
    { flags = { rope_tied = false }, text = "The keeper went down the cut stair at Windy Ledge. The old rope is rotten. Bring a good rope from the boathouse and tie it to the iron ring." },
    { flags = { chest_open = false }, text = "The sea chest in the Smugglers' Hollow holds the spare crank. The combination is a year that is written on the tower. Read the plaque in the yard." },
    { flags = { uncle_rescued = false }, text = "Your uncle needs warmth (a blanket from his bedroom) and a drink (the pantry has a flask) before he can climb. Then ask him to leave the cave." },
    { flags = { spigot_free = false }, text = "The oil store, down the steps from the tower foot, has a seized spigot. A spanner would help (the fog-signal house)." },
    { hasnot = { "oil_full" }, flags = { oil_in = false }, text = "You need something to carry oil in. The root cellar under the kitchen has a can." },
    { flags = { oil_in = false }, text = "Carry the full oil can up the tower to the lantern room." },
    { flags = { mantle_fitted = false }, text = "The burner needs a mantle. Try the attic trunk." },
    { flags = { clock_wound = false }, text = "The brass crank fits the winding square in the watch room, below the lantern room." },
    { flags = { lamp_lit = false }, text = "Light the lamp in the lantern room, using the lit storm lantern." },
    { flags = { lamp_lit = true }, text = "Release the lens brake in the lantern room." },
}

D.endings = {
    keepers_light = {
        title = "The Keeper's Light", points = 7, rank = true,
        text = [[The brake comes off with a clack, and for a heartbeat nothing happens. Then the lens begins to turn, ponderous at first, then smoothly, floating on its bed of mercury. The first beam sweeps out across the water and lights the foam like a slap of white paint. A pause. Another. Another. Three flashes, and then the dark, and then three again.

Behind you a scrape and a laboured breathing. Tobias has dragged himself up all one hundred and nine stairs on his hands and his one good foot, against every instruction you gave. He hauls himself onto the stool beside the lens and sits there with the flashes turning on his face.

"Skerry Light," he says. "Three every twenty seconds. Not a second late."

Far out, a ship's lamps swing in a long, slow arc away from the rocks, and settle into the channel. The Marigold's whistle comes thinly through the gale, three long blasts: thanks, and goodnight.

At first light Pike's boat comes round the headland, and Pike himself is sitting in the bow with his mouth open. The Commissioners will write letters. The harbour will send a telegram. But for tonight the Light is lit, the keeper is home, and the sea has been politely informed that it may not have either.]],
    },
    lone_keeper = {
        title = "A Light Without a Keeper", points = 0, rank = true,
        text = [[The brake comes off with a clack, and the lens begins to turn. The first beam sweeps out across the water. Then another, and another: three flashes, then the dark, then three again.

Far out, the ship's lights swing away from the rocks and settle into the channel. The Marigold's whistle comes thinly through the gale: three long blasts, thanks, and goodnight. You sit down on the cold iron floor, all at once, and laugh until your ribs hurt.

You are alone in the Light, though. The cottage was empty. The logbook ended in the middle of a sentence. When Pike's boat comes round the headland at dawn, the two of you search the island from end to end, and it is the lifeboat men, three hours later, who hear a faint, furious voice from the foot of the cut stair. Tobias has spent a freezing, hungry, extremely angry night in the cave, with a broken ankle and the rising tide an arm's length away.

He lives. He never lets you forget that you left him down there. But the Light is lit, and for that he forgives you, mostly.]],
    },
    small_light = {
        title = "A Small Light", points = 0, rank = true,
        text = [[The flare goes up with a roar and a sheet of red light that paints the waves the colour of blood. You hold it high and shout, though nobody could hear you, and the ship's lights wheel. A siren moans. Her bow swings out, away from the island, and slowly, slowly, she stands off into the deep water.

Hands haul you aboard from the dinghy, three of them, big and smelling of tobacco. The Marigold's captain stares at you in your enormous coat, a child in a dead man's oilskin. "You rowed out in this?" he says. "To warn us? What in God's name is wrong with the Light?"

You don't know. You are shaking too hard to answer. Skerry stays dark that night, and you have saved a ship and a hundred and forty souls with three red flares and a boat. But at dawn, when the lifeboat men search the island, they find your uncle in the cave under the cliff, and the Light, forever afterward, is a little less perfect than it was.]],
    },
    false_harbour = {
        title = "False Harbour", points = 0, rank = true,
        text = [[The ship's bow comes around slowly, as if the helmsman were not quite sure. Then, steady as a compass, she settles on the single white eye of your lamp and begins to come in.

You understand a few seconds too late what you have done. The lamp is bright and fixed, and from the sea it looks exactly like the harbour lights of Port Dunmore, which lie beyond the point, in deep water. The captain thinks he has found his port. He is not looking for the rocks. By the time you are at the gallery rail, shouting into the wind, the whistle is screaming, but the Marigold is a moving wall of lights and she is coming in fast.

There is a long, grinding sound that you will hear in dreams.

The lifeboat gets most of them off. Not all. And the Light you lit, so brightly, so wrongly, is the first thing they ask about at the inquiry.]],
    },
    morning = {
        title = "The Morning After", points = 0,
        text = [[You wake to gulls, a thin grey light in the skylight, and a fist hammering on the cottage door. Pike's face is the colour of porridge.

"The Marigold," he says. "She went onto the Skerry rocks in the night. You didn't see her? She was lit up like a Christmas tree. We heard the whistle from the harbour, all night long, and no Light."

The lifeboat has saved most of them. Not all. You stand in the yard with the grey sea creeping back from the ruined rocks and look up at the tower, tall and white and utterly dark, and it is a long time before you can look away.

The island has a lot of work for a keeper. There is no one left to do it.]],
    },
    causeway = {
        title = "The Causeway", points = 0,
        text = [[The cold is not what surprises you. What surprises you is how quiet it is under the water, once the roaring stops, and how the lights of the shore turn slowly above you, and how little there is to be done about it.

At first light Pike finds the causeway dry, and quite empty.]],
    },
}

-- score thresholds for the rank line on the ending screen
D.ranks = {
    { 95, "Master of the Light" },
    { 80, "Head Keeper" },
    { 60, "Principal Keeper" },
    { 40, "Assistant Keeper" },
    { 20, "Lamp Trimmer" },
    { 0, "Landlubber" },
}

return D
