.pragma library

// Complete Vanilla Minecraft Java Edition Brewing Engine (through 1.21+)

var INGREDIENTS = [
    // Catalysts
    { id: "nether_wart",         name: "Nether Wart",          group: "catalyst", color: "#B82936" },
    { id: "fermented_spider_eye",name: "Fermented Spider Eye", group: "catalyst", color: "#7B3A4E" },

    // Primary Effect Ingredients (brewed into Awkward Potion)
    { id: "golden_carrot",       name: "Golden Carrot",        group: "effect",   color: "#F2B632" },
    { id: "rabbit_foot",         name: "Rabbit's Foot",        group: "effect",   color: "#CFA87C" },
    { id: "magma_cream",         name: "Magma Cream",          group: "effect",   color: "#F57C1F" },
    { id: "sugar",               name: "Sugar",                group: "effect",   color: "#EAEFF7" },
    { id: "turtle_helmet",       name: "Turtle Shell",         group: "effect",   color: "#3FA34D" },
    { id: "pufferfish",          name: "Pufferfish",           group: "effect",   color: "#E8C547" },
    { id: "glistering_melon",    name: "Glistering Melon",     group: "effect",   color: "#E34A4A" },
    { id: "spider_eye",          name: "Spider Eye",           group: "effect",   color: "#9A2246" },
    { id: "ghast_tear",          name: "Ghast Tear",           group: "effect",   color: "#DCE7F5" },
    { id: "blaze_powder",        name: "Blaze Powder",         group: "effect",   color: "#FFAE19" },
    { id: "phantom_membrane",    name: "Phantom Membrane",     group: "effect",   color: "#BFCAD9" },
    { id: "breeze_rod",          name: "Breeze Rod",           group: "effect",   color: "#9BC4E2" },
    { id: "cobweb",              name: "Cobweb",               group: "effect",   color: "#DFE6EE" },
    { id: "slime_block",         name: "Slime Block",          group: "effect",   color: "#6FD15B" },
    { id: "stone",               name: "Stone",                group: "effect",   color: "#8B919E" },

    // Modifiers
    { id: "redstone",            name: "Redstone Dust",        group: "modifier", color: "#E52B2B", hint: "Extend duration" },
    { id: "glowstone",           name: "Glowstone Dust",       group: "modifier", color: "#FFD24C", hint: "Increase potency (II)" },
    { id: "gunpowder",           name: "Gunpowder",            group: "modifier", color: "#7B828E", hint: "Convert to Splash" },
    { id: "dragons_breath",      name: "Dragon's Breath",      group: "modifier", color: "#D65AF0", hint: "Convert to Lingering" }
]

var INGREDIENT_MAP = {}
for (var _i = 0; _i < INGREDIENTS.length; ++_i) {
    INGREDIENT_MAP[INGREDIENTS[_i].id] = INGREDIENTS[_i]
}

