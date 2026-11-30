-- Static data of the A-Life offline simulation: smart terrains (nodes), the node graph,
-- factions, relations, squad types, caps, quest locks and constants.
-- Plain Lua tables only; no openmw.* modules. Module (b) may overwrite template levels
-- (`templates[id].level`) with values read from the loaded records before `Sim.new`.
-- Every value marked PLACEHOLDER is a tuning hypothesis until a playtest confirms it.
-- Names of cells, records and quests were read from Morrowind.esm (2026-11-30).

local D = {}

D.version = 1

D.factions = { 'LEG', 'RED', 'HLA', 'TEL', 'TMP', 'ASH', 'CAM', 'SMG', 'SLV', 'BAN', 'SIX', 'WLD', 'CAR' }

D.constants = {
    tickHours = 1, -- PLACEHOLDER
    catchupTicks = 72, -- PLACEHOLDER; hours beyond this only advance the respawn timer
    hoursPerCell = 1.0, -- PLACEHOLDER; travel time of a land edge per grid cell
    seaHoursPerCell = 0.5, -- PLACEHOLDER
    maxHops = 8, -- PLACEHOLDER
    -- capture 2.5 (was 2): at storyLevel 0 bandits, smugglers and the Tong take an unprotected node
    -- about twice per 500 game hours (diagnostic test 14); 3 gave 5 changes, 2 gave 0.3. PLACEHOLDER
    goalBase = { patrol = 3, trade = 4, hunt = 3, migrate = 2, ambush = 3, raid = 2, capture = 2.5, garrison = 1, expand = 2 },
    weightDistance = 0.5, -- PLACEHOLDER
    weightOwner = 1.5, -- PLACEHOLDER
    -- Hours a squad stays at its goal node; -1 = until re-goaled at random (garrisonRegoalChance per hour).
    dwell = { patrol = 2, trade = 6, hunt = 4, migrate = 4, raid = 2, capture = -1, expand = -1, ambush = 0, garrison = -1 }, -- PLACEHOLDER
    garrisonRegoalChance = 0.05, -- PLACEHOLDER
    ambushWait = { 6, 12 }, -- PLACEHOLDER; hours waited at the middle of the edge
    encounterProgress = 0.25,
    powerNpc = 1.0, -- PLACEHOLDER
    powerCreature = 0.8, -- PLACEHOLDER
    gamma = 1.5, -- PLACEHOLDER
    loserMinShare = 0.6, -- PLACEHOLDER
    winnerLossFactor = 0.5, -- PLACEHOLDER
    fleeBelow = 0.35, -- PLACEHOLDER
    fleeChance = 0.5, -- PLACEHOLDER
    captureHours = 12, -- PLACEHOLDER
    respawnHours = 24, -- PLACEHOLDER
    seedShare = 0.6,
    globalCap = { low = 30, medium = 60, high = 90 }, -- PLACEHOLDER
    -- Faction cap = round(globalCap * share), at least 1; the global cap is enforced on top.
    factionShare = {
        LEG = 0.12, RED = 0.08, HLA = 0.04, TEL = 0.06, TMP = 0.08, ASH = 0.08, CAM = 0.05,
        SMG = 0.05, SLV = 0.03, BAN = 0.12, SIX = 0.12, WLD = 0.12, CAR = 0.05,
    }, -- PLACEHOLDER
    sixCapBonus = 1.5, -- storyLevel >= 2
    sixRaidHops = { [0] = 2, [1] = 2, [2] = 4, [3] = 4 }, -- PLACEHOLDER below level 2
    sixExpandHops = 2,
    emissionLossShare = 0.5, -- PLACEHOLDER; rounded up
    nodeRingRadius = 600, -- PLACEHOLDER; offset of a squad around its node anchor
    cellSize = 8192,
}

-- Relations between A-Life factions (spec 2.3). Row = attacker, column = target.
-- -2 attack on sight; -1 attack only with goal raid, ambush or hunt; 0 neutral; +1 allied.
local REL_COLS = D.factions
local REL_ROWS = {
    --          LEG RED HLA TEL TMP ASH CAM SMG SLV BAN SIX WLD CAR
    LEG = {      1,  0,  1,  0,  0,  0, -1, -2,  0, -2, -2, -1,  1 },
    RED = {      0,  1,  0,  0,  1,  0, -1, -1,  0, -2, -2, -1,  1 },
    HLA = {      1,  0,  1,  0,  0,  0,  0,  0,  0, -2, -2, -1,  1 },
    TEL = {      0,  0,  0,  1,  0,  0,  0,  0,  1, -2, -2, -1,  0 },
    TMP = {      0,  1,  0,  0,  1,  0, -1, -1, -1, -2, -2, -1,  1 },
    ASH = {      0,  0,  0,  0,  0,  1,  0,  0, -1, -2, -2, -1,  0 },
    CAM = {     -1, -1,  0,  0, -1,  0,  1,  0,  0,  0, -2, -2, -1 },
    SMG = {     -2, -1,  0,  0, -1,  0,  0,  1,  0,  0, -2, -2,  0 },
    SLV = {      0,  0,  0,  1, -1, -1,  0,  0,  1, -2, -2, -2,  0 },
    BAN = {     -2, -2, -2, -2, -2, -2,  0,  0, -2,  1, -2, -2, -1 },
    SIX = {     -2, -2, -2, -2, -2, -2, -2, -2, -2, -2,  1,  0, -2 },
    WLD = {     -1, -1, -1, -1, -1, -1, -2, -2, -2, -2,  0,  0, -2 },
    CAR = {      1,  1,  1,  0,  1,  0,  0,  0,  0,  0, -2,  0,  1 },
}
D.relations = {}
for row, values in pairs(REL_ROWS) do
    D.relations[row] = {}
    for i, col in ipairs(REL_COLS) do D.relations[row][col] = values[i] end
