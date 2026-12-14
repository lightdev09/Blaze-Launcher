#include "debug/crash_analyzer.h"

#include <miniz.h>
#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <map>
#include <regex>
#include <set>
#include <sstream>
#include <unordered_map>
#include <unordered_set>

namespace blaze::debug {

namespace {

using json = nlohmann::json;

std::string ToLower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string Trim(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

std::vector<std::string> SplitLines(const std::string& text) {
    std::vector<std::string> out;
    std::istringstream iss(text);
    std::string line;
    while (std::getline(iss, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        out.push_back(std::move(line));
    }
    return out;
}

bool ExtractZipEntryToString(mz_zip_archive& zip, const char* entry_name, std::string& out) {
    int idx = mz_zip_reader_locate_file(&zip, entry_name, nullptr, 0);
    if (idx < 0) return false;
    size_t sz = 0;
    void* buf = mz_zip_reader_extract_to_heap(&zip, static_cast<mz_uint>(idx), &sz, 0);
    if (!buf) return false;
    out.assign(static_cast<const char*>(buf), sz);
    mz_free(buf);
    return true;
}

bool IsIgnoredSystemPackage(const std::string& pkg_lower) {
    static const char* kIgnored[] = {
        "java.", "javax.", "jdk.", "sun.", "com.sun.",
        "net.minecraft.", "com.mojang.", "org.lwjgl.",
        "org.apache.", "org.slf4j.", "com.google.", "io.netty.",
        "it.unimi.", "org.spongepowered.", "org.objectweb.",
        "net.fabricmc.loader.", "net.fabricmc.tinyremapper.", "net.fabricmc.accesswidener.",
        "net.minecraftforge.fml.", "net.minecraftforge.eventbus.",
        "net.neoforged.fml.", "net.neoforged.bus.", "net.neoforged.jarjar.",
        "cpw.mods.", "org.quiltmc.loader.", "kotlin.", "kotlinx.",
        "org.joml.", "oshi.", "com.electronwill.", "com.typesafe.",
        "org.yaml.", "org.codehaus.", "org.antlr.", "META-INF."
    };
    for (const char* p : kIgnored) {
        if (pkg_lower.rfind(p, 0) == 0) return true;
    }
    return false;
}

bool IsIgnoredModId(const std::string& id_lower) {
    static const std::unordered_set<std::string> kBuiltins = {
        "minecraft", "java", "fabricloader", "fabric-loader", "quilt_loader",
        "forge", "neoforge", "fml", "mixinextras", "mixin"
    };
    return id_lower.empty() || kBuiltins.count(id_lower) > 0;
}

std::string CleanModDisplayFromFile(const std::string& fn) {
    std::string s = fn;
    auto ends = [](const std::string& a, const std::string& b) {
        return a.size() >= b.size() && ToLower(a.substr(a.size() - b.size())) == b;
    };
    if (ends(s, ".disabled")) s.resize(s.size() - 9);
    if (ends(s, ".jar")) s.resize(s.size() - 4);
    return s;
}

void ParseModsToml(const std::string& toml_text, IndexedMod& mod) {
    auto lines = SplitLines(toml_text);
    bool in_mods_block = false;
    for (const auto& raw : lines) {
        std::string line = Trim(raw);
        if (line.empty() || line[0] == '#') continue;
        if (line.rfind("[[mods]]", 0) == 0) {
            in_mods_block = true;
            continue;
        }
        if (line[0] == '[') {
            in_mods_block = false;
            continue;
        }
        if (!in_mods_block) continue;

        auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string key = Trim(line.substr(0, eq));
        std::string val = Trim(line.substr(eq + 1));
        auto hash_pos = val.find('#');
        if (hash_pos != std::string::npos) val = Trim(val.substr(0, hash_pos));
        if (val.size() >= 2 && ((val.front() == '"' && val.back() == '"') ||
                                (val.front() == '\'' && val.back() == '\''))) {
            val = val.substr(1, val.size() - 2);
        }
        if (key == "modId" && !val.empty()) {
            std::string lid = ToLower(val);
            if (mod.mod_id.empty()) mod.mod_id = lid;
            mod.all_mod_ids.push_back(lid);
        } else if (key == "displayName" && mod.display_name.empty() && !val.empty()) {
            mod.display_name = val;
        } else if (key == "version" && mod.version.empty() && !val.empty() && val.find("${") == std::string::npos) {
            mod.version = val;
        }
    }
}

void ParseManifest(const std::string& manifest_text, IndexedMod& mod) {
    // Handle RFC-style wrapped manifest lines (lines starting with space continue previous)
    auto raw_lines = SplitLines(manifest_text);
    std::vector<std::string> lines;
    for (const auto& l : raw_lines) {
        if (!l.empty() && l[0] == ' ' && !lines.empty()) {
            lines.back() += l.substr(1);
        } else {
            lines.push_back(l);
        }
    }
    for (const auto& l : lines) {
        auto colon = l.find(':');
        if (colon == std::string::npos) continue;
        std::string k = ToLower(Trim(l.substr(0, colon)));
        std::string v = Trim(l.substr(colon + 1));
        if (k == "mixinconfigs" && !v.empty()) {
            std::istringstream ss(v);
            std::string item;
            while (std::getline(ss, item, ',')) {
                std::string m = ToLower(Trim(item));
                if (!m.empty()) mod.mixin_configs.push_back(m);
            }
        } else if (k == "implementation-version" && mod.version.empty() && !v.empty()) {
            mod.version = v;
        }
    }
}

int JavaVersionFromClassFileMajor(int major) {
    // Java class file major version = 44 + Java version (e.g. 52=8, 61=17, 65=21, 69=25)
    if (major >= 45 && major <= 80) return major - 44;
    return 0;
}

std::string NormalizeLoader(const std::string& loader) {
    std::string l = ToLower(Trim(loader));
    if (l.find("neoforge") != std::string::npos) return "neoforge";
    if (l.find("forge") != std::string::npos) return "forge";
    if (l.find("quilt") != std::string::npos) return "quilt";
    if (l.find("fabric") != std::string::npos) return "fabric";
    return "vanilla";
}

struct ModLookup {
    const std::vector<IndexedMod>& mods;
    std::unordered_map<std::string, const IndexedMod*> by_id;
    std::unordered_map<std::string, const IndexedMod*> by_mixin;
    std::unordered_map<std::string, const IndexedMod*> by_file;
    std::unordered_map<std::string, const IndexedMod*> by_name;
    // package prefix (dot-separated lowercase) -> mod (prefer most specific)
    std::vector<std::pair<std::string, const IndexedMod*>> pkg_prefixes;

    explicit ModLookup(const std::vector<IndexedMod>& m) : mods(m) {
        for (const auto& mod : mods) {
            if (!mod.mod_id.empty()) by_id[ToLower(mod.mod_id)] = &mod;
            for (const auto& aid : mod.all_mod_ids) {
                if (!aid.empty()) by_id[ToLower(aid)] = &mod;
            }
            for (const auto& mc : mod.mixin_configs) {
                if (!mc.empty()) by_mixin[ToLower(mc)] = &mod;
            }
            by_file[ToLower(mod.file_name)] = &mod;
            by_file[ToLower(CleanModDisplayFromFile(mod.file_name))] = &mod;
            if (!mod.display_name.empty()) {
                by_name[ToLower(mod.display_name)] = &mod;
            }
            for (const auto& pkg : mod.packages) {
                if (!pkg.empty()) pkg_prefixes.emplace_back(pkg, &mod);
            }
        }
        // Sort package prefixes longest-first for exact attribution
        std::sort(pkg_prefixes.begin(), pkg_prefixes.end(),
                  [](const auto& a, const auto& b) { return a.first.size() > b.first.size(); });
    }

    const IndexedMod* FindById(const std::string& raw) const {
        std::string k = ToLower(Trim(raw));
        if (k.empty()) return nullptr;
        auto it = by_id.find(k);
        if (it != by_id.end()) return it->second;
        // Also try replacing '-' with '_' and vice versa
        std::string alt = k;
        std::replace(alt.begin(), alt.end(), '-', '_');
        it = by_id.find(alt);
        if (it != by_id.end()) return it->second;
        std::replace(alt.begin(), alt.end(), '_', '-');
        it = by_id.find(alt);
        if (it != by_id.end()) return it->second;
        auto nit = by_name.find(k);
        if (nit != by_name.end()) return nit->second;
        return nullptr;
    }

    const IndexedMod* FindByMixin(const std::string& mixin_json) const {
        std::string k = ToLower(Trim(mixin_json));
        auto slash = k.rfind('/');
        if (slash != std::string::npos) k = k.substr(slash + 1);
        auto it = by_mixin.find(k);
        if (it != by_mixin.end()) return it->second;
        // Fallback: prefix before ".mixins.json" or "mixins."
        std::string stem = k;
        auto pos = stem.find(".mixins.json");
        if (pos != std::string::npos) stem = stem.substr(0, pos);
        pos = stem.find("mixins.");
        if (pos == 0) stem = stem.substr(7);
        pos = stem.find(".json");
        if (pos != std::string::npos) stem = stem.substr(0, pos);
        return FindById(stem);
    }

    const IndexedMod* FindByFile(const std::string& fname) const {
        std::string k = ToLower(Trim(fname));
        auto slash = k.find_last_of("/\\");
        if (slash != std::string::npos) k = k.substr(slash + 1);
        auto it = by_file.find(k);
        if (it != by_file.end()) return it->second;
        for (const auto& mod : mods) {
            if (ToLower(mod.file_name).find(k) != std::string::npos && k.size() >= 4) {
                return &mod;
            }
        }
        return nullptr;
    }

    const IndexedMod* FindByJavaClass(const std::string& fqcn) const {
        std::string k = ToLower(Trim(fqcn));
        // Strip leading loader module prefixes like "knot//" or "TRANSFORMER/modid@ver/"
        auto dbl = k.find("//");
        if (dbl != std::string::npos) k = k.substr(dbl + 2);
        auto slash = k.rfind('/');
        if (slash != std::string::npos) k = k.substr(slash + 1);
        if (IsIgnoredSystemPackage(k)) return nullptr;
        for (const auto& [prefix, mod] : pkg_prefixes) {
            if (k.size() > prefix.size() && k.rfind(prefix, 0) == 0 &&
                (k[prefix.size()] == '.' || k[prefix.size()] == '$')) {
                return mod;
            }
        }
        return nullptr;
    }
};

void AddOrMergeSuspect(std::vector<SuspectMod>& suspects,
                       const IndexedMod* mod,
                       const std::string& fallback_id,
                       const std::string& fallback_name,
                       const std::string& role,
                       const std::string& confidence,
                       const std::string& reason,
                       int score,
                       const std::string& suggested_action = "",
                       const std::string& target_version_hint = "",
                       const std::string& target_search_hint = "",
                       const std::string& exact_solution = "") {
    std::string key_id = mod ? ToLower(mod->mod_id) : ToLower(fallback_id);
    std::string key_file = mod ? ToLower(mod->file_name) : "";
    for (auto& existing : suspects) {
        bool same = (!key_file.empty() && ToLower(existing.file_name) == key_file) ||
                    (!key_id.empty() && ToLower(existing.mod_id) == key_id);
        if (same) {
            if (score > existing.score) {
                existing.score = score;
                existing.role = role;
                existing.confidence = confidence;
                if (!reason.empty()) existing.reason = reason;
            } else if (existing.reason.empty() && !reason.empty()) {
                existing.reason = reason;
            }
            if (!suggested_action.empty() && (existing.suggested_action.empty() || score >= existing.score)) {
                existing.suggested_action = suggested_action;
            }
            if (!target_version_hint.empty() && existing.target_version_hint.empty()) {
                existing.target_version_hint = target_version_hint;
            }
            if (!target_search_hint.empty() && existing.target_search_hint.empty()) {
                existing.target_search_hint = target_search_hint;
            }
            if (!exact_solution.empty() && existing.exact_solution.empty()) {
                existing.exact_solution = exact_solution;
            }
            return;
        }
    }
    SuspectMod s;
    if (mod) {
        s.mod_id = mod->mod_id;
        s.display_name = mod->display_name.empty() ? CleanModDisplayFromFile(mod->file_name) : mod->display_name;
        s.version = mod->version;
        s.file_name = mod->file_name;
        s.installed = true;
        s.enabled = mod->enabled;
    } else {
        s.mod_id = fallback_id;
        s.display_name = fallback_name.empty() ? fallback_id : fallback_name;
        s.installed = false;
        s.enabled = false;
    }
    s.role = role;
    s.confidence = confidence;
    s.reason = reason;
    s.suggested_action = suggested_action;
    s.target_version_hint = target_version_hint;
    s.target_search_hint = target_search_hint;
    s.exact_solution = exact_solution;
    s.score = score;
    suspects.push_back(std::move(s));
}

// Strips leading "[InstanceName] " tag added by Blaze's live console while preserving indentation after it.
std::string StripInstancePrefix(const std::string& line, const std::string& instance_name) {
    if (!instance_name.empty()) {
        std::string prefix = "[" + instance_name + "] ";
        if (line.size() >= prefix.size() && ToLower(line.substr(0, prefix.size())) == ToLower(prefix)) {
            return line.substr(prefix.size());
        }
    }
    return line;
}

// Strips leading "[HH:MM:SS] [Thread/LEVEL]: " or "[HH:MM:SS] [Thread/LEVEL] (Source): " log4j headers.
std::string StripLogHeader(const std::string& line) {
    static const std::regex hdr_re(
        R"(^\s*(?:\[\d{2}:\d{2}:\d{2}(?:\.\d+)?\]\s*)?(?:\[[^\]]+/(?:INFO|WARN|ERROR|FATAL|DEBUG|TRACE)\](?:\s*\([^\)]*\))?:\s*))",
        std::regex::icase);
    return std::regex_replace(line, hdr_re, "");
}

std::string NormalizeForDedup(const std::string& line, const std::string& instance_name = "") {
    std::string s = StripLogHeader(StripInstancePrefix(line, instance_name));
    std::string out;
    out.reserve(s.size());
    bool prev_ws = true;
    for (char c : s) {
        if (std::isspace(static_cast<unsigned char>(c))) {
            if (!prev_ws) {
                out.push_back(' ');
                prev_ws = true;
            }
        } else {
            out.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
            prev_ws = false;
        }
    }
    if (!out.empty() && out.back() == ' ') out.pop_back();
    return out;
}

int MeasureIndent(const std::string& s) {
    int col = 0;
    for (char c : s) {
        if (c == '\t') col += 4;
        else if (c == ' ') col += 1;
        else break;
    }
    return col;
}

void ExtractVersionHint(const std::string& spec, std::string& out_label, std::string& out_search) {
    out_label.clear();
    out_search.clear();
    std::smatch m;
    static const std::regex major_minor_x(R"((\d+\.\d+)\.x\b)", std::regex::icase);
    static const std::regex major_x(R"((\d+)\.x\b)", std::regex::icase);
    static const std::regex ver_later(R"(version\s+([0-9][0-9A-Za-z._+\-]*)\s+or\s+later)", std::regex::icase);
    static const std::regex ver_earlier(R"(version\s+([0-9][0-9A-Za-z._+\-]*)\s+or\s+earlier)", std::regex::icase);
    static const std::regex ver_between(R"(between\s+([0-9][0-9A-Za-z._+\-]*)\s+and\s+([0-9][0-9A-Za-z._+\-]*))", std::regex::icase);
    static const std::regex ver_exact(R"(version\s+([0-9][0-9A-Za-z._+\-]*))", std::regex::icase);

    if (std::regex_search(spec, m, major_minor_x)) {
        out_label = m[1].str() + ".x";
        out_search = m[1].str() + ".";
    } else if (std::regex_search(spec, m, major_x)) {
        out_label = m[1].str() + ".x";
        out_search = m[1].str() + ".";
    } else if (std::regex_search(spec, m, ver_between)) {
        out_label = m[1].str() + " - " + m[2].str();
    } else if (std::regex_search(spec, m, ver_later)) {
        out_label = m[1].str() + "+";
    } else if (std::regex_search(spec, m, ver_earlier)) {
        out_label = "<=" + m[1].str();
    } else if (std::regex_search(spec, m, ver_exact)) {
        out_label = m[1].str();
        out_search = m[1].str();
    }
}

void PushEvidenceUnique(std::vector<std::string>& ev,
                        const std::string& line,
                        const std::string& instance_name = "",
                        size_t max_lines = 10) {
    std::string cleaned = Trim(StripInstancePrefix(line, instance_name));
    if (cleaned.empty() || ev.size() >= max_lines) return;
    if (cleaned.size() > 220) cleaned = cleaned.substr(0, 217) + "...";
    const std::string key = NormalizeForDedup(cleaned, instance_name);
    if (key.empty()) return;
    for (const auto& existing : ev) {
        if (NormalizeForDedup(existing, instance_name) == key) return;
    }
    ev.push_back(std::move(cleaned));
}

// Scan stacktrace frames ("at ...") and score every installed mod referenced
void ScanStacktraceModAttribution(const std::vector<std::string>& lines,
                                  const ModLookup& lookup,
                                  std::vector<SuspectMod>& suspects,
                                  std::vector<std::string>& evidence,
                                  const std::string& base_reason,
                                  int base_score) {
    // Find the last "Caused by:" block first (root cause is usually deepest Caused by),
    // otherwise scan around the main Exception/Error line.
    size_t start_idx = 0;
    for (size_t i = 0; i < lines.size(); ++i) {
        if (lines[i].find("Caused by:") != std::string::npos) {
            start_idx = i;
        }
    }
    if (start_idx == 0) {
        for (size_t i = 0; i < lines.size(); ++i) {
            if (lines[i].find("Exception") != std::string::npos ||
                lines[i].find("Error:") != std::string::npos ||
                lines[i].find("java.lang.") != std::string::npos) {
                start_idx = i;
                break;
            }
        }
    }

    static const std::regex at_re(R"(\bat\s+([^\s(]+)\()");
    static const std::regex forge_mod_re(R"(\[([^\]]+\.jar)[^\]]*\])");
    static const std::regex mixin_frame_re(R"(from mod ([A-Za-z0-9_\-]+))", std::regex::icase);
    static const std::regex mixin_json_re(R"(([A-Za-z0-9_.\-]+\.mixins?\.json))", std::regex::icase);

    int frame_rank = 0;
    auto scan_range = [&](size_t from, size_t to, int bonus) {
        for (size_t i = from; i < to && i < lines.size(); ++i) {
            const std::string& l = lines[i];
            std::smatch m;

            // 1) Explicit "from mod <id>" in Mixin/Fabric stack traces
            if (std::regex_search(l, m, mixin_frame_re)) {
                std::string mid = m[1].str();
                if (!IsIgnoredModId(ToLower(mid))) {
                    const auto* mod = lookup.FindById(mid);
                    AddOrMergeSuspect(suspects, mod, mid, mid,
                                      frame_rank == 0 ? "Primary Culprit" : "Suspected",
                                      frame_rank == 0 ? "High" : "Medium",
                                      base_reason + " (from mod '" + mid + "')",
                                      base_score + bonus + std::max(0, 20 - frame_rank * 3));
                    PushEvidenceUnique(evidence, l);
                    ++frame_rank;
                    continue;
                }
            }

            // 2) Mixin JSON filename anywhere in frame/error
            if (std::regex_search(l, m, mixin_json_re)) {
                const auto* mod = lookup.FindByMixin(m[1].str());
                if (mod) {
                    AddOrMergeSuspect(suspects, mod, mod->mod_id, mod->display_name,
                                      frame_rank == 0 ? "Primary Culprit" : "Suspected",
                                      "High",
                                      "Mixin config '" + m[1].str() + "' in crash stack",
                                      base_score + bonus + 18 - std::min(15, frame_rank * 2));
                    PushEvidenceUnique(evidence, l);
                    ++frame_rank;
                }
            }

            // 3) Forge/NeoForge JAR tag in stack frame: [create-1.20.1.jar%23192!/:...]
            if (std::regex_search(l, m, forge_mod_re)) {
                const auto* mod = lookup.FindByFile(m[1].str());
                if (mod) {
                    AddOrMergeSuspect(suspects, mod, mod->mod_id, mod->display_name,
                                      frame_rank == 0 ? "Primary Culprit" : "Suspected",
                                      frame_rank == 0 ? "High" : "Medium",
                                      base_reason + " in " + mod->file_name,
                                      base_score + bonus + std::max(0, 15 - frame_rank * 3));
                    PushEvidenceUnique(evidence, l);
                    ++frame_rank;
                    continue;
                }
            }

            // 4) Java package attribution from "at com.foo.bar.Class.method("
            if (std::regex_search(l, m, at_re)) {
                std::string fq = m[1].str();
                const auto* mod = lookup.FindByJavaClass(fq);
                if (mod) {
                    AddOrMergeSuspect(suspects, mod, mod->mod_id, mod->display_name,
                                      frame_rank == 0 ? "Primary Culprit" : "Suspected",
                                      frame_rank == 0 ? "High" : "Medium",
                                      base_reason + " at " + fq,
                                      base_score + bonus + std::max(0, 16 - frame_rank * 3));
                    PushEvidenceUnique(evidence, l);
                    ++frame_rank;
                }
            }
        }
    };

    // Prioritize the deepest Caused-by block first, then scan the full log for additional clues
    scan_range(start_idx, std::min(lines.size(), start_idx + 45), 15);
    if (start_idx > 0) {
        scan_range(0, start_idx, 0);
    }
}

std::string BuildSimplifiedReport(const CrashDiagnosis& d, const CrashAnalysisContext& ctx) {
    std::ostringstream os;
    os << "=== Blaze Launcher Crash Diagnosis ===\n";
    if (!ctx.instance_name.empty()) {
        os << "Instance: " << ctx.instance_name << " (" << ctx.loader << " " << ctx.mc_version
           << ", " << ctx.ram_mb << " MB RAM)\n";
    }
    if (!d.analyzed_source.empty()) {
        os << "Log Source: " << d.analyzed_source << "\n";
    }
    os << "Category: " << d.category_label << " [" << d.confidence << " Confidence]\n";
    os << "Issue: " << d.title << "\n";
    os << "Explanation: " << d.summary << "\n";
    if (!d.suspects.empty()) {
        os << "\nIdentified Mod(s):\n";
        for (const auto& s : d.suspects) {
            os << "  - [" << s.role << "] " << s.display_name;
            if (!s.version.empty()) os << " (" << s.version << ")";
            if (!s.file_name.empty()) os << " -> " << s.file_name;
            if (!s.reason.empty()) os << " | " << s.reason;
            os << "\n";
        }
    }
    if (!d.recommendations.empty()) {
        os << "\nRecommended Fixes:\n";
        for (size_t i = 0; i < d.recommendations.size(); ++i) {
            os << "  " << (i + 1) << ". " << d.recommendations[i] << "\n";
        }
    }
    if (!d.evidence_lines.empty()) {
        os << "\nKey Log Evidence:\n";
        for (const auto& e : d.evidence_lines) {
            os << "  > " << e << "\n";
        }
    }
    return os.str();
}

} // namespace

std::vector<IndexedMod> CrashAnalyzer::IndexInstanceMods(const std::filesystem::path& game_dir) {
    std::vector<IndexedMod> result;
    std::error_code ec;
    auto mods_dir = game_dir / "mods";
    if (!std::filesystem::exists(mods_dir, ec) || !std::filesystem::is_directory(mods_dir, ec)) {
        return result;
    }

    for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string fn_low = ToLower(fn);
        bool is_jar = fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".jar";
        bool is_dis = fn_low.size() > 13 && fn_low.substr(fn_low.size() - 13) == ".jar.disabled";
        if (!is_jar && !is_dis) continue;

        IndexedMod mod;
        mod.file_name = fn;
        mod.enabled = is_jar;
        mod.loader_type = "unknown";

        mz_zip_archive zip{};
        std::string path_str = entry.path().string();
        if (mz_zip_reader_init_file(&zip, path_str.c_str(), 0)) {
            std::string meta;
            if (ExtractZipEntryToString(zip, "fabric.mod.json", meta)) {
                mod.loader_type = "fabric";
                try {
                    auto j = json::parse(meta, nullptr, false);
                    if (j.is_object()) {
                        mod.mod_id = ToLower(j.value("id", ""));
                        if (!mod.mod_id.empty()) mod.all_mod_ids.push_back(mod.mod_id);
                        mod.display_name = j.value("name", "");
                        mod.version = j.value("version", "");
                        if (j.contains("provides") && j["provides"].is_array()) {
                            for (const auto& p : j["provides"]) {
                                if (p.is_string()) mod.all_mod_ids.push_back(ToLower(p.get<std::string>()));
                            }
                        }
                        if (j.contains("mixins") && j["mixins"].is_array()) {
                            for (const auto& mx : j["mixins"]) {
                                if (mx.is_string()) {
                                    mod.mixin_configs.push_back(ToLower(mx.get<std::string>()));
                                } else if (mx.is_object() && mx.contains("config") && mx["config"].is_string()) {
                                    mod.mixin_configs.push_back(ToLower(mx["config"].get<std::string>()));
                                }
                            }
                        }
                    }
                } catch (...) {}
            } else if (ExtractZipEntryToString(zip, "quilt.mod.json", meta)) {
                mod.loader_type = "quilt";
                try {
                    auto j = json::parse(meta, nullptr, false);
                    if (j.is_object() && j.contains("quilt_loader") && j["quilt_loader"].is_object()) {
                        const auto& ql = j["quilt_loader"];
                        mod.mod_id = ToLower(ql.value("id", ""));
                        if (!mod.mod_id.empty()) mod.all_mod_ids.push_back(mod.mod_id);
                        mod.version = ql.value("version", "");
                        if (ql.contains("metadata") && ql["metadata"].is_object()) {
                            mod.display_name = ql["metadata"].value("name", "");
                        }
                    }
                    if (j.contains("mixin")) {
                        if (j["mixin"].is_string()) mod.mixin_configs.push_back(ToLower(j["mixin"].get<std::string>()));
                        else if (j["mixin"].is_array()) {
                            for (const auto& mx : j["mixin"]) {
                                if (mx.is_string()) mod.mixin_configs.push_back(ToLower(mx.get<std::string>()));
                            }
                        }
                    }
                } catch (...) {}
            } else if (ExtractZipEntryToString(zip, "META-INF/neoforge.mods.toml", meta)) {
                mod.loader_type = "neoforge";
                ParseModsToml(meta, mod);
            } else if (ExtractZipEntryToString(zip, "META-INF/mods.toml", meta)) {
                mod.loader_type = "forge";
                ParseModsToml(meta, mod);
            }

            std::string manifest;
            if (ExtractZipEntryToString(zip, "META-INF/MANIFEST.MF", manifest)) {
                ParseManifest(manifest, mod);
            }

            // Collect top-level 2- and 3-segment Java package prefixes from .class entries
            std::unordered_set<std::string> pkg_set;
            mz_uint n = mz_zip_reader_get_num_files(&zip);
            for (mz_uint i = 0; i < n; ++i) {
                mz_zip_archive_file_stat st{};
                if (!mz_zip_reader_file_stat(&zip, i, &st)) continue;
                std::string ename(st.m_filename);
                std::replace(ename.begin(), ename.end(), '\\', '/');

                // Catch mixin JSONs sitting at root even if manifest omitted them
                std::string elow = ToLower(ename);
                if (elow.find('/') == std::string::npos &&
                    (elow.find("mixin") != std::string::npos) &&
                    elow.size() > 5 && elow.substr(elow.size() - 5) == ".json") {
                    mod.mixin_configs.push_back(elow);
                }

                if (ename.size() <= 6 || ename.substr(ename.size() - 6) != ".class") continue;
                auto last_slash = ename.rfind('/');
                if (last_slash == std::string::npos) continue;
                std::string dir = ename.substr(0, last_slash);
                std::replace(dir.begin(), dir.end(), '/', '.');
                std::string dir_low = ToLower(dir);
                if (IsIgnoredSystemPackage(dir_low + ".")) continue;

                // Keep up to 3 package segments (e.g. com.simibubi.create or net.caffeinemc.mods)
                int dots = 0;
                size_t cut3 = dir_low.size();
                size_t cut2 = dir_low.size();
                for (size_t k = 0; k < dir_low.size(); ++k) {
                    if (dir_low[k] == '.') {
                        ++dots;
                        if (dots == 2) cut2 = k;
                        if (dots == 3) { cut3 = k; break; }
                    }
                }
                if (dots >= 2) {
                    pkg_set.insert(dir_low.substr(0, cut3));
                } else if (dots == 1 && cut2 >= 5) {
                    pkg_set.insert(dir_low.substr(0, cut2));
                }
            }
            mod.packages.assign(pkg_set.begin(), pkg_set.end());
            mz_zip_reader_end(&zip);
        }

        if (mod.display_name.empty()) {
            mod.display_name = CleanModDisplayFromFile(fn);
        }
        if (mod.mod_id.empty()) {
            mod.mod_id = ToLower(CleanModDisplayFromFile(fn));
        }
        result.push_back(std::move(mod));
    }

    return result;
}

CrashDiagnosis CrashAnalyzer::Analyze(const std::string& log_text,
                                      const CrashAnalysisContext& ctx) {
    CrashDiagnosis d;
    d.analyzed_source = ctx.source_label;
    d.severity = "ok";
    d.confidence = "High";

    auto indexed_mods = IndexInstanceMods(ctx.game_dir);
    ModLookup lookup(indexed_mods);
    auto lines = SplitLines(log_text);
    const std::string low = ToLower(log_text);

    // Quick check for suspected mods header in Minecraft crash reports
    // e.g. "Suspected Mods: Sodium (sodium), Iris (iris)"
    {
        static const std::regex susp_line_re(R"(Suspected Mods?:\s*(.+))", std::regex::icase);
        static const std::regex paren_id_re(R"(\(([A-Za-z0-9_\-]+)\))");
        for (const auto& l : lines) {
            std::smatch m;
            if (std::regex_search(l, m, susp_line_re)) {
                std::string body = m[1].str();
                std::string body_low = ToLower(body);
                if (body_low.find("none") == std::string::npos && body_low.find("unknown") == std::string::npos) {
                    PushEvidenceUnique(d.evidence_lines, l);
                    auto begin = std::sregex_iterator(body.begin(), body.end(), paren_id_re);
                    auto end = std::sregex_iterator();
                    for (auto it = begin; it != end; ++it) {
                        std::string mid = (*it)[1].str();
                        if (!IsIgnoredModId(ToLower(mid))) {
                            const auto* mod = lookup.FindById(mid);
                            AddOrMergeSuspect(d.suspects, mod, mid, mid, "Primary Culprit", "High",
                                              "Explicitly flagged in Minecraft crash report 'Suspected Mods'", 75);
                        }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // 1. MEMORY / OUT-OF-MEMORY CRISIS
    // -------------------------------------------------------------------------
    if (low.find("java.lang.outofmemoryerror") != std::string::npos ||
        low.find("gc overhead limit exceeded") != std::string::npos ||
        low.find("could not reserve enough space for") != std::string::npos ||
        ctx.exit_code == -805306369) {
        d.has_crash = true;
        d.category = "out_of_memory";
        d.category_label = "OUT OF MEMORY";
        d.severity = "critical";
        d.confidence = "High";
        bool is_metaspace = low.find("metaspace") != std::string::npos;
        bool is_direct = low.find("direct buffer memory") != std::string::npos;
        int target_ram = std::min(16384, std::max(4096, ctx.ram_mb + 2048));
        d.recommended_ram_mb = target_ram;

        if (is_metaspace) {
            d.title = "JVM ran out of Metaspace memory while loading mod classes";
            d.summary = "The modpack loaded more classes than the configured Metaspace limit allows.";
            d.recommendations = {
                "Remove any custom -XX:MaxMetaspaceSize JVM argument or raise it (e.g. -XX:MaxMetaspaceSize=512M).",
                "Increase allocated RAM to " + std::to_string(target_ram / 1024) + " GB in Instance Settings -> Java & Memory."
            };
        } else if (is_direct) {
            d.title = "Graphics / Direct Buffer memory exhausted";
            d.summary = "Shaderpacks, high-resolution resource packs, or rendering mods exhausted off-heap Direct Buffer memory.";
            d.recommendations = {
                "Lower render distance or shader shadow resolution.",
                "Increase allocated RAM to " + std::to_string(target_ram / 1024) + " GB or add -XX:MaxDirectMemorySize=1G."
            };
        } else {
            d.title = "Minecraft ran out of allocated RAM (" + std::to_string(ctx.ram_mb) + " MB)";
            d.summary = "The JVM hit its maximum heap limit (OutOfMemoryError) while running this instance. Heavy modpacks, high render distances, or shaders need more heap memory.";
            d.recommendations = {
                "Increase instance RAM from " + std::to_string(ctx.ram_mb) + " MB to " + std::to_string(target_ram) + " MB.",
                "If RAM is already 8+ GB, check for a mod memory leak or reduce render distance / high-res resource packs."
            };
        }

        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("outofmemoryerror") != std::string::npos ||
                ll.find("gc overhead") != std::string::npos ||
                ll.find("could not reserve enough space") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }
        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, "Active during OutOfMemoryError", 45);
    }

    // -------------------------------------------------------------------------
    // 2. FABRIC / QUILT / FORGE / NEOFORGE MISSING OR INCOMPATIBLE DEPENDENCY
    // -------------------------------------------------------------------------
    else if (low.find("incompatible mods found!") != std::string::npos ||
             low.find("mod resolution failed") != std::string::npos ||
             low.find("unmet dependency listing:") != std::string::npos ||
             low.find("missing or unsupported mandatory dependencies:") != std::string::npos ||
             low.find("could not find required mod:") != std::string::npos ||
             low.find("a potential solution has been determined") != std::string::npos) {
        d.has_crash = true;
        d.category = "missing_dependency";
        d.category_label = "MISSING / INCOMPATIBLE DEPENDENCY";
        d.severity = "critical";
        d.confidence = "High";

        struct SolutionEntry {
            std::string text;
            std::vector<std::string> sub_items;
            std::string formatted;
        };

        std::vector<SolutionEntry> solution_entries;
        std::unordered_set<std::string> seen_solutions;
        std::vector<std::string> detail_entries;
        std::unordered_set<std::string> seen_details;

        auto push_solution = [&](const SolutionEntry& entry) {
            std::string key = NormalizeForDedup(entry.formatted);
            if (key.empty() || seen_solutions.count(key)) return;
            seen_solutions.insert(key);
            solution_entries.push_back(entry);
        };
        auto push_detail = [&](const std::string& text) {
            std::string clean = Trim(text);
            if (clean.empty()) return;
            std::string key = NormalizeForDedup(clean);
            if (key.empty() || seen_details.count(key)) return;
            seen_details.insert(key);
            detail_entries.push_back(clean);
        };

        // Pass A: Parse Fabric / Quilt structured "A potential solution..." & "More details:" blocks
        enum class FabricSection { None, Solution, Details };
        FabricSection sec = FabricSection::None;
        bool has_pending_sol = false;
        SolutionEntry pending_sol;
        int pending_sol_indent = -1;

        auto flush_pending_sol = [&]() {
            if (!has_pending_sol) return;
            pending_sol.formatted = pending_sol.text;
            if (!pending_sol.sub_items.empty()) {
                if (!pending_sol.formatted.empty() && pending_sol.formatted.back() != ':') {
                    pending_sol.formatted += ":";
                }
                pending_sol.formatted += " ";
                for (size_t k = 0; k < pending_sol.sub_items.size(); ++k) {
                    if (k > 0) pending_sol.formatted += ", ";
                    pending_sol.formatted += pending_sol.sub_items[k];
                }
            }
            push_solution(pending_sol);
            has_pending_sol = false;
            pending_sol = SolutionEntry{};
            pending_sol_indent = -1;
        };

        for (const auto& raw_line : lines) {
            const std::string no_inst = StripInstancePrefix(raw_line, ctx.instance_name);
            const std::string no_hdr = StripLogHeader(no_inst);
            const std::string trimmed = Trim(no_hdr);
            const std::string tlow = ToLower(trimmed);

            if (tlow.find("a potential solution has been determined") != std::string::npos) {
                flush_pending_sol();
                sec = FabricSection::Solution;
                continue;
            }
            if (tlow == "more details:" || tlow.rfind("more details:", 0) == 0) {
                flush_pending_sol();
                sec = FabricSection::Details;
                continue;
            }
            if (trimmed.empty() ||
                tlow.rfind("at net.fabricmc.", 0) == 0 ||
                tlow.rfind("at org.quiltmc.", 0) == 0 ||
                tlow.rfind("--- ", 0) == 0 ||
                tlow.find("formattedexception") != std::string::npos) {
                flush_pending_sol();
                sec = FabricSection::None;
                continue;
            }

            if (sec == FabricSection::Solution) {
                // Bullet lines start with "- " (or "* ")
                if (trimmed.size() > 2 && (trimmed[0] == '-' || trimmed[0] == '*') && std::isspace(static_cast<unsigned char>(trimmed[1]))) {
                    int indent = MeasureIndent(no_hdr);
                    std::string body = Trim(trimmed.substr(2));
                    if (has_pending_sol && indent > pending_sol_indent) {
                        pending_sol.sub_items.push_back(body);
                    } else {
                        flush_pending_sol();
                        pending_sol.text = body;
                        pending_sol_indent = indent;
                        has_pending_sol = true;
                    }
                    PushEvidenceUnique(d.evidence_lines, raw_line, ctx.instance_name);
                } else {
                    flush_pending_sol();
                    sec = FabricSection::None;
                }
            } else if (sec == FabricSection::Details) {
                if (trimmed.size() > 2 && (trimmed[0] == '-' || trimmed[0] == '*') && std::isspace(static_cast<unsigned char>(trimmed[1]))) {
                    std::string body = Trim(trimmed.substr(2));
                    push_detail(body);
                    PushEvidenceUnique(d.evidence_lines, raw_line, ctx.instance_name);
                } else {
                    sec = FabricSection::None;
                }
            }
        }
        flush_pending_sol();

        // Regexes for Fabric / Quilt solutions & details
        static const std::regex sol_replace_re(
            R"(^Replace\s+(?:mod\s+)?'([^']+)'\s*\(([^)]+)\)\s+([^\s]+)\s+with\s+(.+?)\.?$)",
            std::regex::icase);
        static const std::regex sol_install_named_re(
            R"(^Install\s+(?:mod\s+)?'([^']+)'\s*\(([^)]+)\)(?:,\s*(.+?))?\.?$)",
            std::regex::icase);
        static const std::regex sol_install_id_re(
            R"(^Install\s+([A-Za-z0-9_\-]+)(?:,\s*(.+?))?\.?$)",
            std::regex::icase);
        static const std::regex sol_remove_re(
            R"(^Remove\s+(?:mod\s+)?'([^']+)'\s*\(([^)]+)\)(?:\s+([^\s.]+))?\.?$)",
            std::regex::icase);
        static const std::regex sub_mod_re(R"(^([A-Za-z0-9_\-]+)\s+([^\s]+)$)");

        static const std::regex det_incompat_re(
            R"(Mod\s+'([^']+)'\s*\(([^)]+)\)\s+([^\s]+)\s+(?:is incompatible with|breaks with|conflicts with)\s+(.+?)\s+of\s+(?:mod\s+)?(?:'([^']+)'\s*\(([^)]+)\)|([A-Za-z0-9_\-]+))(?:,\s*(?:yet a conflicting version is present|which is present):\s*([^\r\n!]+))?)",
            std::regex::icase);
        static const std::regex det_req_re(
            R"(Mod\s+'([^']+)'\s*\(([^)]+)\)\s+([^\s]+)\s+requires\s+(.+?)\s+of\s+(?:mod\s+)?(?:'([^']+)'\s*\(([^)]+)\)|([A-Za-z0-9_\-]+))(?:,\s*(which is missing|but only the wrong version is present:\s*[^\r\n!]+))?)",
            std::regex::icase);

        std::string exact_title;
        std::vector<std::string> missing_names;
        std::vector<std::string> requiring_names;

        // Pass B: Extract suspects & exact actions from Fabric solutions
        for (const auto& sol : solution_entries) {
            std::smatch m;
            if (std::regex_search(sol.text, m, sol_replace_re)) {
                std::string name = Trim(m[1].str());
                std::string mid = Trim(m[2].str());
                std::string cur_ver = Trim(m[3].str());
                std::string target_spec = Trim(m[4].str());

                std::string ver_hint, search_hint;
                ExtractVersionHint(target_spec, ver_hint, search_hint);

                if (!IsIgnoredModId(ToLower(mid))) {
                    const auto* mod = lookup.FindById(mid);
                    AddOrMergeSuspect(d.suspects, mod, mid, name,
                                      "Primary Culprit", "High",
                                      sol.formatted, 98,
                                      "switch_version", ver_hint, search_hint, sol.formatted);
                    if (exact_title.empty()) {
                        exact_title = "Replace " + name + " (" + cur_ver + ") with a compatible " +
                                      (ver_hint.empty() ? "version" : (ver_hint + " version"));
                    }
                }
                for (const auto& sub : sol.sub_items) {
                    std::smatch sm;
                    if (std::regex_search(sub, sm, sub_mod_re)) {
                        std::string sub_id = Trim(sm[1].str());
                        std::string sub_ver = Trim(sm[2].str());
                        if (!IsIgnoredModId(ToLower(sub_id))) {
                            const auto* sub_mod = lookup.FindById(sub_id);
                            AddOrMergeSuspect(d.suspects, sub_mod, sub_id, sub_mod ? sub_mod->display_name : sub_id,
                                              "Conflicting Mod", "High",
                                              "Installed " + sub_ver + " conflicts with " + name + " " + cur_ver,
                                              84, "switch_version", "", "", "");
                        }
                    }
                }
            } else if (std::regex_search(sol.text, m, sol_install_named_re)) {
                std::string dep_name = Trim(m[1].str());
                std::string dep_id = Trim(m[2].str());
                std::string ver_spec = m[3].matched ? Trim(m[3].str()) : "any version";
                std::string ver_hint, search_hint;
                ExtractVersionHint(ver_spec, ver_hint, search_hint);
                if (!IsIgnoredModId(ToLower(dep_id))) {
                    const auto* dep_mod = lookup.FindById(dep_id);
                    AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_name,
                                      dep_mod ? "Conflicting Mod" : "Missing Dependency", "High",
                                      sol.formatted, 95,
                                      dep_mod ? "switch_version" : "install", ver_hint, search_hint, sol.formatted);
                    missing_names.push_back(dep_name);
                }
            } else if (std::regex_search(sol.text, m, sol_install_id_re)) {
                std::string dep_id = Trim(m[1].str());
                std::string ver_spec = m[2].matched ? Trim(m[2].str()) : "any version";
                std::string ver_hint, search_hint;
                ExtractVersionHint(ver_spec, ver_hint, search_hint);
                if (!IsIgnoredModId(ToLower(dep_id))) {
                    const auto* dep_mod = lookup.FindById(dep_id);
                    AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_mod ? dep_mod->display_name : dep_id,
                                      dep_mod ? "Conflicting Mod" : "Missing Dependency", "High",
                                      sol.formatted, 95,
                                      dep_mod ? "switch_version" : "install", ver_hint, search_hint, sol.formatted);
                    missing_names.push_back(dep_mod ? dep_mod->display_name : dep_id);
                }
            } else if (std::regex_search(sol.text, m, sol_remove_re)) {
                std::string name = Trim(m[1].str());
                std::string mid = Trim(m[2].str());
                if (!IsIgnoredModId(ToLower(mid))) {
                    const auto* mod = lookup.FindById(mid);
                    AddOrMergeSuspect(d.suspects, mod, mid, name,
                                      "Primary Culprit", "High",
                                      sol.formatted, 96,
                                      "remove", "", "", sol.formatted);
                    if (exact_title.empty()) {
                        exact_title = "Remove incompatible mod: " + name;
                    }
                }
            }
        }

        // Pass C: Extract exact explanations & additional suspects from "More details:"
        for (const auto& det : detail_entries) {
            std::smatch m;
            if (std::regex_search(det, m, det_incompat_re)) {
                std::string a_name = Trim(m[1].str());
                std::string a_id = Trim(m[2].str());
                std::string a_ver = Trim(m[3].str());
                std::string conflict_spec = Trim(m[4].str());
                std::string b_name = m[5].matched ? Trim(m[5].str()) : Trim(m[7].str());
                std::string b_id = m[6].matched ? Trim(m[6].str()) : Trim(m[7].str());
                std::string b_ver = m[8].matched ? Trim(m[8].str()) : "";

                // An incompatibility detail gives the clearest possible headline title
                exact_title = a_name + " (" + a_ver + ") is incompatible with " + b_name +
                              (b_ver.empty() ? "" : (" (" + b_ver + ")"));

                if (!IsIgnoredModId(ToLower(a_id))) {
                    const auto* a_mod = lookup.FindById(a_id);
                    AddOrMergeSuspect(d.suspects, a_mod, a_id, a_name,
                                      "Primary Culprit", "High", det, 97, "switch_version");
                }
                if (!IsIgnoredModId(ToLower(b_id))) {
                    const auto* b_mod = lookup.FindById(b_id);
                    std::string b_hint;
                    if (ToLower(conflict_spec).find("or earlier") != std::string::npos) {
                        std::string v, dummy;
                        ExtractVersionHint(conflict_spec, v, dummy);
                        if (v.rfind("<=", 0) == 0) b_hint = ">" + v.substr(2);
                    }
                    AddOrMergeSuspect(d.suspects, b_mod, b_id, b_name,
                                      "Conflicting Mod", "High",
                                      a_name + " " + a_ver + " is incompatible with " + b_name + " " + conflict_spec +
                                          (b_ver.empty() ? "" : (" (installed: " + b_ver + ")")),
                                      86, "switch_version", b_hint);
                }
            } else if (std::regex_search(det, m, det_req_re)) {
                std::string req_name = Trim(m[1].str());
                std::string req_id = Trim(m[2].str());
                std::string req_ver = Trim(m[3].str());
                std::string ver_spec = Trim(m[4].str());
                std::string dep_name = m[5].matched ? Trim(m[5].str()) : Trim(m[7].str());
                std::string dep_id = m[6].matched ? Trim(m[6].str()) : Trim(m[7].str());
                std::string status = m[8].matched ? Trim(m[8].str()) : "";
                bool is_missing = ToLower(status).find("missing") != std::string::npos;

                std::string ver_hint, search_hint;
                ExtractVersionHint(ver_spec, ver_hint, search_hint);

                const auto* req_mod = lookup.FindById(req_id);
                if (IsIgnoredModId(ToLower(dep_id))) {
                    // Builtin requirement (minecraft / fabricloader / java) -> culprit is req_mod!
                    AddOrMergeSuspect(d.suspects, req_mod, req_id, req_name,
                                      "Primary Culprit", "High", det, 96, "switch_version");
                    if (exact_title.empty()) {
                        exact_title = req_name + " (" + req_ver + ") requires " + dep_name + " " +
                                      (ver_hint.empty() ? ver_spec : ver_hint);
                    }
                } else {
                    const auto* dep_mod = lookup.FindById(dep_id);
                    if (is_missing || !dep_mod) {
                        AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_name,
                                          "Missing Dependency", "High",
                                          "Required by " + req_name + " (" + ver_spec + ")", 94,
                                          "install", ver_hint, search_hint);
                        AddOrMergeSuspect(d.suspects, req_mod, req_id, req_name,
                                          "Requiring Mod", "High", det, 78, "switch_version");
                        missing_names.push_back(dep_name);
                        requiring_names.push_back(req_name);
                    } else {
                        AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_name,
                                          "Conflicting Mod", "High",
                                          req_name + " requires " + ver_spec + " of " + dep_name, 92,
                                          "switch_version", ver_hint, search_hint);
                        AddOrMergeSuspect(d.suspects, req_mod, req_id, req_name,
                                          "Primary Culprit", "High", det, 88, "switch_version");
                        if (exact_title.empty()) {
                            exact_title = req_name + " requires " + dep_name + " " +
                                          (ver_hint.empty() ? ver_spec : ver_hint);
                        }
                    }
                }
            }
        }

        // Pass D: Forge / NeoForge dependency patterns (also fallback for single-line Fabric logs)
        static const std::regex forge_dep_re(
            R"(Mod ID:\s*'([^']+)',\s*Requested by:\s*'([^']+)',\s*Expected range:\s*'([^']+)'(?:,\s*Actual version:\s*'([^']+)')?)",
            std::regex::icase);
        static const std::regex forge_req_line_re(
            R"(Mod\s+([A-Za-z0-9_\-]+)\s+requires\s+([A-Za-z0-9_\-]+)\s+([^\r\n]+))",
            std::regex::icase);
        static const std::regex forge_cur_line_re(
            R"(Currently,\s+([A-Za-z0-9_\-]+)\s+is\s+([^\r\n]+))",
            std::regex::icase);

        for (size_t i = 0; i < lines.size(); ++i) {
            const std::string& raw_l = lines[i];
            const std::string l = StripLogHeader(StripInstancePrefix(raw_l, ctx.instance_name));
            std::smatch m;
            if (std::regex_search(l, m, forge_dep_re)) {
                std::string dep_id = Trim(m[1].str());
                std::string req_id = Trim(m[2].str());
                std::string range = Trim(m[3].str());
                std::string actual = m[4].matched ? Trim(m[4].str()) : "";
                bool is_missing = ToLower(actual).find("missing") != std::string::npos ||
                                  ToLower(actual).find("not installed") != std::string::npos;

                const auto* req_mod = lookup.FindById(req_id);
                const auto* dep_mod = lookup.FindById(dep_id);
                std::string req_disp = req_mod ? req_mod->display_name : req_id;
                std::string dep_disp = dep_mod ? dep_mod->display_name : dep_id;

                std::string det_msg = "Mod '" + req_disp + "' requires '" + dep_disp + "' version " + range +
                                      (actual.empty() ? "" : (" (currently: " + actual + ")")) + ".";
                push_detail(det_msg);

                if (IsIgnoredModId(ToLower(dep_id))) {
                    std::string sol_msg = "Switch '" + req_disp + "' to a version built for " + dep_id + " " + range + ".";
                    SolutionEntry se; se.text = sol_msg; se.formatted = sol_msg; push_solution(se);
                    AddOrMergeSuspect(d.suspects, req_mod, req_id, req_disp,
                                      "Primary Culprit", "High", det_msg, 95, "switch_version", "", "", sol_msg);
                } else if (is_missing || !dep_mod) {
                    std::string sol_msg = "Install '" + dep_disp + "' (" + range + ") required by " + req_disp + ".";
                    SolutionEntry se; se.text = sol_msg; se.formatted = sol_msg; push_solution(se);
                    AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_disp,
                                      "Missing Dependency", "High", det_msg, 94, "install", range, "", sol_msg);
                    AddOrMergeSuspect(d.suspects, req_mod, req_id, req_disp,
                                      "Requiring Mod", "High", det_msg, 78, "switch_version");
                    missing_names.push_back(dep_disp);
                    requiring_names.push_back(req_disp);
                } else {
                    std::string sol_msg = "Switch '" + dep_disp + "' to a version matching " + range + " (required by " + req_disp + ").";
                    SolutionEntry se; se.text = sol_msg; se.formatted = sol_msg; push_solution(se);
                    AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_disp,
                                      "Conflicting Mod", "High", det_msg, 94, "switch_version", range, "", sol_msg);
                    AddOrMergeSuspect(d.suspects, req_mod, req_id, req_disp,
                                      "Primary Culprit", "High", det_msg, 84, "switch_version");
                    if (exact_title.empty()) {
                        exact_title = req_disp + " requires " + dep_disp + " " + range +
                                      (actual.empty() ? "" : (" (installed: " + actual + ")"));
                    }
                }
                PushEvidenceUnique(d.evidence_lines, raw_l, ctx.instance_name);
            } else if (std::regex_search(l, m, forge_req_line_re)) {
                std::string req_id = Trim(m[1].str());
                std::string dep_id = Trim(m[2].str());
                std::string range = Trim(m[3].str());
                std::string actual;
                if (i + 1 < lines.size()) {
                    std::smatch cm;
                    std::string next_l = StripLogHeader(StripInstancePrefix(lines[i + 1], ctx.instance_name));
                    if (std::regex_search(next_l, cm, forge_cur_line_re)) {
                        actual = Trim(cm[2].str());
                    }
                }
                const auto* req_mod = lookup.FindById(req_id);
                const auto* dep_mod = lookup.FindById(dep_id);
                std::string req_disp = req_mod ? req_mod->display_name : req_id;
                std::string dep_disp = dep_mod ? dep_mod->display_name : dep_id;
                bool is_missing = ToLower(actual).find("not installed") != std::string::npos || !dep_mod;

                std::string det_msg = "Mod '" + req_disp + "' requires '" + dep_disp + "' " + range +
                                      (actual.empty() ? "" : (", currently " + actual)) + ".";
                push_detail(det_msg);

                if (!IsIgnoredModId(ToLower(dep_id))) {
                    std::string sol_msg = is_missing
                                              ? ("Install '" + dep_disp + "' (" + range + ") required by " + req_disp + ".")
                                              : ("Switch '" + dep_disp + "' to a version matching " + range + ".");
                    SolutionEntry se; se.text = sol_msg; se.formatted = sol_msg; push_solution(se);
                    AddOrMergeSuspect(d.suspects, dep_mod, dep_id, dep_disp,
                                      is_missing ? "Missing Dependency" : "Conflicting Mod", "High",
                                      det_msg, 94, is_missing ? "install" : "switch_version", range, "", sol_msg);
                    if (is_missing) {
                        missing_names.push_back(dep_disp);
                        requiring_names.push_back(req_disp);
                    } else if (exact_title.empty()) {
                        exact_title = req_disp + " requires " + dep_disp + " " + range +
                                      (actual.empty() ? "" : (" (installed: " + actual + ")"));
                    }
                }
                if (!IsIgnoredModId(ToLower(req_id))) {
                    AddOrMergeSuspect(d.suspects, req_mod, req_id, req_disp,
                                      IsIgnoredModId(ToLower(dep_id)) ? "Primary Culprit" : "Requiring Mod",
                                      "High", det_msg, IsIgnoredModId(ToLower(dep_id)) ? 94 : 80, "switch_version");
                }
                PushEvidenceUnique(d.evidence_lines, raw_l, ctx.instance_name);
            } else if (ToLower(l).find("incompatible mods found") != std::string::npos ||
                       ToLower(l).find("missing or unsupported mandatory dependencies") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, raw_l, ctx.instance_name);
            }
        }

        // Compose exact Title, Summary (More details), and Recommendations (A potential solution)
        if (!exact_title.empty()) {
            d.title = exact_title;
        } else if (!missing_names.empty() && !requiring_names.empty()) {
            d.title = "Missing required dependency: " + missing_names.front() + " (required by " + requiring_names.front() + ")";
        } else if (!missing_names.empty()) {
            d.title = "Missing required dependency: " + missing_names.front();
        } else {
            d.title = "Mod dependency or version conflict prevented Minecraft from starting";
        }

        if (!detail_entries.empty()) {
            std::ostringstream ss;
            for (size_t k = 0; k < detail_entries.size(); ++k) {
                if (k > 0) ss << " ";
                ss << detail_entries[k];
            }
            d.summary = ss.str();
        } else {
            d.summary = "The mod loader stopped during startup because one or more mods are missing a required library/dependency, or an installed mod version does not match the required Minecraft or dependency version.";
        }

        if (!solution_entries.empty()) {
            for (const auto& se : solution_entries) {
                d.recommendations.push_back(se.formatted);
            }
        } else {
            d.recommendations = {
                "Install or update the missing/incompatible dependency listed above via Browse Hub.",
                "If a mod targets a different Minecraft version than " + ctx.mc_version + ", switch its version or disable it."
            };
        }
    }

    // -------------------------------------------------------------------------
    // 3. DUPLICATE MODS
    // -------------------------------------------------------------------------
    else if (low.find("duplicate mods found") != std::string::npos ||
             low.find("found duplicate mod") != std::string::npos ||
             low.find("duplicate mod id") != std::string::npos) {
        d.has_crash = true;
        d.category = "duplicate_mod";
        d.category_label = "DUPLICATE MOD";
        d.severity = "critical";
        d.confidence = "High";
        d.title = "Duplicate copies of the same mod were found in mods/";
        d.summary = "Two or more JAR files in this instance provide the same mod ID. Minecraft cannot load two versions of the same mod simultaneously.";

        std::map<std::string, std::vector<const IndexedMod*>> id_counts;
        for (const auto& m : indexed_mods) {
            if (!m.enabled || m.mod_id.empty()) continue;
            id_counts[m.mod_id].push_back(&m);
        }
        for (const auto& [mid, vec] : id_counts) {
            if (vec.size() > 1) {
                for (const auto* m : vec) {
                    AddOrMergeSuspect(d.suspects, m, m->mod_id, m->display_name, "Primary Culprit", "High",
                                      "Duplicate mod ID '" + mid + "' (" + std::to_string(vec.size()) + " enabled copies)", 95);
                }
            }
        }
        for (const auto& l : lines) {
            if (ToLower(l).find("duplicate") != std::string::npos) PushEvidenceUnique(d.evidence_lines, l);
        }
        d.recommendations = {
            "Disable or delete the older duplicate JAR file from the Mods tab.",
            "Keep only one version of each mod enabled at a time."
        };
    }

    // -------------------------------------------------------------------------
    // 4. JAVA VERSION / JVM OPTION MISMATCH
    // -------------------------------------------------------------------------
    else if (low.find("unsupportedclassversionerror") != std::string::npos ||
             low.find("unrecognized vm option") != std::string::npos ||
             low.find("could not create the java virtual machine") != std::string::npos ||
             low.find("invalid maximum heap size") != std::string::npos) {
        d.has_crash = true;
        d.category = "java_mismatch";
        d.category_label = "JAVA / JVM ERROR";
        d.severity = "critical";
        d.confidence = "High";

        static const std::regex class_ver_re(R"(class file version (\d+)\.0)", std::regex::icase);
        std::smatch m;
        if (std::regex_search(log_text, m, class_ver_re)) {
            int major = std::stoi(m[1].str());
            int jver = JavaVersionFromClassFileMajor(major);
            d.title = jver > 0 ? ("Wrong Java version: requires Java " + std::to_string(jver) + " or newer")
                               : "Java bytecode version mismatch (UnsupportedClassVersionError)";
            d.summary = "Minecraft or one of your mods was compiled for a newer Java runtime (class file version " +
                        m[1].str() + ".0" + (jver > 0 ? ", Java " + std::to_string(jver) : "") +
                        ") than the Java executable currently selected.";
            d.recommendations = {
                jver > 0 ? ("Switch this instance (or global Settings -> Java) to Java " + std::to_string(jver) + " or leave Java override blank for auto-match.")
                         : "Clear custom Java overrides in Instance Settings and Global Settings so Blaze auto-matches Java.",
                "Verify no outdated custom Java path is set in Instance Settings -> Java & Memory."
            };
        } else {
            d.title = "Invalid JVM startup flag or Java runtime configuration";
            d.summary = "The Java Virtual Machine rejected one of the launch arguments or failed to initialize.";
            d.recommendations = {
                "Check Extra JVM Arguments in Instance Settings -> Java & Memory and Settings -> Memory & Window.",
                "Remove unsupported or mistyped -XX: flags and try launching again."
            };
        }
        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("unsupportedclassversionerror") != std::string::npos ||
                ll.find("unrecognized vm option") != std::string::npos ||
                ll.find("could not create the java") != std::string::npos ||
                ll.find("invalid maximum heap") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }
    }

    // -------------------------------------------------------------------------
    // 5. NATIVE / GPU / OPENGL / DRIVER CRASH (hs_err_pid / GLFW)
    // -------------------------------------------------------------------------
    else if (low.find("a fatal error has been detected by the java runtime environment") != std::string::npos ||
             low.find("exception_access_violation") != std::string::npos ||
             low.find("glfw error 65542") != std::string::npos ||
             low.find("wgl: the driver does not appear to support opengl") != std::string::npos ||
             ctx.exit_code == -1073740791) {
        d.has_crash = true;
        d.category = "gpu_driver_crash";
        d.category_label = "NATIVE / GPU DRIVER CRASH";
        d.severity = "critical";
        d.confidence = "High";

        std::string gpu_vendor;
        if (low.find("nvoglv64") != std::string::npos || low.find("nvoglv32") != std::string::npos) gpu_vendor = "NVIDIA OpenGL driver (nvoglv64.dll)";
        else if (low.find("atio6axx") != std::string::npos || low.find("amdxc64") != std::string::npos || low.find("atig6pxx") != std::string::npos) gpu_vendor = "AMD Graphics driver (atio6axx.dll)";
        else if (low.find("igxelpicd") != std::string::npos || low.find("ig75icd") != std::string::npos || low.find("ig11icd") != std::string::npos) gpu_vendor = "Intel Graphics driver";

        if (!gpu_vendor.empty()) {
            d.title = "Native crash inside " + gpu_vendor;
            d.summary = "The JVM crashed natively inside your " + gpu_vendor + " rather than Java mod code. This is usually caused by outdated GPU drivers, aggressive shaderpacks, or rendering mod/driver incompatibilities.";
        } else if (low.find("glfw error 65542") != std::string::npos || low.find("support opengl") != std::string::npos) {
            d.title = "OpenGL initialization failed (GPU driver issue)";
            d.summary = "GLFW could not create an OpenGL context on your graphics adapter.";
        } else {
            d.title = "Native JVM crash (EXCEPTION_ACCESS_VIOLATION / hs_err)";
            d.summary = "Minecraft terminated abnormally inside native C/OpenGL/driver code outside the Java VM.";
        }
        d.recommendations = {
            "Update your NVIDIA / AMD / Intel graphics driver to the latest stable release.",
            "If using shaders (Iris/Oculus) or Sodium, test launching with shaders disabled.",
            "Disable overlays (RivaTuner, MSI Afterburner, Overwolf) that hook OpenGL."
        };
        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("exception_access_violation") != std::string::npos ||
                ll.find("problematic frame") != std::string::npos ||
                ll.find("glfw error") != std::string::npos ||
                ll.find("nvoglv") != std::string::npos ||
                ll.find("atio6axx") != std::string::npos ||
                ll.find("igxelpicd") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }
    }

    // -------------------------------------------------------------------------
    // 6. MIXIN CONFLICT / INJECTION FAILURE
    // -------------------------------------------------------------------------
    else if (low.find("mixinapplyerror") != std::string::npos ||
             low.find("mixintransformererror") != std::string::npos ||
             low.find("invalidinjectionexception") != std::string::npos ||
             low.find("critical injection failure") != std::string::npos ||
             low.find("mixintargetalreadyloadedexception") != std::string::npos) {
        d.has_crash = true;
        d.category = "mixin_conflict";
        d.category_label = "MIXIN CONFLICT";
        d.severity = "critical";
        d.confidence = "High";

        // Match patterns like:
        // "Mixin apply for mod sodium failed sodium.mixins.json:..."
        // "from mod foo"
        // "in foo.mixins.json"
        static const std::regex mixin_mod_re(R"(Mixin apply for mod ([A-Za-z0-9_\-]+) failed ([A-Za-z0-9_.\-]+\.json))", std::regex::icase);
        static const std::regex mixin_json_re(R"(([A-Za-z0-9_.\-]+\.mixins?\.json))", std::regex::icase);
        static const std::regex from_mod_re(R"(from mod ([A-Za-z0-9_\-]+))", std::regex::icase);

        for (const auto& l : lines) {
            std::smatch m;
            if (std::regex_search(l, m, mixin_mod_re)) {
                std::string mid = m[1].str();
                std::string mjson = m[2].str();
                const auto* mod = lookup.FindById(mid);
                if (!mod) mod = lookup.FindByMixin(mjson);
                AddOrMergeSuspect(d.suspects, mod, mid, mid, "Primary Culprit", "High",
                                  "Mixin failed to apply (" + mjson + ")", 98);
                PushEvidenceUnique(d.evidence_lines, l);
            } else if (std::regex_search(l, m, from_mod_re)) {
                std::string mid = m[1].str();
                if (!IsIgnoredModId(ToLower(mid))) {
                    const auto* mod = lookup.FindById(mid);
                    AddOrMergeSuspect(d.suspects, mod, mid, mid, "Primary Culprit", "High",
                                      "Mixin error attributed to mod '" + mid + "'", 92);
                    PushEvidenceUnique(d.evidence_lines, l);
                }
            } else if (std::regex_search(l, m, mixin_json_re)) {
                const auto* mod = lookup.FindByMixin(m[1].str());
                if (mod) {
                    AddOrMergeSuspect(d.suspects, mod, mod->mod_id, mod->display_name,
                                      d.suspects.empty() ? "Primary Culprit" : "Conflicting Mod", "High",
                                      "Referenced Mixin config '" + m[1].str() + "'", d.suspects.empty() ? 90 : 75);
                    PushEvidenceUnique(d.evidence_lines, l);
                }
            } else if (ToLower(l).find("invalidinjectionexception") != std::string::npos ||
                       ToLower(l).find("critical injection failure") != std::string::npos ||
                       ToLower(l).find("mixinapplyerror") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }

        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, "Involved in Mixin failure", 65);

        if (!d.suspects.empty()) {
            d.title = "Mixin injection failed in " + d.suspects.front().display_name;
            if (d.suspects.size() >= 2) {
                d.title += " (possible conflict with " + d.suspects[1].display_name + ")";
            }
        } else {
            d.title = "A mod Mixin failed to patch Minecraft bytecode";
        }
        d.summary = "A mod tried to modify a Minecraft method via Mixin, but either the mod is built for a different Minecraft/loader version or another mod already altered the same target method.";
        d.recommendations = {
            "Update or switch the version of the culprit mod so it matches Minecraft " + ctx.mc_version + " (" + ctx.loader + ").",
            "If two mods are listed, try disabling one of them to confirm whether they conflict."
        };
    }

    // -------------------------------------------------------------------------
    // 7. OUTDATED / BINARY-INCOMPATIBLE MOD (NoSuchMethodError / NoSuchFieldError / NoClassDefFoundError)
    // -------------------------------------------------------------------------
    else if (low.find("nosuchmethoderror") != std::string::npos ||
             low.find("nosuchfielderror") != std::string::npos ||
             low.find("noclassdeffounderror") != std::string::npos ||
             low.find("abstractmethoderror") != std::string::npos ||
             low.find("incompatibleclasschangeerror") != std::string::npos ||
             low.find("verifyerror") != std::string::npos) {
        d.has_crash = true;
        d.category = "outdated_mod";
        d.category_label = "OUTDATED / INCOMPATIBLE MOD";
        d.severity = "critical";
        d.confidence = "High";

        std::string err_kind = "Binary incompatibility";
        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("nosuchmethoderror") != std::string::npos ||
                ll.find("nosuchfielderror") != std::string::npos ||
                ll.find("noclassdeffounderror") != std::string::npos ||
                ll.find("abstractmethoderror") != std::string::npos ||
                ll.find("incompatibleclasschangeerror") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
                if (ll.find("nosuchmethoderror") != std::string::npos) err_kind = "NoSuchMethodError";
                else if (ll.find("nosuchfielderror") != std::string::npos) err_kind = "NoSuchFieldError";
                else if (ll.find("noclassdeffounderror") != std::string::npos) err_kind = "NoClassDefFoundError";
                else if (ll.find("abstractmethoderror") != std::string::npos) err_kind = "AbstractMethodError";
            }
        }

        // Also check if the missing class inside NoClassDefFoundError belongs to a known dependency (e.g. fabric rendering/indigo/geckolib)
        static const std::regex ncdf_re(R"(NoClassDefFoundError:\s*([A-Za-z0-9_/$]+))");
        std::smatch nm;
        if (std::regex_search(log_text, nm, ncdf_re)) {
            std::string cls = nm[1].str();
            std::replace(cls.begin(), cls.end(), '/', '.');
            const auto* dep_mod = lookup.FindByJavaClass(cls);
            if (dep_mod) {
                AddOrMergeSuspect(d.suspects, dep_mod, dep_mod->mod_id, dep_mod->display_name,
                                  "Conflicting Mod", "Medium",
                                  "Missing/changed class '" + cls + "' belongs to this mod", 70);
            }
        }

        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, err_kind, 85);

        if (!d.suspects.empty()) {
            d.title = d.suspects.front().display_name + " is outdated or incompatible (" + err_kind + ")";
        } else {
            d.title = "An outdated or version-mismatched mod caused " + err_kind;
        }
        d.summary = "A mod tried to call a method, field, or class that does not exist in Minecraft " + ctx.mc_version +
                    " or in the installed version of one of its dependencies.";
        d.recommendations = {
            "Update the blamed mod (and its library dependencies) to builds specifically targeting Minecraft " + ctx.mc_version + ".",
            "If the crash started after updating a library mod (like Fabric API, GeckoLib, Architectury, or Sodium), check whether an addon mod needs an update too."
        };
    }

    // -------------------------------------------------------------------------
    // 8. CORRUPT CONFIG FILE (JSON / TOML parsing failure)
    // -------------------------------------------------------------------------
    else if (low.find("jsonsyntaxexception") != std::string::npos ||
             low.find("malformedjsonexception") != std::string::npos ||
             low.find("tomlparsingexception") != std::string::npos ||
             low.find("parsingexception") != std::string::npos ||
             low.find("configloadingexception") != std::string::npos) {
        d.has_crash = true;
        d.category = "corrupt_config";
        d.category_label = "CORRUPT CONFIG FILE";
        d.severity = "critical";
        d.confidence = "High";

        static const std::regex cfg_path_re(R"((config[/\\][A-Za-z0-9_.\-/\\]+\.(?:json5?|toml|cfg|properties|yaml|yml)))", std::regex::icase);
        std::smatch cm;
        if (std::regex_search(log_text, cm, cfg_path_re)) {
            std::string rel = cm[1].str();
            std::replace(rel.begin(), rel.end(), '\\', '/');
            d.config_file_rel = rel;
            d.title = "Corrupt configuration file: " + rel;
        } else {
            d.title = "A mod configuration file could not be parsed";
        }

        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("syntaxexception") != std::string::npos ||
                ll.find("parsingexception") != std::string::npos ||
                ll.find("malformedjson") != std::string::npos ||
                ll.find("config/") != std::string::npos ||
                ll.find("config\\") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }
        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, "Failed reading config file", 80);

        d.summary = "A mod crashed while parsing a broken or incomplete JSON/TOML config file (often caused by a previous crash mid-save or a manual edit typo).";
        d.recommendations = {
            d.config_file_rel.empty()
                ? "Delete or fix the broken file in the instance's config/ folder so the mod regenerates a clean default."
                : ("Open or delete '" + d.config_file_rel + "' so the mod regenerates a clean default config on next launch.")
        };
    }

    // -------------------------------------------------------------------------
    // 9. TICKING ENTITY / TICKING BLOCK ENTITY / WORLD CRASH
    // -------------------------------------------------------------------------
    else if (low.find("ticking entity") != std::string::npos ||
             low.find("ticking block entity") != std::string::npos ||
             low.find("ticking player") != std::string::npos ||
             low.find("exception ticking world") != std::string::npos) {
        d.has_crash = true;
        d.category = "ticking_world";
        d.category_label = "TICKING WORLD / ENTITY";
        d.severity = "critical";
        d.confidence = "High";

        static const std::regex entity_type_re(R"(Entity Type:\s*([A-Za-z0-9_\-]+):([A-Za-z0-9_\-/]+))", std::regex::icase);
        static const std::regex block_name_re(R"(Name:\s*([A-Za-z0-9_\-]+):([A-Za-z0-9_\-/]+))", std::regex::icase);
        static const std::regex coords_re(R"((?:Entity's Exact location|Block location):\s*([^\r\n]+))", std::regex::icase);

        std::string obj_desc;
        std::string coords;
        std::smatch m;
        if (std::regex_search(log_text, m, entity_type_re)) {
            std::string ns = m[1].str();
            obj_desc = ns + ":" + m[2].str();
            if (!IsIgnoredModId(ToLower(ns))) {
                const auto* mod = lookup.FindById(ns);
                AddOrMergeSuspect(d.suspects, mod, ns, ns, "Primary Culprit", "High",
                                  "Crashing entity belongs to namespace '" + ns + "' (" + obj_desc + ")", 92);
            }
        } else if (std::regex_search(log_text, m, block_name_re)) {
            std::string ns = m[1].str();
            obj_desc = ns + ":" + m[2].str();
            if (!IsIgnoredModId(ToLower(ns))) {
                const auto* mod = lookup.FindById(ns);
                AddOrMergeSuspect(d.suspects, mod, ns, ns, "Primary Culprit", "High",
                                  "Crashing block entity belongs to namespace '" + ns + "' (" + obj_desc + ")", 92);
            }
        }
        if (std::regex_search(log_text, m, coords_re)) {
            coords = Trim(m[1].str());
        }

        for (const auto& l : lines) {
            std::string ll = ToLower(l);
            if (ll.find("ticking ") != std::string::npos ||
                ll.find("entity type:") != std::string::npos ||
                ll.find("block location:") != std::string::npos ||
                ll.find("exact location:") != std::string::npos) {
                PushEvidenceUnique(d.evidence_lines, l);
            }
        }
        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, "Crash while ticking world/entity", 82);

        d.title = obj_desc.empty()
                      ? "Crash while ticking an entity or block in the world"
                      : ("Crash while ticking " + obj_desc + (coords.empty() ? "" : (" at " + coords)));
        d.summary = "An entity or block entity threw an unhandled exception during a world tick. Back up the world before attempting repairs.";
        d.recommendations = {
            "Create a world backup in the Worlds tab before making changes.",
            "Update the blamed mod, or temporarily disable it / remove the crashing entity with a world editor or crash-recovery mod."
        };
    }

    // -------------------------------------------------------------------------
    // 10. SHADER / OPTIFINE / SODIUM / IRIS CONFLICT
    // -------------------------------------------------------------------------
    else if ((low.find("optifine") != std::string::npos && (low.find("sodium") != std::string::npos || low.find("iris") != std::string::npos)) ||
             (low.find("shaderpack") != std::string::npos && (low.find("exception") != std::string::npos || low.find("failed to compile") != std::string::npos))) {
        d.has_crash = true;
        d.category = "shader_conflict";
        d.category_label = "SHADER / RENDERER CONFLICT";
        d.severity = "critical";
        d.confidence = "High";
        d.title = "Renderer / Shaderpack incompatibility detected";
        d.summary = "OptiFine conflicts with Sodium/Iris, or the active shaderpack failed to compile on your current renderer/GPU.";
        d.recommendations = {
            "Never mix OptiFine with Sodium, Iris, Embeddium, or Oculus.",
            "Disable the active shaderpack in the Shaders tab and relaunch."
        };
        ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines, "Renderer/shader failure", 75);
    }

    // -------------------------------------------------------------------------
    // 11. GENERIC MOD EXCEPTION / CRASH REPORT / NON-ZERO EXIT FALLBACK
    // -------------------------------------------------------------------------
    else {
        bool looks_like_crash = (ctx.exit_code > 0 || ctx.exit_code < -1) ||
                                low.find("---- minecraft crash report ----") != std::string::npos ||
                                low.find("uncaught exception") != std::string::npos ||
                                low.find("has failed to load correctly") != std::string::npos ||
                                low.find("fatal]") != std::string::npos ||
                                low.find("caused by:") != std::string::npos ||
                                low.find("crash report saved to:") != std::string::npos;

        // Also check for wrong-loader JARs sitting in mods/
        std::string inst_loader = NormalizeLoader(ctx.loader);
        if (inst_loader != "vanilla") {
            for (const auto& m : indexed_mods) {
                if (!m.enabled || m.loader_type == "unknown") continue;
                bool incompatible_loader = false;
                if ((inst_loader == "fabric" || inst_loader == "quilt") &&
                    (m.loader_type == "forge" || m.loader_type == "neoforge")) {
                    incompatible_loader = true;
                } else if (inst_loader == "forge" && (m.loader_type == "fabric" || m.loader_type == "quilt")) {
                    incompatible_loader = true;
                } else if (inst_loader == "neoforge" && (m.loader_type == "fabric" || m.loader_type == "quilt")) {
                    incompatible_loader = true;
                }
                if (incompatible_loader) {
                    AddOrMergeSuspect(d.suspects, &m, m.mod_id, m.display_name, "Wrong Loader", "High",
                                      "Built for " + m.loader_type + ", but this instance uses " + ctx.loader, 88);
                }
            }
        }

        if (looks_like_crash || !d.suspects.empty()) {
            d.has_crash = true;
            d.severity = "critical";

            // Extract headline Description or Caused by
            std::string description;
            std::string top_exception;
            for (const auto& l : lines) {
                std::string t = Trim(l);
                if (t.rfind("Description:", 0) == 0 && description.empty()) {
                    description = Trim(t.substr(12));
                    PushEvidenceUnique(d.evidence_lines, t);
                } else if (t.find("Caused by:") != std::string::npos) {
                    top_exception = t;
                    PushEvidenceUnique(d.evidence_lines, t);
                } else if (top_exception.empty() &&
                           (t.find("Exception:") != std::string::npos ||
                            t.find("Error:") != std::string::npos ||
                            t.find("has failed to load correctly") != std::string::npos)) {
                    top_exception = t;
                    PushEvidenceUnique(d.evidence_lines, t);
                }
            }

            // Forge/NeoForge "Mod X (modid) has failed to load correctly"
            static const std::regex fml_fail_re(R"(([A-Za-z0-9_\s]+)\s+\(([A-Za-z0-9_\-]+)\)\s+has failed to load correctly)", std::regex::icase);
            for (const auto& l : lines) {
                std::smatch fm;
                if (std::regex_search(l, fm, fml_fail_re)) {
                    std::string mid = Trim(fm[2].str());
                    const auto* mod = lookup.FindById(mid);
                    AddOrMergeSuspect(d.suspects, mod, mid, Trim(fm[1].str()), "Primary Culprit", "High",
                                      "Mod loader reported this mod failed to initialize", 95);
                    PushEvidenceUnique(d.evidence_lines, l);
                }
            }

            ScanStacktraceModAttribution(lines, lookup, d.suspects, d.evidence_lines,
                                         top_exception.empty() ? "Exception in mod code" : "Crash stacktrace", 75);

            // Check if wrong loader was the primary issue
            bool has_wrong_loader = false;
            for (const auto& s : d.suspects) {
                if (s.role == "Wrong Loader") has_wrong_loader = true;
            }

            if (has_wrong_loader && d.suspects.front().role == "Wrong Loader") {
                d.category = "wrong_loader";
                d.category_label = "WRONG MOD LOADER";
                d.confidence = "High";
                d.title = d.suspects.front().display_name + " is for the wrong mod loader (" + ctx.loader + " instance)";
                d.summary = "One or more enabled JARs in mods/ were built for a different mod loader than " + ctx.loader + ".";
                d.recommendations = {
                    "Disable the wrong-loader mod(s) listed below and install the " + ctx.loader + " edition instead."
                };
            } else if (!d.suspects.empty()) {
                d.category = "mod_crash";
                d.category_label = "MOD CRASH";
                d.confidence = d.suspects.front().confidence;
                d.title = d.suspects.front().display_name + (description.empty() ? " triggered a crash" : (" crashed: " + description));
                d.summary = top_exception.empty()
                                ? "The crash stacktrace points directly to code inside " + d.suspects.front().display_name + "."
                                : ("Root exception: " + top_exception);
                d.recommendations = {
                    "Try disabling " + d.suspects.front().display_name + " or switching it to another version compatible with Minecraft " + ctx.mc_version + ".",
                    "If the issue persists, copy the simplified diagnosis report and share it with the mod author."
                };
            } else {
                d.category = "unknown_crash";
                d.category_label = "CRASH DETECTED";
                d.confidence = "Possible";
                d.title = !description.empty()
                              ? ("Minecraft crashed: " + description)
                              : (ctx.exit_code > 0 ? ("Minecraft exited unexpectedly (code " + std::to_string(ctx.exit_code) + ")")
                                                   : "An error was detected in this log");
                d.summary = top_exception.empty()
                                ? "No single mod class appeared directly in the top stack frames. Check the key log lines below or disable recently added mods."
                                : ("Root exception: " + top_exception);
                d.recommendations = {
                    "Review the key evidence lines below and inspect the newest file in crash-reports/.",
                    "If you recently added or updated mods, disable them and test launching again."
                };
            }
        } else {
            d.has_crash = false;
            d.category = "none";
            d.category_label = "NO CRASH DETECTED";
            d.severity = "ok";
            d.confidence = "High";
            d.title = "No crash signatures found in this log";
            d.summary = "This log does not contain fatal errors, unhandled exceptions, or dependency failures.";
        }
    }

    // Normalize & deduplicate evidence lines across latest.log + live console prefixes
    {
        std::vector<std::string> clean_ev;
        for (const auto& line : d.evidence_lines) {
            PushEvidenceUnique(clean_ev, line, ctx.instance_name, 10);
        }
        d.evidence_lines = std::move(clean_ev);
    }

    // Fill smart default suggested_action for suspects across all categories
    for (auto& s : d.suspects) {
        if (!s.suggested_action.empty()) continue;
        if (!s.installed && s.role == "Missing Dependency") {
            s.suggested_action = "install";
        } else if (d.category == "duplicate_mod" || d.category == "wrong_loader" || s.role == "Wrong Loader") {
            s.suggested_action = "remove";
        } else if (d.category == "outdated_mod" || d.category == "mixin_conflict" || d.category == "mod_crash") {
            s.suggested_action = "switch_version";
        }
    }

    // Sort suspects by score descending and cap at 6 most relevant mods
    std::sort(d.suspects.begin(), d.suspects.end(),
              [](const SuspectMod& a, const SuspectMod& b) { return a.score > b.score; });
    if (d.suspects.size() > 6) d.suspects.resize(6);

    d.simplified_report = BuildSimplifiedReport(d, ctx);
    return d;
}

} // namespace blaze::debug