// Base bottle states + all 19 vanilla brewable potions
var POTIONS = {
    "water": {
        id: "water", name: "Water Bottle", color: "#385DC6", category: "base",
        effect: "No Effects", baseSec: 0, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: []
    },
    "awkward": {
        id: "awkward", name: "Awkward Potion", color: "#385DC6", category: "base",
        effect: "Base for almost all potions", baseSec: 0, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: ["nether_wart"]
    },
    "night_vision": {
        id: "night_vision", name: "Potion of Night Vision", color: "#C2FF66", category: "utility",
        effect: "Night Vision — See clearly in darkness & underwater",
        baseSec: 180, extSec: 480, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["nether_wart", "golden_carrot"]
    },
    "invisibility": {
        id: "invisibility", name: "Potion of Invisibility", color: "#F6F6F6", category: "utility",
        effect: "Invisibility — Renders player invisible (armor still visible)",
        baseSec: 180, extSec: 480, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["nether_wart", "golden_carrot", "fermented_spider_eye"]
    },
    "leaping": {
        id: "leaping", name: "Potion of Leaping", color: "#FDFF84", category: "positive",
        effect: "Jump Boost — Higher jumps & reduced fall damage",
        baseSec: 180, extSec: 480, ampSec: 90, canExtend: true, canAmplify: true,
        ampLabel: "Jump Boost II",
        recipe: ["nether_wart", "rabbit_foot"]
    },
    "fire_resistance": {
        id: "fire_resistance", name: "Potion of Fire Resistance", color: "#FF9900", category: "positive",
        effect: "Fire Resistance — Immunity to fire, lava & blaze fireballs",
        baseSec: 180, extSec: 480, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["nether_wart", "magma_cream"]
    },
    "swiftness": {
        id: "swiftness", name: "Potion of Swiftness", color: "#33EBFF", category: "positive",
        effect: "Speed (+20% base / +40% Level II)",
        baseSec: 180, extSec: 480, ampSec: 90, canExtend: true, canAmplify: true,
        ampLabel: "Speed II (+40%)",
        recipe: ["nether_wart", "sugar"]
    },
    "slowness": {
        id: "slowness", name: "Potion of Slowness", color: "#8BAFE0", category: "negative",
        effect: "Slowness (-15% base / -60% Level IV)",
        baseSec: 90, extSec: 240, ampSec: 20, canExtend: true, canAmplify: true,
        ampLabel: "Slowness IV (-60%)",
        recipe: ["nether_wart", "sugar", "fermented_spider_eye"]
    },
    "turtle_master": {
        id: "turtle_master", name: "Potion of the Turtle Master", color: "#7D5BA6", category: "mixed",
        effect: "Slowness IV + Resistance III (-60% dmg) / Level II: Slowness VI + Resistance IV (-80% dmg)",
        baseSec: 20, extSec: 40, ampSec: 20, canExtend: true, canAmplify: true,
        ampLabel: "Slowness VI + Resistance IV",
        recipe: ["nether_wart", "turtle_helmet"]
    },
    "water_breathing": {
        id: "water_breathing", name: "Potion of Water Breathing", color: "#98DAC0", category: "utility",
        effect: "Water Breathing — Prevents drowning underwater",
        baseSec: 180, extSec: 480, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["nether_wart", "pufferfish"]
    },
    "healing": {
        id: "healing", name: "Potion of Healing", color: "#F82423", category: "positive",
        effect: "Instant Health — Restores 4 HP (2 hearts) / Level II: 8 HP (4 hearts)",
        baseSec: 0, extSec: 0, ampSec: 0, instant: true, canExtend: false, canAmplify: true,
        ampLabel: "Instant Health II (+4 hearts)",
        recipe: ["nether_wart", "glistering_melon"]
    },
    "harming": {
        id: "harming", name: "Potion of Harming", color: "#A9656A", category: "negative",
        effect: "Instant Damage — Deals 6 HP (3 hearts) / Level II: 12 HP (6 hearts)",
        baseSec: 0, extSec: 0, ampSec: 0, instant: true, canExtend: false, canAmplify: true,
        ampLabel: "Instant Damage II (6 hearts)",
        recipe: ["nether_wart", "glistering_melon", "fermented_spider_eye"]
    },
    "poison": {
        id: "poison", name: "Potion of Poison", color: "#87A363", category: "negative",
        effect: "Poison — Deals damage over time down to 0.5 hearts",
        baseSec: 45, extSec: 90, ampSec: 21, canExtend: true, canAmplify: true,
        ampLabel: "Poison II (faster tick)",
        recipe: ["nether_wart", "spider_eye"]
    },
    "regeneration": {
        id: "regeneration", name: "Potion of Regeneration", color: "#CD5CAB", category: "positive",
        effect: "Regeneration — Restores health over time",
        baseSec: 45, extSec: 90, ampSec: 22, canExtend: true, canAmplify: true,
        ampLabel: "Regeneration II (2x faster)",
        recipe: ["nether_wart", "ghast_tear"]
    },
    "strength": {
        id: "strength", name: "Potion of Strength", color: "#FFC700", category: "positive",
        effect: "Strength — +3 melee damage (+6 at Level II)",
        baseSec: 180, extSec: 480, ampSec: 90, canExtend: true, canAmplify: true,
        ampLabel: "Strength II (+6 melee dmg)",
        recipe: ["nether_wart", "blaze_powder"]
    },
    "weakness": {
        id: "weakness", name: "Potion of Weakness", color: "#484D48", category: "negative",
        effect: "Weakness — -4 melee damage (required for curing Zombie Villagers)",
        baseSec: 90, extSec: 240, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["fermented_spider_eye"]
    },
    "slow_falling": {
        id: "slow_falling", name: "Potion of Slow Falling", color: "#F3CFB9", category: "utility",
        effect: "Slow Falling — Slow descent & zero fall damage",
        baseSec: 90, extSec: 240, ampSec: 0, canExtend: true, canAmplify: false,
        recipe: ["nether_wart", "phantom_membrane"]
    },
    "wind_charging": {
        id: "wind_charging", name: "Potion of Wind Charging", color: "#BDC9FF", category: "negative",
        effect: "Wind Charged — Emits a wind burst on death (1.21+)",
        baseSec: 180, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: ["nether_wart", "breeze_rod"]
    },
    "weaving": {
        id: "weaving", name: "Potion of Weaving", color: "#78695A", category: "negative",
        effect: "Weaving — Spawns cobwebs on death & faster movement in cobwebs (1.21+)",
        baseSec: 180, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: ["nether_wart", "cobweb"]
    },
    "oozing": {
        id: "oozing", name: "Potion of Oozing", color: "#99FFA3", category: "negative",
        effect: "Oozing — Spawns two medium Slimes on death (1.21+)",
        baseSec: 180, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: ["nether_wart", "slime_block"]
    },
    "infested": {
        id: "infested", name: "Potion of Infestation", color: "#8C9B8C", category: "negative",
        effect: "Infested — 10% chance to spawn Silverfish when hurt (1.21+)",
        baseSec: 180, extSec: 0, ampSec: 0, canExtend: false, canAmplify: false,
        recipe: ["nether_wart", "stone"]
    }
}

