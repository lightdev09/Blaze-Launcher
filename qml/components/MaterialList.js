.pragma library

var units = ["Stacks", "Shulkers", "Chests", "Exact"]
var orders = ["Highest first", "Lowest first", "Easy first", "Hard first"]
var unitHints = ["Full stacks plus loose items", "27 stacks per shulker box", "54 stacks per double chest", "Exact number of blocks"]
var orderHints = ["Highest count first", "Lowest count first", "Estimated survival difficulty, easiest first", "Estimated survival difficulty, hardest first"]

function stackSize(id) {
    if (/_bed$|shulker_box$|:(cake|decorated_pot|water|lava|powder_snow)$/.test(id)) return 1
    if (/_sign$|:banner$|_banner$|:armor_stand$/.test(id)) return 16
    return 64
}

function capacity(unit) {
    return unit === "Chests" ? 54 : 27
}

function canPack(row, unit) {
    return unit === "Chests" || (unit === "Shulkers" && !/shulker_box$/.test(row.blockId))
}

// Different items need separate slots even when neither fills a stack.
function storage(rows, unit) {
    if (!rows.length || (unit !== "Chests" && unit !== "Shulkers")) return ""
    var slots = 0, separate = 0
    for (var i = 0; i < rows.length; ++i) {
        var row = rows[i]
        if (canPack(row, unit)) slots += Math.ceil(row.count / stackSize(row.blockId))
        else separate += row.count
    }
    var count = Math.ceil(slots / capacity(unit))
    var label = unit === "Chests" ? "double chest" : "shulker"
    return slots + (slots === 1 ? " slot" : " slots") + " \u00b7 " + count + " " + label +
           (count === 1 ? "" : "s") + (separate ? " + " + separate + " carried separately" : "")
}

// Only full containers and stacks get a multiplier. Loose items stay exact.
function portions(row, unit) {
    var count = row.count
    if (unit === "Exact") return [{kind:"", count:count}]
    var size = stackSize(row.blockId)
    var volume = capacity(unit) * size
    var parts = []
    if (canPack(row, unit) && count >= volume) {
        parts.push({kind:unit, count:Math.floor(count / volume)})
        count %= volume
    }
    if (size > 1 && count >= size) {
        parts.push({kind:"Stacks", count:Math.floor(count / size)})
        count %= size
    }
    if (count || !parts.length) parts.push({kind:"", count:count})
    return parts
}

function quantity(row, unit) {
    return portions(row, unit).map(function(p) {
        var suffix = {Stacks:" st", Shulkers:" sb", Chests:" ch"}
        return p.count + (suffix[p.kind] || "")
    }).join(" + ")
}

// A survival progression estimate, independent of how many blocks are needed.
function difficulty(id) {
    var name = id.split(":").pop()
    if (/beacon|netherite|ancient_debris|dragon_egg|conduit|elytra|heavy_core|sponge|shulker|end_portal|bedrock|command_block|barrier|reinforced_deepslate/.test(name)) return 5
    if (/diamond|emerald|end_stone|purpur|chorus|end_rod|obsidian|sea_lantern|prismarine|sculk|wither|respawn_anchor|budding_amethyst|crying_obsidian/.test(name)) return 4
    if (/nether|quartz|crimson|warped|glowstone|soul_|basalt|blackstone|magma|enchant|gold|lapis|anvil|brewing|amethyst|coral|slime|honey|froglight|cobweb/.test(name)) return 3
    if (/iron|copper|lantern|chain|redstone|piston|dispenser|hopper|rail|cauldron|bookshelf|lectern|candle|concrete|terracotta|stained|glazed|tinted|grindstone|blast_furnace/.test(name)) return 2
    if (/^(dirt|grass_block|sand|gravel|stone|cobblestone|snow|clay|netherrack|deepslate|cobbled_deepslate)$|_(log|wood|planks|leaves|sapling)$/.test(name)) return 0
    return 1
}

function sorted(rows, order) {
    var out = Array.prototype.slice.call(rows)
    out.sort(function(a, b) {
        if (order === "Easy first" || order === "Hard first") {
            var delta = difficulty(a.blockId) - difficulty(b.blockId)
            if (delta) return order === "Easy first" ? delta : -delta
        }
        if (a.count !== b.count) return order === "Lowest first" ? a.count - b.count : b.count - a.count
        return a.displayName.localeCompare(b.displayName)
    })
    return out
}

function exportRows(rows, unit) {
    return rows.map(function(row) {
        return {blockId: row.blockId, displayName: row.displayName, count: row.count,
                icon: row.icon, quantity: quantity(row, unit)}
    })
}

function line(row, unit) {
    // Recompute older saved checklists that used 27 slots for a chest.
    var readable = (unit ? quantity(row, unit) : row.quantity).replace(/(\d+) (st|sb|ch)\b/g, function(_, amount, unit) {
        var name = unit === "st" ? "stack" : unit === "sb" ? "shulker" : "double chest"
        return amount + " " + name + (amount === "1" ? "" : "s")
    })
    return row.displayName + " \u00d7 " + readable
}
