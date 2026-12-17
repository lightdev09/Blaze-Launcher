#include "core/scratchpad.h"
#include "core/schematic_resources.h"

#include <QRegularExpression>
#include <QUrl>
#include <algorithm>
#include <array>

namespace blaze {
namespace {
QString Normalize(QString text) {
    return text.toLower().replace('_', ' ').replace('-', ' ').simplified();
}

// Bounded edit distance including transposed neighbours, e.g. "stnoe".
int Distance(const QString& a, const QString& b, int limit) {
    if (std::abs(a.size() - b.size()) > limit || b.size() > 64) return limit + 1;
    std::array<int, 65> rows[3]{};
    for (int j = 0; j <= b.size(); ++j) rows[0][j] = j;
    for (int i = 1; i <= a.size(); ++i) {
        auto& next = rows[i % 3];
        auto& prev = rows[(i - 1) % 3];
        int best = next[0] = i;
        for (int j = 1; j <= b.size(); ++j) {
            next[j] = std::min({prev[j] + 1, next[j-1] + 1, prev[j-1] + (a[i-1] != b[j-1])});
            if (i > 1 && j > 1 && a[i-1] == b[j-2] && a[i-2] == b[j-1])
                next[j] = std::min(next[j], rows[(i-2) % 3][j-2] + 1);
            best = std::min(best, next[j]);
        }
        if (best > limit) return limit + 1;
    }
    return rows[a.size() % 3][b.size()];
}

bool Fence(const QString& line, QString& fence) {
    const auto text = line.trimmed();
    if (!fence.isEmpty()) {
        if (text.startsWith(fence) && text.mid(fence.size()).remove(fence.front()).isEmpty()) fence.clear();
        return true;
    }
    if (!text.startsWith("~~~") && !text.startsWith(QString(3, QChar(96)))) return false;
    int n = 3;
    while (n < text.size() && text[n] == text[0]) ++n;
    fence = text.left(n);
    return true;
}
} // namespace

void Scratchpad::loadMaterials(const QString& version) {
    if (!materials_.isEmpty() && version_ == version) return;
    version_ = version;
    materials_.clear();
    names_.clear();
    auto add = [&](QString id, QString name) {
        const auto key = Normalize(id);
        if (names_.contains(key) || name.isEmpty() || name.contains('%')) return;
        const int index = materials_.size();
        materials_.append({id, name, key});
        names_.insert(key, index);
        names_.insert(Normalize(name), index);
    };
    core::SchematicResources resources;
    const auto jar = core::FindMinecraftClientJar(version.toStdString());
    if (!jar.empty() && resources.Add(QString::fromStdWString(jar.wstring()))) {
        const auto lang = resources.Json("assets/minecraft/lang/en_us.json");
        static const QRegularExpression entry(R"(^(?:block|item)\.minecraft\.([a-z0-9_]+)$)");
        for (auto it = lang.begin(); it != lang.end(); ++it) {
            auto match = entry.match(it.key());
            if (match.hasMatch() && match.captured(1) != "air") add(match.captured(1), it.value().toString());
        }
    }
    if (materials_.isEmpty()) {
        for (auto name : QStringLiteral("Stone|Cobblestone|Stone Bricks|Dirt|Grass Block|Sand|Gravel|Glass|"
                 "Oak Planks|Oak Log|Spruce Planks|Spruce Log|Oak Stairs|Crafting Table|Chest|Furnace|Torch|"
                 "Stick|Coal|Iron Ingot|Gold Ingot|Diamond|Redstone|Obsidian|Deepslate|Cobbled Deepslate").split('|'))
            add(name.toLower().replace(' ', '_'), name);
    }
    const QHash<QString, QString> aliases{{"cobble","cobblestone"}, {"planks","oak planks"},
        {"wood","oak log"}, {"logs","oak log"}, {"workbench","crafting table"},
        {"redstone dust","redstone"}, {"grass","grass block"}};
    for (auto it = aliases.begin(); it != aliases.end(); ++it)
        if (names_.contains(it.value())) names_.insert(it.key(), names_.value(it.value()));
}

QVariantList Scratchpad::matches(const QString& line, bool suggest) const {
    if (line.isEmpty() || line.size() > 100 || line.startsWith("    ") || line.startsWith('\t')) return {};
    static const QRegularExpression pattern(
        R"(^\s*(?:[-*+]\s+)?(?:\[([ xX])\]\s*)?(?:(\d{1,9})\s*(?:[xX×]\s*|\s+))?(?:minecraft:)?([a-zA-Z][a-zA-Z_ '\-]*?)(?:\s*(?:[xX×:]\s*|\s+)(\d{1,9}))?\s*$)");
    const auto match = pattern.match(line);
    if (!match.hasMatch() || (match.hasCaptured(2) && match.hasCaptured(4))) return {};
    const int count = match.hasCaptured(2) ? match.captured(2).toInt() : match.hasCaptured(4) ? match.captured(4).toInt() : 1;
    if (count < 1) return {};
    QString query = Normalize(match.captured(3));
    if (query.size() < 2 || query.size() > 64) return {};
    int exact = names_.value(query, -1);
    if (exact < 0 && query.endsWith('s')) exact = names_.value(query.chopped(1), -1);
    if (exact < 0 && query.endsWith("es")) exact = names_.value(query.chopped(2), -1);
    if (exact < 0 && query.endsWith(" blocks")) exact = names_.value(query.chopped(7), -1);
    if (exact < 0 && query.endsWith(" block")) exact = names_.value(query.chopped(6), -1);
    struct Hit { int index, score; };
    QList<Hit> hits;
    if (exact >= 0) hits.append({exact, 0});
    if (suggest) {
        const int limit = query.size() >= 8 ? 2 : 1;
        for (int i = 0; i < materials_.size(); ++i) {
            if (i == exact) continue;
            const auto& key = materials_[i].search;
            if (key.startsWith(query)) hits.append({i, 10 + int(key.size() - query.size())});
            else if (query.size() >= 4 && Distance(query, key, limit) <= limit)
                hits.append({i, 5});
            else if (query.size() >= 3 && key.contains(" " + query))
                hits.append({i, 100 + int(key.size())});
        }
        std::stable_sort(hits.begin(), hits.end(), [](auto a, auto b) { return a.score < b.score; });
    }
    QVariantList result;
    for (const auto& hit : hits) {
        const auto& item = materials_[hit.index];
        const bool confident = hit.score == 0 || (hit.score == 5 && query.size() >= 5 &&
            (hits.size() == 1 || hits[1].score > hit.score));
        result.append(QVariantMap{{"blockId", "minecraft:" + item.id}, {"displayName", item.name},
            {"count", count}, {"checked", match.captured(1).toLower() == "x"}, {"confident", confident},
            {"icon", "image://materialunit/block/" + QString::fromLatin1(QUrl::toPercentEncoding(version_)) + "/" + item.id}});
        if (result.size() == 3) break;
    }
    return result;
}

QVariantList Scratchpad::suggestions(const QString& text, int cursor, const QString& version) {
    if (cursor <= 0 || cursor > text.size() || (cursor < text.size() && text[cursor] != '\n')) return {};
    const int start = text.lastIndexOf('\n', cursor - 1) + 1;
    QString fence;
    for (int pos = 0; pos < start;) {
        const auto end = text.indexOf('\n', pos);
        Fence(text.mid(pos, end - pos), fence);
        pos = end + 1;
    }
    if (!fence.isEmpty()) return {};
    loadMaterials(version);
    return matches(text.mid(start, cursor - start), true);
}

QVariantList Scratchpad::noteRows(const QString& text, const QString& version) {
    loadMaterials(version);
    QVariantList rows;
    QString fence;
    QStringList prose;
    auto flush = [&] {
        const auto body = prose.join('\n');
        if (!body.trimmed().isEmpty()) rows.append(QVariantMap{{"html", preview(body)}});
        prose.clear();
    };
    const auto lines = text.split('\n');
    QHash<QString, int> occurrences;
    for (int i = 0; i < lines.size(); ++i) {
        const auto& line = lines[i];
        const auto found = Fence(line, fence) ? QVariantList{} : matches(line, false);
        if (found.isEmpty()) {
            prose.append(line);
            continue;
        }
        flush();
        auto row = found.front().toMap();
        row["line"] = i;
        row["occurrence"] = occurrences[row.value("blockId").toString()]++;
        rows.append(row);
    }
    flush();
    return rows;
}
} // namespace blaze