var ALL_BREWABLE_IDS = [
    "night_vision", "invisibility", "leaping", "fire_resistance",
    "swiftness", "slowness", "turtle_master", "water_breathing",
    "healing", "harming", "poison", "regeneration",
    "strength", "weakness", "slow_falling",
    "wind_charging", "weaving", "oozing", "infested"
]

var AWKWARD_TRANSITIONS = {
    "golden_carrot":    "night_vision",
    "rabbit_foot":      "leaping",
    "magma_cream":      "fire_resistance",
    "sugar":            "swiftness",
    "turtle_helmet":    "turtle_master",
    "pufferfish":       "water_breathing",
    "glistering_melon": "healing",
    "spider_eye":       "poison",
    "ghast_tear":       "regeneration",
    "blaze_powder":     "strength",
    "phantom_membrane": "slow_falling",
    "breeze_rod":       "wind_charging",
    "cobweb":           "weaving",
    "slime_block":      "oozing",
    "stone":            "infested"
}

var CORRUPTION_TRANSITIONS = {
    "water":        "weakness",
    "night_vision": "invisibility",
    "swiftness":    "slowness",
    "leaping":      "slowness",
    "healing":      "harming",
    "poison":       "harming"
}

function makeInitialState() {
    return {
        potionId: "water",
        extended: false,
        amplified: false,
        form: "normal", // "normal" | "splash" | "lingering"
        steps: []       // array of ingredient IDs brewed so far
    }
}

function cloneState(st) {
    return {
        potionId: st.potionId,
        extended: Boolean(st.extended),
        amplified: Boolean(st.amplified),
        form: st.form || "normal",
        steps: (st.steps || []).slice()
    }
}