end

-- Camonna Tong spares a caravan while its Hlaalu escort is alive (lore: the Tong is
-- Hlaalu's muscle and does not rob Hlaalu business). Attacker faction -> escort record.
D.spareEscorted = { CAM = 'hlaalu guard' }

-- Hostility of A-Life factions to the player by the player's vanilla faction membership.
-- Input: player ranks by faction id (types.NPC.getFactionRank: 1 = lowest rank, 0 = not a member).
-- Rule: a member of a faction listed in `own` gets +1 from that A-Life faction; otherwise every
-- membership with a cell gives that stance (a cell {v, minRank} applies only from that rank),
-- and the most hostile stance among them wins; with no matching cell the base stance stays.
-- Scale as D.relations. Faction ids are lower case, as in core.factions.records.
D.playerOwnFaction = {
    LEG = 'imperial legion', RED = 'redoran', HLA = 'hlaalu', TEL = 'telvanni', TMP = 'temple',
    ASH = 'ashlanders', CAM = 'camonna tong', SIX = 'sixth house',
}
D.playerFactions = {
    'imperial legion', 'redoran', 'hlaalu', 'telvanni', 'temple', 'ashlanders', 'camonna tong',
    'thieves guild', 'fighters guild', 'mages guild', 'imperial cult', 'morag tong', 'blades',
    'imperial knights', 'census and excise', 'twin lamps', 'talos cult',
    'clan aundae', 'clan berne', 'clan quarra', 'sixth house',
}
D.playerHostility = {
    LEG = { base = 0, cells = {
        ['blades'] = 1, -- the Blades are the Emperor's agents; the Legion backs them
        ['imperial cult'] = 1, -- Imperial Cult chapels serve the Legion forts
        ['imperial knights'] = 1, -- Imperial order of knighthood
        ['census and excise'] = 1, -- Imperial administration the Legion guards
    } },
    RED = { base = 0, cells = {
        ['temple'] = 1, -- Redoran is the Temple's most devout Great House
    } },
    HLA = { base = 0, cells = {
        ['imperial legion'] = 1, -- Hlaalu is the pro-Imperial Great House
    } },
    TEL = { base = 0, cells = {
        ['mages guild'] = -1, -- Telvanni wizards see the Guild as Imperial intruders
    } },
    TMP = { base = 0, cells = {
        ['redoran'] = 1, -- Temple and Redoran stand together (spec 2.3)
        ['clan aundae'] = -2, -- Ordinators destroy vampires on sight
        ['clan berne'] = -2,
        ['clan quarra'] = -2,
        ['sixth house'] = -2, -- Dagoth Ur's cult is the Temple's enemy
    } },
    ASH = { base = 0, cells = {} }, -- Ashlanders ignore outlander politics; own clan only
    CAM = { base = -2, cells = { -- "Morrowind for the Dunmer": the Tong attacks outsiders
        ['hlaalu'] = { 0, 4 }, -- the Tong spares Hlaalu from rank Lawman (4) up
        ['thieves guild'] = -2, -- the Tong wars on the Thieves Guild in Balmora
    } },
    SMG = { base = -1, cells = {
        ['imperial legion'] = -2, -- smugglers fight Imperial soldiers on sight
        ['census and excise'] = -2, -- the customs office hunts smugglers
        ['thieves guild'] = 0, -- fellow criminals, buyers of contraband
        ['camonna tong'] = 0, -- the Tong runs part of the smuggling trade
    } },
    SLV = { base = 0, cells = {
        ['telvanni'] = 1, -- Telvanni are the main buyers of slaves
        ['temple'] = -1, -- spec 2.3: slavers ambush the Temple
        ['twin lamps'] = -2, -- abolitionists who free slaves
    } },
    BAN = { base = -2, cells = {
        ['camonna tong'] = 0, -- spec 2.3: bandits and the Tong leave each other alone
    } },
    SIX = { base = -2, cells = {} }, -- Dagoth Ur's servants attack everyone
    WLD = { base = -1, cells = {} }, -- beasts ignore factions; predators attack when hunting
    CAR = { base = 0, cells = {
        ['imperial legion'] = 1, -- caravans welcome Legion, Redoran, Hlaalu and Temple escorts
        ['redoran'] = 1,
        ['hlaalu'] = 1,
        ['temple'] = 1,
    } },
}

-- Smart terrains (spec 2.1). Anchor = median position of the cell's references with z > 0.
-- Module (b) snaps the anchor to the navmesh before it spawns actors.
D.nodes = {
    { id = 'seyda_neen', cell = "Seyda Neen", gx = -2, gy = -9, region = 'Bitter Coast', type = 'town', owner = 'LEG', cap = 2, protected = true, x = -11038, y = -70368, z = 243 },
    { id = 'balmora', cell = "Balmora", gx = -2, gy = -2, region = 'West Gash', type = 'town', owner = 'HLA', cap = 3, protected = true, x = -15168, y = -13291, z = 620 },
    { id = 'caldera', cell = "Caldera", gx = -2, gy = 2, region = 'West Gash', type = 'town', owner = 'LEG', cap = 2, protected = true, x = -10700, y = 19628, z = 1653 },
    { id = 'pelagiad', cell = "Pelagiad", gx = 0, gy = -7, region = 'Ascadian Isles', type = 'town', owner = 'LEG', cap = 2, protected = true, x = 2802, y = -55935, z = 1585 },
    { id = 'suran', cell = "Suran", gx = 6, gy = -6, region = 'Ascadian Isles', type = 'town', owner = 'HLA', cap = 2, protected = true, x = 53383, y = -46645, z = 544 },
    { id = 'vivec', cell = "Vivec, Foreign Quarter", gx = 4, gy = -10, region = 'Ascadian Isles', type = 'town', owner = 'TMP', cap = 3, protected = true, x = 35603, y = -74917, z = 192 },
    { id = 'ebonheart', cell = "Ebonheart", gx = 2, gy = -13, region = 'Ascadian Isles', type = 'town', owner = 'LEG', cap = 2, protected = true, x = 18740, y = -101930, z = 337 },
    { id = 'ald_ruhn', cell = "Ald-ruhn", gx = -2, gy = 7, region = 'Ashlands', type = 'town', owner = 'RED', cap = 3, protected = true, x = -12330, y = 58074, z = 2669 },
    { id = 'maar_gan', cell = "Maar Gan", gx = -3, gy = 12, region = 'Ashlands', type = 'town', owner = 'RED', cap = 2, protected = true, x = -21250, y = 102568, z = 2219 },
    { id = 'gnisis', cell = "Gnisis", gx = -10, gy = 11, region = 'West Gash', type = 'town', owner = 'LEG', cap = 2, protected = true, x = -77262, y = 93044, z = 1187 },
    { id = 'khuul', cell = "Khuul", gx = -9, gy = 17, region = 'West Gash', type = 'town', owner = 'LEG', cap = 1, protected = true, x = -68839, y = 140832, z = 176 },
    { id = 'ald_velothi', cell = "Ald Velothi", gx = -11, gy = 15, region = 'West Gash', type = 'town', owner = 'RED', cap = 1, protected = true, x = -86880, y = 127089, z = 351 },
    { id = 'dagon_fel', cell = "Dagon Fel", gx = 7, gy = 22, region = 'Sheogorad', type = 'town', owner = 'SMG', cap = 1, protected = true, x = 61152, y = 182490, z = 426 },
    { id = 'vos', cell = "Vos", gx = 11, gy = 14, region = 'Grazelands', type = 'town', owner = 'TEL', cap = 2, protected = true, x = 94524, y = 116970, z = 1569 },
    { id = 'tel_mora', cell = "Tel Mora", gx = 13, gy = 14, region = "Azura's Coast", type = 'town', owner = 'TEL', cap = 2, protected = true, x = 108358, y = 118486, z = 507 },
    { id = 'sadrith_mora', cell = "Sadrith Mora", gx = 18, gy = 4, region = "Azura's Coast", type = 'town', owner = 'TEL', cap = 3, protected = true, x = 149442, y = 38130, z = 1175 },
    { id = 'tel_aruhn', cell = "Tel Aruhn", gx = 15, gy = 5, region = "Azura's Coast", type = 'town', owner = 'TEL', cap = 2, protected = true, x = 125740, y = 46719, z = 997 },
    { id = 'tel_branora', cell = "Tel Branora", gx = 15, gy = -13, region = "Azura's Coast", type = 'town', owner = 'TEL', cap = 1, protected = true, x = 126323, y = -102891, z = 802 },
    { id = 'molag_mar', cell = "Molag Mar", gx = 13, gy = -8, region = 'Molag Amur', type = 'town', owner = 'TMP', cap = 2, protected = true, x = 110651, y = -61961, z = 2048 },
    { id = 'hla_oad', cell = "Hla Oad", gx = -6, gy = -5, region = 'Bitter Coast', type = 'town', owner = 'SMG', cap = 1, protected = true, x = -46737, y = -37784, z = 191 },
    { id = 'gnaar_mok', cell = "Gnaar Mok", gx = -8, gy = 3, region = 'Bitter Coast', type = 'town', owner = 'HLA', cap = 1, protected = true, x = -60905, y = 27852, z = 192 },
    { id = 'moonmoth_fort', cell = "Moonmoth Legion Fort", gx = -1, gy = -3, region = 'West Gash', type = 'fort', owner = 'LEG', cap = 2, protected = true, x = -4688, y = -18901, z = 1344 },
    { id = 'buckmoth_fort', cell = "Buckmoth Legion Fort", gx = -2, gy = 5, region = 'Ashlands', type = 'fort', owner = 'LEG', cap = 2, protected = true, x = -12640, y = 43534, z = 2570 },
    { id = 'ghostgate', cell = "Ghostgate", gx = 2, gy = 4, region = 'Ashlands', type = 'fort', owner = 'TMP', cap = 3, protected = true, x = 20736, y = 37255, z = 1792 },
    { id = 'wolverine_hall', cell = "Wolverine Hall", gx = 18, gy = 3, region = "Azura's Coast", type = 'fort', owner = 'LEG', cap = 1, protected = true, x = 149536, y = 29393, z = 810 },
    { id = 'urshilaku_camp', cell = "Urshilaku Camp", gx = -4, gy = 18, region = 'Ashlands', type = 'camp', owner = 'ASH', cap = 2, protected = true, x = -27419, y = 149939, z = 927 },
    { id = 'ahemmusa_camp', cell = "Ahemmusa Camp", gx = 11, gy = 16, region = "Azura's Coast", type = 'camp', owner = 'ASH', cap = 2, protected = true, x = 95129, y = 135051, z = 928 },
    { id = 'zainab_camp', cell = "Zainab Camp", gx = 9, gy = 10, region = 'Grazelands', type = 'camp', owner = 'ASH', cap = 2, protected = true, x = 77073, y = 85090, z = 988 },
    { id = 'erabenimsun_camp', cell = "Erabenimsun Camp", gx = 13, gy = -1, region = 'Molag Amur', type = 'camp', owner = 'ASH', cap = 2, protected = true, x = 109474, y = -3146, z = 658 },
    { id = 'kogoruhn', cell = "Kogoruhn", gx = 0, gy = 14, region = 'Ashlands', type = 'stronghold', owner = 'SIX', cap = 2, protected = true, x = 3716, y = 118029, z = 1333 },
    { id = 'uvirith_grave', cell = "Uvirith's Grave", gx = 10, gy = 1, region = 'Molag Amur', type = 'stronghold', owner = 'TEL', cap = 1, protected = true, x = 87776, y = 10102, z = 2126 },
    { id = 'arvel_plantation', cell = "Arvel Plantation", gx = 2, gy = -6, region = 'Ascadian Isles', type = 'plantation', owner = 'SLV', cap = 1, protected = true, x = 20821, y = -46324, z = 697 },
    { id = 'hlormaren', cell = "Hlormaren", gx = -6, gy = -1, region = 'Bitter Coast', type = 'stronghold', owner = 'BAN', cap = 2, protected = false, x = -45499, y = -3531, z = 1702 },
    { id = 'andasreth', cell = "Andasreth", gx = -9, gy = 5, region = 'West Gash', type = 'stronghold', owner = 'BAN', cap = 2, protected = false, x = -67654, y = 41565, z = 359 },
    { id = 'berandas', cell = "Berandas", gx = -10, gy = 9, region = 'West Gash', type = 'stronghold', owner = 'BAN', cap = 2, protected = false, x = -77868, y = 78195, z = 1702 },
    { id = 'falasmaryon', cell = "Falasmaryon", gx = -2, gy = 15, region = 'Ashlands', type = 'stronghold', owner = 'BAN', cap = 2, protected = false, x = -12265, y = 126701, z = 1435 },
    { id = 'valenvaryon', cell = "Valenvaryon", gx = -1, gy = 18, region = 'Ashlands', type = 'stronghold', owner = 'ASH', cap = 1, protected = false, x = -5632, y = 152225, z = 2386 },
    { id = 'marandus', cell = "Marandus", gx = 4, gy = -3, region = 'Molag Amur', type = 'stronghold', owner = 'CAM', cap = 2, protected = false, x = 37382, y = -19649, z = 1083 },
    { id = 'telasero', cell = "Telasero", gx = 9, gy = -7, region = 'Molag Amur', type = 'stronghold', owner = 'SIX', cap = 2, protected = false, x = 77279, y = -50887, z = 1030 },
    { id = 'falensarano', cell = "Falensarano", gx = 9, gy = 6, region = 'Grazelands', type = 'stronghold', owner = 'BAN', cap = 2, protected = false, x = 77336, y = 52863, z = 1169 },
    { id = 'khartag_point', cell = "Khartag Point", gx = -9, gy = 4, region = 'Bitter Coast', type = 'stronghold', owner = 'SMG', cap = 2, protected = false, x = -67279, y = 35219, z = 108 },
    { id = 'odai_plateau', cell = "Odai Plateau", gx = -5, gy = -5, region = 'Bitter Coast', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = -35878, y = -36472, z = 1893 },
    { id = 'nchuleftingth', cell = "Nchuleftingth", gx = 10, gy = -3, region = 'Molag Amur', type = 'stronghold', owner = 'BAN', cap = 1, protected = false, x = 86820, y = -19924, z = 1616 },
    { id = 'zergonipal', cell = "Zergonipal", gx = 5, gy = 15, region = 'Ashlands', type = 'stronghold', owner = 'BAN', cap = 1, protected = false, x = 45012, y = 127073, z = 928 },
    { id = 'ald_sotha', cell = "Ald Sotha", gx = 6, gy = -9, region = 'Ascadian Isles', type = 'stronghold', owner = 'BAN', cap = 1, protected = false, x = 54478, y = -70780, z = 890 },
    { id = 'mount_kand', cell = "Mount Kand", gx = 11, gy = -5, region = 'Molag Amur', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = 94819, y = -36491, z = 6545 },
    { id = 'wild_molag_amur', cell = "(unnamed)", gx = 7, gy = -1, region = 'Molag Amur', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = 62801, y = -3835, z = 1160 },
    { id = 'wild_ashlands_ne', cell = "(unnamed)", gx = 7, gy = 11, region = 'Ashlands', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = 58811, y = 93452, z = 951 },
    { id = 'wild_ashlands_east', cell = "(unnamed)", gx = 5, gy = 4, region = 'Ashlands', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = 43028, y = 38753, z = 1000 },
    { id = 'wild_west_gash', cell = "(unnamed)", gx = -6, gy = 9, region = 'West Gash', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = -43682, y = 79952, z = 2705 },
    { id = 'wild_ascadian', cell = "(unnamed)", gx = 3, gy = -8, region = 'Ascadian Isles', type = 'wild', owner = 'WLD', cap = 2, protected = false, x = 27744, y = -63041, z = 901 },
    { id = 'dagoth_ur', cell = "Dagoth Ur", gx = 2, gy = 8, region = 'Red Mountain', type = 'blight', owner = 'SIX', cap = 3, protected = true, x = 19798, y = 69419, z = 12726 },
    { id = 'odrosal', cell = "Odrosal", gx = 3, gy = 7, region = 'Red Mountain', type = 'blight', owner = 'SIX', cap = 2, protected = true, x = 28772, y = 61167, z = 11106 },
    { id = 'tureynulal', cell = "Tureynulal", gx = 4, gy = 9, region = 'Red Mountain', type = 'blight', owner = 'SIX', cap = 2, protected = true, x = 36168, y = 76118, z = 14280 },
    { id = 'vemynal', cell = "Vemynal", gx = 0, gy = 10, region = 'Red Mountain', type = 'blight', owner = 'SIX', cap = 2, protected = true, x = 3634, y = 88298, z = 9800 },
}

-- Node graph (spec 2.5), generated once on 2026-11-30 and kept here so that a content change
-- cannot silently change the graph: every node is joined to its 3 nearest nodes (grid distance,
-- ties broken by node id) when the distance is at most 7 cells. `d` = grid distance in cells.
-- fence = exactly 1 Red Mountain endpoint; sea = boat route (never online).
D.edges = {
    { a = 'ahemmusa_camp', b = 'tel_mora', d = 2.828 },
    { a = 'ahemmusa_camp', b = 'vos', d = 2.000 },
    { a = 'ahemmusa_camp', b = 'zergonipal', d = 6.083 },
    { a = 'ald_ruhn', b = 'buckmoth_fort', d = 2.000 },
    { a = 'ald_ruhn', b = 'dagoth_ur', d = 4.123, fence = true },
    { a = 'ald_ruhn', b = 'vemynal', d = 3.606, fence = true },
    { a = 'ald_ruhn', b = 'wild_west_gash', d = 4.472 },
    { a = 'ald_sotha', b = 'ebonheart', d = 5.657 },
    { a = 'ald_sotha', b = 'suran', d = 3.000 },
    { a = 'ald_sotha', b = 'telasero', d = 3.606 },
    { a = 'ald_sotha', b = 'vivec', d = 2.236 },
    { a = 'ald_sotha', b = 'wild_ascadian', d = 3.162 },
    { a = 'ald_velothi', b = 'berandas', d = 6.083 },
    { a = 'ald_velothi', b = 'gnisis', d = 4.123 },
    { a = 'ald_velothi', b = 'khuul', d = 2.828 },
    { a = 'andasreth', b = 'berandas', d = 4.123 },
    { a = 'andasreth', b = 'gnaar_mok', d = 2.236 },
    { a = 'andasreth', b = 'khartag_point', d = 1.000 },
    { a = 'arvel_plantation', b = 'marandus', d = 3.606 },
    { a = 'arvel_plantation', b = 'moonmoth_fort', d = 4.243 },
    { a = 'arvel_plantation', b = 'pelagiad', d = 2.236 },
    { a = 'arvel_plantation', b = 'seyda_neen', d = 5.000 },
    { a = 'arvel_plantation', b = 'wild_ascadian', d = 2.236 },
    { a = 'balmora', b = 'caldera', d = 4.000 },
    { a = 'balmora', b = 'hla_oad', d = 5.000 },
    { a = 'balmora', b = 'hlormaren', d = 4.123 },
    { a = 'balmora', b = 'moonmoth_fort', d = 1.414 },
    { a = 'balmora', b = 'odai_plateau', d = 4.243 },
    { a = 'berandas', b = 'gnisis', d = 2.000 },
    { a = 'berandas', b = 'khartag_point', d = 5.099 },
    { a = 'berandas', b = 'wild_west_gash', d = 4.000 },
    { a = 'buckmoth_fort', b = 'caldera', d = 3.000 },
    { a = 'buckmoth_fort', b = 'ghostgate', d = 4.123 },
    { a = 'caldera', b = 'ghostgate', d = 4.472 },
    { a = 'dagoth_ur', b = 'ghostgate', d = 4.000, fence = true },
    { a = 'dagoth_ur', b = 'odrosal', d = 1.414 },
    { a = 'dagoth_ur', b = 'tureynulal', d = 2.236 },
    { a = 'dagoth_ur', b = 'vemynal', d = 2.828 },
    { a = 'ebonheart', b = 'vivec', d = 3.606 },
    { a = 'ebonheart', b = 'wild_ascadian', d = 5.099 },
    { a = 'erabenimsun_camp', b = 'mount_kand', d = 4.472 },
    { a = 'erabenimsun_camp', b = 'nchuleftingth', d = 3.606 },
    { a = 'erabenimsun_camp', b = 'uvirith_grave', d = 3.606 },
    { a = 'erabenimsun_camp', b = 'wolverine_hall', d = 6.403 },
    { a = 'falasmaryon', b = 'kogoruhn', d = 2.236 },
    { a = 'falasmaryon', b = 'maar_gan', d = 3.162 },
    { a = 'falasmaryon', b = 'urshilaku_camp', d = 3.606 },
    { a = 'falasmaryon', b = 'valenvaryon', d = 3.162 },
    { a = 'falensarano', b = 'tel_aruhn', d = 6.083 },
    { a = 'falensarano', b = 'uvirith_grave', d = 5.099 },
    { a = 'falensarano', b = 'wild_ashlands_east', d = 4.472 },
    { a = 'falensarano', b = 'zainab_camp', d = 4.000 },
    { a = 'ghostgate', b = 'odrosal', d = 3.162, fence = true },
    { a = 'ghostgate', b = 'wild_ashlands_east', d = 3.000 },
    { a = 'gnaar_mok', b = 'hlormaren', d = 4.472 },
    { a = 'gnaar_mok', b = 'khartag_point', d = 1.414 },
    { a = 'gnisis', b = 'khuul', d = 6.083 },
    { a = 'gnisis', b = 'wild_west_gash', d = 4.472 },
    { a = 'hla_oad', b = 'hlormaren', d = 4.000 },
    { a = 'hla_oad', b = 'odai_plateau', d = 1.000 },
    { a = 'hlormaren', b = 'odai_plateau', d = 4.123 },
    { a = 'khuul', b = 'urshilaku_camp', d = 5.099 },
    { a = 'kogoruhn', b = 'maar_gan', d = 3.606 },
    { a = 'kogoruhn', b = 'valenvaryon', d = 4.123 },
    { a = 'kogoruhn', b = 'vemynal', d = 4.000, fence = true },
    { a = 'kogoruhn', b = 'zergonipal', d = 5.099 },
    { a = 'maar_gan', b = 'vemynal', d = 3.606, fence = true },
    { a = 'maar_gan', b = 'wild_west_gash', d = 4.243 },
    { a = 'marandus', b = 'suran', d = 3.606 },
    { a = 'marandus', b = 'wild_molag_amur', d = 3.606 },
    { a = 'molag_mar', b = 'mount_kand', d = 3.606 },
    { a = 'molag_mar', b = 'tel_branora', d = 5.385 },
    { a = 'molag_mar', b = 'telasero', d = 4.123 },
    { a = 'moonmoth_fort', b = 'pelagiad', d = 4.123 },
    { a = 'mount_kand', b = 'nchuleftingth', d = 2.236 },
    { a = 'mount_kand', b = 'telasero', d = 2.828 },
    { a = 'nchuleftingth', b = 'uvirith_grave', d = 4.000 },
    { a = 'nchuleftingth', b = 'wild_molag_amur', d = 3.606 },
    { a = 'odai_plateau', b = 'seyda_neen', d = 5.000 },
    { a = 'odrosal', b = 'tureynulal', d = 2.236 },
    { a = 'odrosal', b = 'wild_ashlands_east', d = 3.606, fence = true },
    { a = 'pelagiad', b = 'seyda_neen', d = 2.828 },
    { a = 'pelagiad', b = 'wild_ascadian', d = 3.162 },
    { a = 'sadrith_mora', b = 'tel_aruhn', d = 3.162 },
    { a = 'sadrith_mora', b = 'wolverine_hall', d = 1.000 },
    { a = 'suran', b = 'telasero', d = 3.162 },
    { a = 'tel_aruhn', b = 'wolverine_hall', d = 3.606 },
    { a = 'tel_mora', b = 'vos', d = 2.000 },
    { a = 'tel_mora', b = 'zainab_camp', d = 5.657 },
    { a = 'tureynulal', b = 'wild_ashlands_ne', d = 3.606, fence = true },
    { a = 'urshilaku_camp', b = 'valenvaryon', d = 3.000 },
    { a = 'uvirith_grave', b = 'wild_molag_amur', d = 3.606 },
    { a = 'vivec', b = 'wild_ascadian', d = 2.236 },
    { a = 'vos', b = 'zainab_camp', d = 4.472 },
    { a = 'wild_ashlands_ne', b = 'zainab_camp', d = 2.236 },
    { a = 'wild_ashlands_ne', b = 'zergonipal', d = 4.472 },
    { a = 'dagon_fel', b = 'khuul', d = 16.763, sea = true },
    { a = 'dagon_fel', b = 'tel_mora', d = 10.000, sea = true },
}

-- Member templates: record id -> level (from Morrowind.esm; module (b) may overwrite) and kind.
-- Q4: none is essential; none carries an mwscript except the disease scripts listed below.
D.templates = {
    ['imperial guard'] = { level = 20 },
    ['imperial archer'] = { level = 20 },
    ['redoran guard male'] = { level = 20 },
    ['redoran guard female'] = { level = 20 },
    ['redoran guard shooter'] = { level = 20 },
    ['ordinator wander'] = { level = 20 },
    ['buoyant armiger_wander'] = { level = 15 },
    ['hlaalu guard'] = { level = 20 },
    ['telvanni guard'] = { level = 20 },
    ['telvanni sharpshooter'] = { level = 18 },
    ['a shady smuggler'] = { level = 3 },
    ['a smuggler boss'] = { level = 7 },
    ['guar_pack'] = { level = 3, creature = true },
    ['ash_zombie'] = { level = 8, creature = true },
    ['ash_slave'] = { level = 5, creature = true },
    ['ash_ghoul'] = { level = 15, creature = true },
    ['dreamer guard'] = { level = 3 },
    ['corprus_stalker'] = { level = 5, creature = true },
    ['corprus_lame'] = { level = 8, creature = true },
    ['guar'] = { level = 3, creature = true },
    ['alit'] = { level = 3, creature = true },
    ['nix-hound'] = { level = 2, creature = true },
    ['kagouti'] = { level = 4, creature = true },
    ['cliff racer'] = { level = 4, creature = true },
    ['kagouti_blighted'] = { level = 8, creature = true },
    ['alit_blighted'] = { level = 7, creature = true },
    ['nix-hound blighted'] = { level = 6, creature = true },
    ['yakov'] = { level = 1 },
    ['zallay subaddamael'] = { level = 11 },
    ['lliram alvor'] = { level = 9 },
}

-- Vanilla disease-carrier scripts allowed on templates (Q4 exception). Each one only adds its
-- blight disease to the creature on cell change (script text in Morrowind.esm, SCPT records)
-- and holds no quest state.
D.allowedScripts = {
    diseaseAshWoe = true, -- AddSpell "ash woe blight"
    diseaseBlackHeart = true, -- AddSpell "black-heart blight"
    diseaseChanthrax = true, -- AddSpell "chanthrax blight"
}

-- Renamed drafts: module (b) creates 1 record per key (types.NPC.createRecordDraft with
-- `template` and `name`) and caches the generated id. Members use the key as recordKey.
D.drafts = {
    alife_caravaner = { name = 'Caravaner', template = 'a shady smuggler' },
    alife_ashlander_hunter = { name = 'Ashlander Hunter', template = 'zallay subaddamael' },
    alife_camonna_thug = { name = 'Camonna Tong Thug', template = 'lliram alvor' },
    alife_slaver = { name = 'Slaver', template = 'a shady smuggler' },
    alife_slave = { name = 'Slave', template = 'yakov' }, -- vanilla slave records carry slaveScript
    alife_bandit = { name = 'Bandit', template = 'a shady smuggler' },
}

-- Squad types (spec 2.4). members: list of variants; a variant is a list of groups
-- { ids, min, max } (each member picks 1 id at random). spawnAt: node types of a node owned by
-- the faction, or 'any'; anyOwner = spawns at such nodes of any owner it is not hostile to.
-- flee: may flee a fight it is likely to lose. sea / fence: may use sea / fence edges
-- (fence for SIX opens with storyLevel >= 1 instead). minStory: earliest storyLevel.
-- playerStance: stance to the player that replaces the faction value (spec 4.3).
D.squadTypes = {
    legion_patrol = { faction = 'LEG', goals = { 'patrol' }, spawnAt = { 'fort', 'town' },
        members = { { { ids = { 'imperial guard' }, min = 2, max = 3 }, { ids = { 'imperial archer' }, min = 1, max = 1 } } } },
    redoran_hunt = { faction = 'RED', goals = { 'patrol', 'hunt' }, spawnAt = { 'town' },
        members = { { { ids = { 'redoran guard male', 'redoran guard female' }, min = 2, max = 2 },
            { ids = { 'redoran guard shooter' }, min = 1, max = 1 } } } },
    ordinator_patrol = { faction = 'TMP', goals = { 'patrol' }, spawnAt = { 'any' }, fence = true,
        members = { { { ids = { 'ordinator wander' }, min = 2, max = 2 }, { ids = { 'buoyant armiger_wander' }, min = 1, max = 1 } } } },
    caravan = { faction = 'CAR', goals = { 'trade' }, spawnAt = { 'town' }, anyOwner = true, flee = true, sea = true,
        members = { { { ids = { 'guar_pack' }, min = 1, max = 2 }, { ids = { 'alife_caravaner' }, min = 1, max = 1 },
            { ids = { 'hlaalu guard' }, min = 1, max = 2 } } } },
    telvanni_escort = { faction = 'TEL', goals = { 'patrol' }, spawnAt = { 'town' }, sea = true,
        members = { { { ids = { 'telvanni guard' }, min = 2, max = 2 }, { ids = { 'telvanni sharpshooter' }, min = 1, max = 1 } } } },
    ashlander_hunt = { faction = 'ASH', goals = { 'hunt', 'patrol' }, spawnAt = { 'camp' },
        members = { { { ids = { 'alife_ashlander_hunter' }, min = 2, max = 3 } } } },
    camonna_gang = { faction = 'CAM', goals = { 'ambush', 'capture' }, spawnAt = { 'any' },
        members = { { { ids = { 'alife_camonna_thug' }, min = 3, max = 3 } } } },
    smuggler_run = { faction = 'SMG', goals = { 'trade', 'ambush', 'capture' }, spawnAt = { 'any' }, sea = true,
        members = { { { ids = { 'a shady smuggler' }, min = 2, max = 2 }, { ids = { 'a smuggler boss' }, min = 1, max = 1 } } } },
    slaver_convoy = { faction = 'SLV', goals = { 'trade' }, spawnAt = { 'any' }, flee = true, sea = true,
        members = { { { ids = { 'alife_slaver' }, min = 2, max = 2 }, { ids = { 'alife_slave' }, min = 1, max = 2 } } } },
    bandit_gang = { faction = 'BAN', goals = { 'ambush', 'raid', 'capture' }, spawnAt = { 'any' },
        members = { { { ids = { 'alife_bandit' }, min = 2, max = 4 } } } },
    sixth_house_host = { faction = 'SIX', goals = { 'garrison', 'expand', 'raid' }, spawnAt = { 'any' },
        members = { { { ids = { 'ash_zombie' }, min = 2, max = 2 }, { ids = { 'ash_slave' }, min = 1, max = 1 },
            { ids = { 'ash_ghoul' }, min = 0, max = 1 }, { ids = { 'dreamer guard' }, min = 0, max = 1 } } } },
    corprus_pack = { faction = 'SIX', goals = { 'raid', 'garrison' }, spawnAt = { 'blight' },
        members = { { { ids = { 'corprus_stalker' }, min = 1, max = 2 }, { ids = { 'corprus_lame' }, min = 1, max = 1 } } } },
    herd_grazer = { faction = 'WLD', goals = { 'migrate' }, spawnAt = { 'wild' }, flee = true, playerStance = 0,
        members = { { { ids = { 'guar' }, min = 3, max = 4 } }, { { ids = { 'alit' }, min = 2, max = 3 } } } },
    herd_predator = { faction = 'WLD', goals = { 'migrate', 'hunt' }, spawnAt = { 'wild' }, playerStance = -2,
        members = { { { ids = { 'nix-hound' }, min = 2, max = 3 } }, { { ids = { 'kagouti' }, min = 2, max = 2 } } } },
    racer_flock = { faction = 'WLD', goals = { 'migrate' }, spawnAt = { 'wild' }, playerStance = -2,
        members = { { { ids = { 'cliff racer' }, min = 2, max = 4 } } } },
    blighted_herd = { faction = 'SIX', goals = { 'migrate' }, spawnAt = { 'blight' }, minStory = 1,
        members = { { { ids = { 'kagouti_blighted', 'alit_blighted', 'nix-hound blighted' }, min = 2, max = 2 } } } },
}
-- Deterministic iteration order of squad types.
D.squadTypeOrder = {
    'legion_patrol', 'redoran_hunt', 'ordinator_patrol', 'caravan', 'telvanni_escort', 'ashlander_hunt',
    'camonna_gang', 'smuggler_run', 'slaver_convoy', 'bandit_gang', 'sixth_house_host', 'corprus_pack',
    'herd_grazer', 'herd_predator', 'racer_flock', 'blighted_herd',
}

-- Main-quest progress -> storyLevel (spec 3.7); module (b) evaluates it with types.Player.quests.
D.storyLevels = {
    { level = 1, quest = 'A2_2_6thHouse', when = 'started' },
    { level = 2, quest = 'A2_6_Incarnate', when = 'started' },
    { level = 3, quest = 'C3_DestroyDagoth', when = 'finished' },
}

-- Quest locks (spec 6, Q2): while active, no fight is resolved at the listed nodes.
-- Lock id = quest id. B7_TelvanniHort -> uvirith_grave is unverified (spec: name to verify).
D.questLocks = {
    { quest = 'B1_UnifyUrshilaku', from = 'started', to = 'finished', nodes = { 'urshilaku_camp', 'valenvaryon' } },
    { quest = 'B2_AhemmusaSafe', from = 'started', to = 'finished', nodes = { 'ahemmusa_camp' } },
    { quest = 'B3_ZainabBride', from = 'started', to = 'finished', nodes = { 'zainab_camp' } },
    { quest = 'B4_ErabenimsunKill', from = 'started', to = 'finished', nodes = { 'erabenimsun_camp' } },
    { quest = 'B7_TelvanniHort', from = 'started', to = 'finished', nodes = { 'uvirith_grave' } },
}

D.redMountainRegion = 'Red Mountain'

return D
