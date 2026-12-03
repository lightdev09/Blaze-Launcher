#pragma once

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::instances {

struct SnapshotRuntimeState {
    std::string mc_version;
    std::string loader;
    std::string loader_version;
    std::string extra_jvm_args;
};

struct SnapshotMeta {
    std::string id;
    std::string parent_id; // Git-style parent snapshot ID (empty for initial commit)
    std::string label;
    std::string trigger; // "manual", "auto_update", "auto_modpack", "auto_bulk", "auto_rollback"
    bool is_auto = false;
    bool is_head = false; // True when this snapshot is the active HEAD commit
    std::string created_at;
    std::string mc_version;
    std::string loader;
    std::string loader_version;
    std::string extra_jvm_args;
    int mod_count = 0;
    int resourcepack_count = 0;
    int shader_count = 0;
    int datapack_count = 0;
    int config_file_count = 0;
    int jar_backup_count = 0;
    bool has_jar_backups = false;
};

struct SnapshotModEntry {
    std::string category = "mods"; // "mods", "resourcepacks", "shaderpacks", "datapacks"
    std::string world_name;        // non-empty for per-world datapacks (saves/<world>/datapacks/)
    std::string file_name;         // exact filename on disk (may end with .disabled)
    std::string base_name;         // filename without .disabled
    bool enabled = true;
    bool is_dir = false;           // true for unpacked folder resourcepacks/shaders/datapacks
    std::string mod_id;
    std::string display_name;
    std::string version;
    std::string platform;
    std::string project_id;
    std::string slug;
    std::string author;
    std::string icon_url;
    std::string version_id;
    std::string sha1;
    bool pinned = false;
    bool jar_backed_up = false;
};

struct SnapshotFileEntry {
    std::string rel_path; // forward-slash relative path inside game_dir (e.g. "config/sodium-options.json")
    std::string sha1;
    uint64_t size_bytes = 0;
};

struct ModDiffItem {
    std::string category = "mods"; // "mods", "resourcepacks", "shaderpacks", "datapacks"
    std::string world_name;
    std::string status;            // "added", "removed", "updated", "toggled"
    std::string mod_id;
    std::string display_name;
    std::string old_version;
    std::string new_version;
    std::string old_file;
    std::string new_file;
    bool old_enabled = true;
    bool new_enabled = true;
};

struct FileDiffSummary {
    std::string rel_path;
    std::string status; // "added", "removed", "modified"
    uint64_t old_size = 0;
    uint64_t new_size = 0;
    bool is_binary = false;
};

struct RuntimeDiffItem {
    std::string field;     // "mc_version", "loader", "loader_version", "extra_jvm_args"
    std::string label;     // Human-readable field label
    std::string old_value;
    std::string new_value;
};

struct SnapshotDiffResult {
    std::string base_snapshot_id;
    std::string base_label;
    std::string target_snapshot_id; // empty => Current Live State
    std::string target_label;
    int mods_added = 0;
    int mods_removed = 0;
    int mods_updated = 0;
    int mods_toggled = 0;
    int packs_changed = 0;
    int shaders_changed = 0;
    int datapacks_changed = 0;
    int files_added = 0;
    int files_removed = 0;
    int files_modified = 0;
    std::vector<RuntimeDiffItem> runtime_diffs;
    std::vector<ModDiffItem> mod_diffs; // includes mods, resourcepacks, shaderpacks, datapacks
    std::vector<FileDiffSummary> file_diffs;
};

struct SideBySideDiffRow {
    int change_id = -1;      // >= 0 for selectable revertible option/hunk; -1 for unchanged context line
    bool is_change_head = false; // true on the first row of a change_id group (shows checkbox)
    int left_line = 0;       // 0 if blank filler
    std::string left_text;
    std::string left_kind;   // "same", "removed", "empty"
    int right_line = 0;      // 0 if blank filler
    std::string right_text;
    std::string right_kind;  // "same", "added", "empty"
};

struct SideBySideFileDiff {
    std::string rel_path;
    std::string status; // "added", "removed", "modified", "unchanged"
    bool is_binary = false;
    bool truncated = false;
    int lines_added = 0;
    int lines_removed = 0;
    int change_count = 0;
    std::vector<SideBySideDiffRow> rows;
};

struct CheckoutJournalInfo {
    bool active = false;
    std::string target_snapshot_id;
    std::string target_label;
    std::string safety_snapshot_id;
    bool restore_mods = true;
    bool restore_configs = true;
    std::string started_at;
};

struct SnapshotRollbackResult {
    int mods_restored = 0;
    int mods_removed = 0;
    int mods_missing_jar = 0;
    int mods_redownloaded = 0;
    int files_restored = 0;
    int files_removed = 0;
    std::string safety_snapshot_id;
    std::string revert_commit_id;
    bool has_restored_runtime = false;
    SnapshotRuntimeState restored_runtime;
};

class SnapshotManager {
public:
    static std::filesystem::path SnapshotsRoot(const std::filesystem::path& game_dir);

    // Crash / power-loss checkout transaction journal
    static CheckoutJournalInfo GetPendingCheckoutJournal(const std::filesystem::path& game_dir);
    static void ClearCheckoutJournal(const std::filesystem::path& game_dir);

    // Researched .gitignore-style default ignore list for Minecraft instances & dedicated servers
    static std::string DefaultIgnorePatterns();
    static std::string DefaultServerIgnorePatterns();
    static bool IsPathIgnored(const std::string& rel_path, const std::string& ignore_patterns_text);

    static std::vector<SnapshotMeta> ListSnapshots(const std::filesystem::path& game_dir);
    static std::string GetHeadSnapshotId(const std::filesystem::path& game_dir);
    static uint64_t GetTotalStorageBytes(const std::filesystem::path& game_dir);

    // storage_mode: "hardlink" (0 extra space, instant offline), "redownload" (skip Modrinth/CF binaries, backup locals only), "copy" (independent full copies)
    static bool CreateSnapshot(const std::filesystem::path& game_dir,
                               const SnapshotRuntimeState& runtime,
                               const std::string& label,
                               const std::string& trigger,
                               bool is_auto,
                               bool backup_jars,
                               const std::string& storage_mode,
                               int max_auto_snapshots,
                               const std::string& ignore_patterns,
                               SnapshotMeta& out_meta,
                               std::string& out_error);

    static bool RenameSnapshot(const std::filesystem::path& game_dir,
                               const std::string& snapshot_id,
                               const std::string& new_label,
                               std::string& out_error);

    static bool DeleteSnapshot(const std::filesystem::path& game_dir,
                               const std::string& snapshot_id,
                               std::string& out_error);

    // Git-style diff:
    //   - base_snapshot_id == "__EMPTY__" -> diffs Empty Tree -> target_snapshot_id (initial commit!)
    //   - target_snapshot_id == ""        -> diffs base_snapshot_id -> Current Live Working Tree
    //   - both non-empty                  -> diffs base_snapshot_id -> target_snapshot_id (commit diff!)
    static bool ComputeDiff(const std::filesystem::path& game_dir,
                            const std::string& base_snapshot_id,
                            const std::string& target_snapshot_id,
                            const SnapshotRuntimeState& current_runtime,
                            const std::string& ignore_patterns,
                            SnapshotDiffResult& out_diff,
                            std::string& out_error);

    // Convenience Git `git show <snapshot_id>`: diffs snapshot's parent_id (or empty tree) -> snapshot_id
    static bool ComputeCommitDiff(const std::filesystem::path& game_dir,
                                  const std::string& snapshot_id,
                                  SnapshotDiffResult& out_diff,
                                  std::string& out_error);

    static bool ComputeFileSideBySideDiff(const std::filesystem::path& game_dir,
                                          const std::string& base_snapshot_id,
                                          const std::string& target_snapshot_id,
                                          const std::string& rel_path,
                                          SideBySideFileDiff& out_diff,
                                          std::string& out_error);

    static bool RestoreSingleFile(const std::filesystem::path& game_dir,
                                  const std::string& snapshot_id,
                                  const std::string& rel_path,
                                  std::string& out_error);

    // Granular per-option / per-change rollback: restores ONLY the chosen change_ids
    // (from ComputeFileSideBySideDiff(snapshot_id, "", rel_path)) into the live file,
    // leaving all other options/lines in the live file untouched!
    static bool RestoreFileSelectedChanges(const std::filesystem::path& game_dir,
                                           const std::string& snapshot_id,
                                           const std::string& rel_path,
                                           const std::vector<int>& change_ids,
                                           int& out_applied_count,
                                           std::string& out_error);

    static bool RollbackSnapshot(const std::filesystem::path& game_dir,
                                 const SnapshotRuntimeState& current_runtime,
                                 const std::string& snapshot_id,
                                 bool restore_mods,
                                 bool restore_configs,
                                 bool create_safety_snapshot,
                                 bool backup_jars,
                                 const std::string& storage_mode,
                                 const std::string& cf_api_key,
                                 int max_auto_snapshots,
                                 const std::string& ignore_patterns,
                                 SnapshotRollbackResult& out_result,
                                 std::string& out_error,
                                 bool create_revert_commit = false);

    static void GarbageCollect(const std::filesystem::path& game_dir);
};

} // namespace blaze::instances
