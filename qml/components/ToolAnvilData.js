.pragma library

// Exact Minecraft Java Edition (1.21+) Anvil & Enchantment Order Optimizer
// Implements vanilla AnvilMenu cost math + optimal memoized binary-tree DP (Cal Henderson algorithm).

var ROMAN = ["", "I", "II", "III", "IV", "V"]

function roman(lvl) {
    return (lvl >= 1 && lvl < ROMAN.length) ? ROMAN[lvl] : String(lvl)
}

// Exact vanilla Minecraft XP points required to reach level L from 0
function levelsToXp(lvl) {
    if (lvl <= 0) return 0
    if (lvl <= 16) return lvl * lvl + 6 * lvl
    if (lvl <= 31) return Math.round(2.5 * lvl * lvl - 40.5 * lvl + 360)
    return Math.round(4.5 * lvl * lvl - 162.5 * lvl + 2220)
}

// Prior Work Penalty: (2^work) - 1
function priorPenalty(work) {
    if (work <= 0) return 0
    return (1 << work) - 1
}

// source types:
//   "librarian"          - Enchanting Table + Librarian Villager
//   "treasure_librarian" - Treasure (No Table) + Librarian Villager
//   "treasure_only"      - Treasure ONLY (NOT tradable from Librarians!)
var ENCHANTS = {
    "protection": {
        id: "protection", name: "Protection", maxLevel: 4, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["fire_protection", "blast_protection", "projectile_protection"]
    },
    "fire_protection": {
        id: "fire_protection", name: "Fire Protection", maxLevel: 4, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["protection", "blast_protection", "projectile_protection"]
    },
    "blast_protection": {
        id: "blast_protection", name: "Blast Protection", maxLevel: 4, weight: 2,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["protection", "fire_protection", "projectile_protection"]
    },
    "projectile_protection": {
        id: "projectile_protection", name: "Projectile Prot.", maxLevel: 4, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["protection", "fire_protection", "blast_protection"]
    },
    "feather_falling": {
        id: "feather_falling", name: "Feather Falling", maxLevel: 4, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "respiration": {
        id: "respiration", name: "Respiration", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "aqua_affinity": {
        id: "aqua_affinity", name: "Aqua Affinity", maxLevel: 1, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "thorns": {
        id: "thorns", name: "Thorns", maxLevel: 3, weight: 4,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "depth_strider": {
        id: "depth_strider", name: "Depth Strider", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["frost_walker"]
    },
    "frost_walker": {
        id: "frost_walker", name: "Frost Walker", maxLevel: 2, weight: 2,
        source: "treasure_librarian", sourceLabel: "Treasure / Librarian", conflicts: ["depth_strider"]
    },
    "soul_speed": {
        id: "soul_speed", name: "Soul Speed", maxLevel: 3, weight: 4,
        source: "treasure_only", sourceLabel: "Treasure Only (Piglin)", conflicts: []
    },
    "swift_sneak": {
        id: "swift_sneak", name: "Swift Sneak", maxLevel: 3, weight: 4,
        source: "treasure_only", sourceLabel: "Treasure Only (Ancient City)", conflicts: []
    },
    "sharpness": {
        id: "sharpness", name: "Sharpness", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["smite", "bane_of_arthropods"]
    },
    "smite": {
        id: "smite", name: "Smite", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["sharpness", "bane_of_arthropods", "density", "breach"]
    },
    "bane_of_arthropods": {
        id: "bane_of_arthropods", name: "Bane of Arthropods", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["sharpness", "smite", "density", "breach"]
    },
    "knockback": {
        id: "knockback", name: "Knockback", maxLevel: 2, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "fire_aspect": {
        id: "fire_aspect", name: "Fire Aspect", maxLevel: 2, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "looting": {
        id: "looting", name: "Looting", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "sweeping_edge": {
        id: "sweeping_edge", name: "Sweeping Edge", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "efficiency": {
        id: "efficiency", name: "Efficiency", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "silk_touch": {
        id: "silk_touch", name: "Silk Touch", maxLevel: 1, weight: 4,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["fortune"]
    },
    "fortune": {
        id: "fortune", name: "Fortune", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["silk_touch"]
    },
    "unbreaking": {
        id: "unbreaking", name: "Unbreaking", maxLevel: 3, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "mending": {
        id: "mending", name: "Mending", maxLevel: 1, weight: 2,
        source: "treasure_librarian", sourceLabel: "Treasure / Librarian", conflicts: ["infinity"]
    },
    "power": {
        id: "power", name: "Power", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "punch": {
        id: "punch", name: "Punch", maxLevel: 2, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "flame": {
        id: "flame", name: "Flame", maxLevel: 1, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "infinity": {
        id: "infinity", name: "Infinity", maxLevel: 1, weight: 4,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["mending"]
    },
    "quick_charge": {
        id: "quick_charge", name: "Quick Charge", maxLevel: 3, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "multishot": {
        id: "multishot", name: "Multishot", maxLevel: 1, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["piercing"]
    },
    "piercing": {
        id: "piercing", name: "Piercing", maxLevel: 4, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["multishot"]
    },
    "impaling": {
        id: "impaling", name: "Impaling", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "loyalty": {
        id: "loyalty", name: "Loyalty", maxLevel: 3, weight: 1,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["riptide"]
    },
    "channeling": {
        id: "channeling", name: "Channeling", maxLevel: 1, weight: 4,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["riptide"]
    },
    "riptide": {
        id: "riptide", name: "Riptide", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: ["loyalty", "channeling"]
    },
    "density": {
        id: "density", name: "Density", maxLevel: 5, weight: 1,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["breach", "smite", "bane_of_arthropods"]
    },
    "breach": {
        id: "breach", name: "Breach", maxLevel: 4, weight: 2,
        source: "librarian", sourceLabel: "Librarian",
        conflicts: ["density", "smite", "bane_of_arthropods"]
    },
    "wind_burst": {
        id: "wind_burst", name: "Wind Burst", maxLevel: 3, weight: 2,
        source: "treasure_only", sourceLabel: "Treasure Only (Trial Vault)", conflicts: []
    },
    "luck_of_the_sea": {
        id: "luck_of_the_sea", name: "Luck of the Sea", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    },
    "lure": {
        id: "lure", name: "Lure", maxLevel: 3, weight: 2,
        source: "librarian", sourceLabel: "Librarian", conflicts: []
    }
}

var ITEMS = [
    {
        id: "sword", name: "Sword", icon: "netherite_sword",
        enchants: ["sharpness", "smite", "bane_of_arthropods", "looting", "sweeping_edge", "fire_aspect", "knockback", "unbreaking", "mending"],
        preset: { sharpness: 5, looting: 3, sweeping_edge: 3, fire_aspect: 2, unbreaking: 3, mending: 1 }
    },
    {
        id: "pickaxe", name: "Pickaxe", icon: "netherite_pickaxe",
        enchants: ["efficiency", "fortune", "silk_touch", "unbreaking", "mending"],
        preset: { efficiency: 5, fortune: 3, unbreaking: 3, mending: 1 }
    },
    {
        id: "axe", name: "Axe", icon: "netherite_axe",
        enchants: ["efficiency", "sharpness", "smite", "bane_of_arthropods", "fortune", "silk_touch", "unbreaking", "mending"],
        preset: { efficiency: 5, sharpness: 5, silk_touch: 1, unbreaking: 3, mending: 1 }
    },
    {
        id: "shovel", name: "Shovel", icon: "netherite_shovel",
        enchants: ["efficiency", "fortune", "silk_touch", "unbreaking", "mending"],
        preset: { efficiency: 5, silk_touch: 1, unbreaking: 3, mending: 1 }
    },
    {
        id: "hoe", name: "Hoe", icon: "netherite_hoe",
        enchants: ["efficiency", "fortune", "silk_touch", "unbreaking", "mending"],
        preset: { efficiency: 5, fortune: 3, unbreaking: 3, mending: 1 }
    },
    {
        id: "helmet", name: "Helmet", icon: "netherite_helmet",
        enchants: ["protection", "fire_protection", "blast_protection", "projectile_protection", "respiration", "aqua_affinity", "thorns", "unbreaking", "mending"],
        preset: { protection: 4, respiration: 3, aqua_affinity: 1, unbreaking: 3, mending: 1 }
    },
    {
        id: "chestplate", name: "Chestplate", icon: "netherite_chestplate",
        enchants: ["protection", "fire_protection", "blast_protection", "projectile_protection", "thorns", "unbreaking", "mending"],
        preset: { protection: 4, unbreaking: 3, mending: 1 }
    },
    {
        id: "leggings", name: "Leggings", icon: "netherite_leggings",
        enchants: ["protection", "fire_protection", "blast_protection", "projectile_protection", "swift_sneak", "thorns", "unbreaking", "mending"],
        preset: { protection: 4, swift_sneak: 3, unbreaking: 3, mending: 1 }
    },
    {
        id: "boots", name: "Boots", icon: "netherite_boots",
        enchants: ["protection", "fire_protection", "blast_protection", "projectile_protection", "feather_falling", "depth_strider", "frost_walker", "soul_speed", "thorns", "unbreaking", "mending"],
        preset: { protection: 4, feather_falling: 4, depth_strider: 3, soul_speed: 3, thorns: 3, unbreaking: 3, mending: 1 }
    },
    {
        id: "bow", name: "Bow", icon: "bow",
        enchants: ["power", "punch", "flame", "infinity", "mending", "unbreaking"],
        preset: { power: 5, punch: 2, flame: 1, infinity: 1, unbreaking: 3 }
    },
    {
        id: "crossbow", name: "Crossbow", icon: "crossbow_standby",
        enchants: ["quick_charge", "multishot", "piercing", "unbreaking", "mending"],
        preset: { quick_charge: 3, multishot: 1, unbreaking: 3, mending: 1 }
    },
    {
        id: "trident", name: "Trident", icon: "trident",
        enchants: ["impaling", "loyalty", "channeling", "riptide", "unbreaking", "mending"],
        preset: { impaling: 5, loyalty: 3, channeling: 1, unbreaking: 3, mending: 1 }
    },
    {
        id: "mace", name: "Mace", icon: "mace",
        enchants: ["density", "breach", "smite", "bane_of_arthropods", "wind_burst", "fire_aspect", "unbreaking", "mending"],
        preset: { density: 5, wind_burst: 3, fire_aspect: 2, unbreaking: 3, mending: 1 }
    },
    {
        id: "elytra", name: "Elytra", icon: "elytra",
        enchants: ["unbreaking", "mending"],
        preset: { unbreaking: 3, mending: 1 }
    },
    {
        id: "fishing_rod", name: "Fishing Rod", icon: "fishing_rod",
        enchants: ["luck_of_the_sea", "lure", "unbreaking", "mending"],
        preset: { luck_of_the_sea: 3, lure: 3, unbreaking: 3, mending: 1 }
    }
]

var ITEM_MAP = {}
for (var _i = 0; _i < ITEMS.length; ++_i) {
    ITEM_MAP[ITEMS[_i].id] = ITEMS[_i]
}

function getItem(itemId) {
    return ITEM_MAP[itemId] || ITEMS[0]
}

// Returns list of conflicting enchantment IDs currently enabled in `selectedMap` for `enchId`
function conflictsWithSelected(enchId, selectedMap) {
    var e = ENCHANTS[enchId]
    if (!e || !selectedMap) return []
    var hits = []
    for (var i = 0; i < e.conflicts.length; ++i) {
        var cid = e.conflicts[i]
        if (selectedMap[cid] && selectedMap[cid] > 0) {
            hits.push(cid)
        }
    }
    return hits
}

function formatEnchLabel(enchId, lvl) {
    var e = ENCHANTS[enchId]
    if (!e) return enchId
    return e.maxLevel > 1 ? (e.name + " " + roman(lvl)) : e.name
}

function isBetterCandidate(cand, cur, mode) {
    if (!cur) return true
    // Rule 1: Always avoid "Too Expensive!" (40+ levels on any step)
    if (cand.tooExp !== cur.tooExp) return !cand.tooExp
    if (mode === "levels") {
        if (cand.maxStep !== cur.maxStep) return cand.maxStep < cur.maxStep
        if (cand.totalXp !== cur.totalXp) return cand.totalXp < cur.totalXp
        return cand.totalLevels < cur.totalLevels
    }
    // Default ("xp"): minimize total XP points, then max single step, then total levels
    if (cand.totalXp !== cur.totalXp) return cand.totalXp < cur.totalXp
    if (cand.maxStep !== cur.maxStep) return cand.maxStep < cur.maxStep
    return cand.totalLevels < cur.totalLevels
}

// Exact memoized binary-tree DP solver for optimal Minecraft Java Edition anvil combine order.
// Returns { steps, totalLevels, totalXp, maxStepLevels, anyTooExpensive, bookCount }
function optimizeAnvilOrder(itemId, selectedMap, mode) {
    var item = getItem(itemId)
    var leaves = [{
        isItem: true,
        value: 0,
        work: 0,
        label: item.name,
        shortLabel: item.name,
        enchs: []
    }]

    for (var i = 0; i < item.enchants.length; ++i) {
        var eid = item.enchants[i]
        var lvl = selectedMap ? (selectedMap[eid] || 0) : 0
        if (lvl > 0 && ENCHANTS[eid]) {
            var e = ENCHANTS[eid]
            var lbl = formatEnchLabel(eid, lvl)
            leaves.push({
                isItem: false,
                value: e.weight * lvl,
                work: 0,
                label: lbl,
                shortLabel: lbl,
                enchs: [lbl]
            })
        }
    }

    var n = leaves.length
    if (n <= 1) {
        return {
            steps: [],
            totalLevels: 0,
            totalXp: 0,
            maxStepLevels: 0,
            anyTooExpensive: false,
            bookCount: 0
        }
    }

    // DP table: memo[mask] = map of { workCount -> bestNode }
    var memo = {}

    function solve(mask) {
        if (memo[mask]) return memo[mask]

        // Base case: single leaf
        if ((mask & (mask - 1)) === 0) {
            var idx = 0
            var m = mask
            while ((m & 1) === 0) { m >>= 1; idx++ }
            var lf = leaves[idx]
            var baseMap = {}
            baseMap[lf.work] = {
                isItem: lf.isItem,
                value: lf.value,
                work: lf.work,
                totalLevels: 0,
                totalXp: 0,
                maxStep: 0,
                tooExp: false,
                label: lf.label,
                enchs: lf.enchs,
                left: null,
                right: null,
                stepLevels: 0,
                stepXp: 0,
                targetPenalty: 0,
                sacrificePenalty: 0,
                enchantCost: 0
            }
            memo[mask] = baseMap
            return baseMap
        }

        var bestByWork = {}

        // Iterate over all proper non-empty submasks `sub` of `mask`
        // Note: To avoid duplicate symmetric pairs for pure book-book merges while still testing
        // both (A+B) and (B+A) orientations, we iterate every submask and let left=sub, right=mask^sub.
        for (var sub = (mask - 1) & mask; sub > 0; sub = (sub - 1) & mask) {
            var other = mask ^ sub
            // An Item (bit 0) can NEVER be the right-slot sacrifice!
            if ((other & 1) !== 0) continue

            var leftMap = solve(sub)
            var rightMap = solve(other)

            for (var lwKey in leftMap) {
                var L = leftMap[lwKey]
                for (var rwKey in rightMap) {
                    var R = rightMap[rwKey]

                    var tPen = priorPenalty(L.work)
                    var sPen = priorPenalty(R.work)
                    var eCost = R.value
                    var stepLvls = tPen + sPen + eCost
                    var stepXp = levelsToXp(stepLvls)
                    var newWork = Math.max(L.work, R.work) + 1
                    var tooExp = L.tooExp || R.tooExp || (stepLvls >= 40)

                    var cand = {
                        isItem: L.isItem,
                        value: L.value + R.value,
                        work: newWork,
                        totalLevels: L.totalLevels + R.totalLevels + stepLvls,
                        totalXp: L.totalXp + R.totalXp + stepXp,
                        maxStep: Math.max(L.maxStep, R.maxStep, stepLvls),
                        tooExp: tooExp,
                        left: L,
                        right: R,
                        stepLevels: stepLvls,
                        stepXp: stepXp,
                        targetPenalty: tPen,
                        sacrificePenalty: sPen,
                        enchantCost: eCost
                    }

                    if (isBetterCandidate(cand, bestByWork[newWork], mode)) {
                        bestByWork[newWork] = cand
                    }
                }
            }
        }

        memo[mask] = bestByWork
        return bestByWork
    }

    var fullMask = (1 << n) - 1
    var rootOptions = solve(fullMask)
    var bestRoot = null
    for (var wk in rootOptions) {
        if (isBetterCandidate(rootOptions[wk], bestRoot, mode)) {
            bestRoot = rootOptions[wk]
        }
    }

    if (!bestRoot) {
        return { steps: [], totalLevels: 0, totalXp: 0, maxStepLevels: 0, anyTooExpensive: false, bookCount: n - 1 }
    }

    // Post-order flatten into plain-English sequential Anvil steps (no jargon, real enchant names)
    var steps = []

    function shortBookNames(enchs) {
        if (!enchs || enchs.length === 0) return "Book"
        if (enchs.length <= 2) return enchs.join(" + ")
        return enchs[0] + " + " + enchs[1] + " (+" + (enchs.length - 2) + ")"
    }

    function flatten(node) {
        if (!node.left && !node.right) {
            return {
                label: node.isItem ? item.name : node.label,
                isItem: node.isItem,
                enchs: node.enchs,
                work: node.work
            }
        }
        var lRes = flatten(node.left)
        var rRes = flatten(node.right)
        var combinedEnchs = lRes.enchs.concat(rRes.enchs)
        var leftText = lRes.isItem ? item.name : shortBookNames(lRes.enchs)
        var rightText = rRes.isItem ? item.name : shortBookNames(rRes.enchs)
        var resText = node.isItem ? item.name : shortBookNames(combinedEnchs)
        var plainAction = node.isItem
                          ? ("Put " + rightText + " on " + item.name)
                          : ("Combine " + leftText + " + " + rightText)

        var stepObj = {
            stepNum: steps.length + 1,
            leftLabel: leftText,
            leftIsItem: lRes.isItem,
            leftEnchs: lRes.enchs,
            leftWork: lRes.work,
            rightLabel: rightText,
            rightIsItem: rRes.isItem,
            rightEnchs: rRes.enchs,
            rightWork: rRes.work,
            resultLabel: resText,
            resultIsItem: node.isItem,
            resultEnchs: combinedEnchs,
            resultWork: node.work,
            plainAction: plainAction,
            targetPenalty: node.targetPenalty,
            sacrificePenalty: node.sacrificePenalty,
            enchantCost: node.enchantCost,
            stepLevels: node.stepLevels,
            stepXp: node.stepXp,
            tooExpensive: node.stepLevels >= 40
        }
        steps.push(stepObj)

        return {
            label: resText,
            isItem: node.isItem,
            enchs: combinedEnchs,
            work: node.work
        }
    }

    flatten(bestRoot)

    return {
        steps: steps,
        totalLevels: bestRoot.totalLevels,
        totalXp: bestRoot.totalXp,
        maxStepLevels: bestRoot.maxStep,
        anyTooExpensive: bestRoot.tooExp,
        bookCount: n - 1
    }
}

function buildCopySummary(itemId, plan, titlePrefix) {
    var item = getItem(itemId)
    if (!plan || !plan.steps || plan.steps.length === 0) return item.name + " (no enchantments applied)"
    var heading = titlePrefix || "Anvil Order"
    var lines = [item.name + " — " + heading + " (" + plan.totalLevels + " levels total):"]
    for (var i = 0; i < plan.steps.length; ++i) {
        var s = plan.steps[i]
        lines.push((i + 1) + ". " + (s.plainAction || (s.leftLabel + " + " + s.rightLabel)) + " (" + s.stepLevels + " levels" + (s.tooExpensive ? " — TOO EXPENSIVE" : "") + ")")
    }
    return lines.join("\n")
}

// Ordered list of all vanilla enchantment IDs (for "All Books" free experimentation shelf)
var ALL_ENCHANT_IDS = Object.keys(ENCHANTS)

function itemSupportsEnchant(itemId, enchId) {
    var item = getItem(itemId)
    return item.enchants.indexOf(enchId) >= 0
}

function compatibleItemsForEnchant(enchId) {
    var out = []
    for (var i = 0; i < ITEMS.length; ++i) {
        if (ITEMS[i].enchants.indexOf(enchId) >= 0) {
            out.push(ITEMS[i].name)
        }
    }
    return out
}

// Suggests a great compatible enchantment for `itemId` not yet applied and not conflicting with `selectedMap`
function suggestCompatibleEnchant(itemId, selectedMap) {
    var item = getItem(itemId)
    // Prefer preset enchants first, then any compatible enchant
    for (var pid in item.preset) {
        if ((!selectedMap || !selectedMap[pid]) && conflictsWithSelected(pid, selectedMap).length === 0) {
            return pid
        }
    }
    for (var i = 0; i < item.enchants.length; ++i) {
        var eid = item.enchants[i]
        if ((!selectedMap || !selectedMap[eid]) && conflictsWithSelected(eid, selectedMap).length === 0) {
            return eid
        }
    }
    return ""
}

// Evaluates the user's EXACT manual sequential order: applying each book in `manualBooks`
// ([ { enchId, level }, ... ]) one-by-one onto the item in the order they dragged/clicked them.
// Returns the exact same plan shape as optimizeAnvilOrder so both render identically on the Anvil UI!
function evaluateManualOrder(itemId, manualBooks) {
    var item = getItem(itemId)
    if (!manualBooks || manualBooks.length === 0) {
        return {
            steps: [],
            totalLevels: 0,
            totalXp: 0,
            maxStepLevels: 0,
            anyTooExpensive: false,
            bookCount: 0
        }
    }

    var steps = []
    var curWork = 0
    var curEnchs = []
    var totalLevels = 0
    var totalXp = 0
    var maxStepLevels = 0
    var anyTooExpensive = false

    for (var i = 0; i < manualBooks.length; ++i) {
        var b = manualBooks[i]
        var meta = ENCHANTS[b.enchId]
        if (!meta) continue

        var bookLbl = formatEnchLabel(b.enchId, b.level)
        var tPen = priorPenalty(curWork)
        var sPen = 0
        var eCost = meta.weight * b.level
        var stepLvls = tPen + sPen + eCost
        var stepXp = levelsToXp(stepLvls)
        var tooExp = stepLvls >= 40
        var leftLabel = item.name
        var nextEnchs = curEnchs.concat([bookLbl])
        var nextWork = curWork + 1

        steps.push({
            stepNum: steps.length + 1,
            enchId: b.enchId,
            level: b.level,
            leftLabel: leftLabel,
            leftIsItem: true,
            leftEnchs: curEnchs.slice(),
            leftWork: curWork,
            rightLabel: bookLbl,
            rightIsItem: false,
            rightEnchs: [bookLbl],
            rightWork: 0,
            resultLabel: item.name,
            resultIsItem: true,
            resultEnchs: nextEnchs.slice(),
            resultWork: nextWork,
            plainAction: "Put " + bookLbl + " on " + item.name,
            targetPenalty: tPen,
            sacrificePenalty: sPen,
            enchantCost: eCost,
            stepLevels: stepLvls,
            stepXp: stepXp,
            tooExpensive: tooExp
        })

        totalLevels += stepLvls
        totalXp += stepXp
        if (stepLvls > maxStepLevels) maxStepLevels = stepLvls
        if (tooExp) anyTooExpensive = true
        curEnchs = nextEnchs
        curWork = nextWork
    }

    return {
        steps: steps,
        totalLevels: totalLevels,
        totalXp: totalXp,
        maxStepLevels: maxStepLevels,
        anyTooExpensive: anyTooExpensive,
        bookCount: steps.length
    }
}