// Returns true if ingredientId can legally brew into current state `st`.
function canBrewIngredient(st, ingredientId) {
    if (!st || !ingredientId) return false
    var p = POTIONS[st.potionId]
    if (!p) return false

    if (ingredientId === "nether_wart") {
        return st.potionId === "water"
    }
    if (ingredientId === "fermented_spider_eye") {
        return CORRUPTION_TRANSITIONS[st.potionId] !== undefined
    }
    if (AWKWARD_TRANSITIONS[ingredientId] !== undefined) {
        return st.potionId === "awkward"
    }
    if (ingredientId === "redstone") {
        return p.canExtend && !st.extended
    }
    if (ingredientId === "glowstone") {
        return p.canAmplify && !st.amplified
    }
    if (ingredientId === "gunpowder") {
        return st.potionId !== "water" && st.potionId !== "awkward" && st.form === "normal"
    }
    if (ingredientId === "dragons_breath") {
        return st.potionId !== "water" && st.potionId !== "awkward" && st.form === "splash"
    }
    return false
}

// Applies an ingredient to `st` and returns the new state (or null if invalid).
function applyIngredient(st, ingredientId) {
    if (!canBrewIngredient(st, ingredientId)) return null
    var next = cloneState(st)
    if (ingredientId === "nether_wart") {
        next.potionId = "awkward"
    } else if (ingredientId === "fermented_spider_eye") {
        var targetId = CORRUPTION_TRANSITIONS[st.potionId]
        var targetP = POTIONS[targetId]
        next.potionId = targetId
        if (!targetP.canExtend) next.extended = false
        if (!targetP.canAmplify) next.amplified = false
    } else if (AWKWARD_TRANSITIONS[ingredientId] !== undefined) {
        next.potionId = AWKWARD_TRANSITIONS[ingredientId]
        next.extended = false
        next.amplified = false
    } else if (ingredientId === "redstone") {
        next.extended = true
        next.amplified = false
    } else if (ingredientId === "glowstone") {
        next.amplified = true
        next.extended = false
    } else if (ingredientId === "gunpowder") {
        next.form = "splash"
    } else if (ingredientId === "dragons_breath") {
        next.form = "lingering"
    }
    next.steps.push(ingredientId)
    return next
}

// Builds a complete brewed state for a chosen target potion ID.
function buildStateForPotion(potionId) {
    var p = POTIONS[potionId]
    var st = makeInitialState()
    if (!p || !p.recipe) return st
    for (var i = 0; i < p.recipe.length; ++i) {
        var next = applyIngredient(st, p.recipe[i])
        if (next) st = next
    }
    return st
}

function formatDuration(sec) {
    if (sec <= 0) return "Instant"
    var m = Math.floor(sec / 60)
    var s = sec % 60
    return m + ":" + (s < 10 ? ("0" + s) : String(s))
}

function describeState(st) {
    var p = POTIONS[st.potionId] || POTIONS["water"]
    var prefix = ""
    if (st.form === "splash") prefix = "Splash "
    else if (st.form === "lingering") prefix = "Lingering "

    var suffix = ""
    if (st.amplified) {
        suffix = (st.potionId === "slowness") ? " IV" : " II"
    } else if (st.extended) {
        suffix = " (Extended)"
    }

    var title = (st.potionId === "water" || st.potionId === "awkward")
                ? p.name
                : (prefix + p.name + suffix)

    var sec = p.baseSec
    if (st.extended && p.extSec > 0) sec = p.extSec
    else if (st.amplified && p.ampSec > 0) sec = p.ampSec

    // Lingering potions last 1/4 of normal duration in Java Edition
    if (st.form === "lingering" && sec > 0) {
        sec = Math.max(1, Math.floor(sec / 4))
    }

    var durLabel = p.instant ? "Instant" : (sec > 0 ? formatDuration(sec) : "—")
    var effectLine = (st.amplified && p.ampLabel) ? p.ampLabel : p.effect

    return {
        title: title,
        color: p.color,
        duration: durLabel,
        effect: effectLine,
        isBase: (st.potionId === "water" || st.potionId === "awkward"),
        canExtend: p.canExtend,
        canAmplify: p.canAmplify
    }
}

function recipeTextSummary(st) {
    var info = describeState(st)
    var parts = ["Water Bottle"]
    for (var i = 0; i < st.steps.length; ++i) {
        var ing = INGREDIENT_MAP[st.steps[i]]
        parts.push(ing ? ing.name : st.steps[i])
    }
    return info.title + " (" + info.duration + "): " + parts.join(" -> ")
}
