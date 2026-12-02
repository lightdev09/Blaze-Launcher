#pragma once

#include <filesystem>
#include <string>
#include <vector>

namespace blaze::debug {

struct IndexedMod {
    std::string file_name;
    bool enabled = true;
    std::string mod_id;
    std::vector<std::string> all_mod_ids;
    std::string display_name;
    std::string version;
    std::string loader_type; // "fabric", "quilt", "forge", "neoforge", "unknown"
    std::vector<std::string> mixin_configs;
    std::vector<std::string> packages; // normalized dot-separated package prefixes (e.g. "com.simibubi.create")
};

struct SuspectMod {
    std::string mod_id;
    std::string display_name;
    std::string version;
    std::string file_name;
    bool installed = false;
    bool enabled = false;
    std::string role;                // "Primary Culprit", "Conflicting Mod", "Missing Dependency", "Wrong Loader", "Suspected"
    std::string confidence;          // "High", "Medium", "Possible"
    std::string reason;
    std::string suggested_action;    // "switch_version", "install", "remove", "update", ""
    std::string target_version_hint; // e.g. "0.9.x", "1.12.0+", "0.5.8"
    std::string target_search_hint;  // e.g. "0.9." for pre-filtering Version Switcher
    std::string exact_solution;      // exact loader-determined fix instruction for this mod
    int score = 0;
};

struct CrashDiagnosis {
    bool has_crash = false;
    std::string analyzed_source;
    std::string category;       // e.g. "missing_dependency", "outdated_mod", "mixin_conflict", "out_of_memory", ...
    std::string category_label; // e.g. "MISSING DEPENDENCY", "OUTDATED MOD", "MIXIN CONFLICT", ...
    std::string severity;       // "critical", "warning", "ok"
    std::string confidence;     // "High", "Medium", "Possible"
    std::string title;
    std::string summary;
    std::vector<std::string> recommendations;
    std::vector<SuspectMod> suspects;
    std::vector<std::string> evidence_lines;
    std::string config_file_rel;
    int recommended_ram_mb = 0;
    std::string simplified_report;
};

struct CrashAnalysisContext {
    std::filesystem::path game_dir;
    std::string instance_name;
    std::string loader;
    std::string mc_version;
    int ram_mb = 4096;
    int exit_code = -1;
    std::string source_label;
};

class CrashAnalyzer {
public:
    // Scans <game_dir>/mods/ JARs (enabled & disabled) and indexes mod IDs, names,
    // versions, loader metadata, mixin config filenames, and top-level Java packages.
    static std::vector<IndexedMod> IndexInstanceMods(const std::filesystem::path& game_dir);

    // Analyzes a Minecraft crash report / latest.log / hs_err_pid / live output text
    // and maps failures back to exact installed mod JARs whenever possible.
    static CrashDiagnosis Analyze(const std::string& log_text,
                                  const CrashAnalysisContext& ctx);
};

} // namespace blaze::debug
