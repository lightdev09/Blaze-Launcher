#pragma once

#include "mojang/version_manifest.h"

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace blaze::servers {

struct ServerInstance {
    std::string id;
    std::string name;
    std::string platform = "Paper"; // "Vanilla", "Fabric", "Quilt", "Forge", "NeoForge", "Paper", "Purpur"
    std::string mc_version = "1.21.4";
    std::string loader_version;     // Optional pinned loader version (empty = latest)
    std::string source_instance_id; // Linked client instance ID if created from an instance
    bool auto_sync_from_instance = false; // Auto-sync server-compatible mods when source instance mods change
    int ram_mb = 4096;
    int port = 25565;
    std::string ram_allocation_mode = "progressive"; // "progressive" (on-demand) or "all_in" (pre-allocate full -Xms = -Xmx)
    std::string jvm_preset = "aikar"; // "aikar", "zgc", "g1gc", "custom"
    std::string custom_jvm_args;

    // Core server.properties fields
    std::string motd = "A Blaze Launcher Server";
    int max_players = 20;
    std::string gamemode = "survival";
    std::string difficulty = "normal";
    bool online_mode = true;
    bool eula_accepted = true;

    // Extended server.properties fields
    bool pvp = true;
    bool white_list = false;
    bool allow_flight = false;
    bool hardcore = false;
    bool enable_command_block = false;
    int view_distance = 10;
    int simulation_distance = 10;
    int spawn_protection = 16;
    std::string level_seed;
    std::string level_type = "minecraft:normal";
    bool enforce_secure_profile = true;
    std::string resource_pack;

    // Independent per-server snapshot overrides (mirroring Instance)
    std::string snapshot_auto_mode = "inherit";        // "inherit", "on", "off"
    int snapshot_max_auto = 0;                         // 0 = inherit global
    std::string snapshot_backup_jars_mode = "inherit"; // "inherit", "on", "off"
    std::string snapshot_ignore_mode = "inherit";      // "inherit", "extend", "custom"
    std::string snapshot_ignore_patterns;

    // Phase 2: Managed playit.gg public tunnel & network access mode
    std::string network_mode = "localhost"; // "playit", "port_forward", "localhost"
    bool playit_auto_start = false;
    std::string playit_tunnel_id;
    std::string playit_public_address;
    std::string playit_voice_tunnel_id;
    std::string playit_voice_address;
};

struct ModServerAnalysis {
    std::string file_name;     // Actual filename on disk (e.g. "sodium-fabric-0.6.0.jar")
    std::string display_name;  // Human-readable name from JAR/manifest or filename
    std::string mod_id;        // Extracted mod ID (e.g. "sodium")
    std::string version;
    bool client_only = false;  // Classified as client-only by 3-layer analysis
    bool include = true;       // Default checkbox state (!client_only)
    std::string reason;        // Explanation of classification
    uint64_t size_bytes = 0;
};

struct ClientCrashModDetection {
    bool found = false;
    std::string mod_file;     // Matching .jar filename in <server>/mods/
    std::string mod_id;       // Matched mod ID (if known)
    std::string mod_name;     // Display name
    std::string reason;       // Matched crash signature / explanation
};

struct ServerPlayerEntry {
    std::string uuid;
    std::string name;
    int op_level = 4;             // ops.json only
    bool bypasses_limit = false;  // ops.json only
    std::string ban_reason;       // banned-players.json only
    std::string ban_created;      // banned-players.json only
    std::string last_seen;        // usercache.json expiresOn / seen timestamp
    bool is_op = false;
    bool is_whitelisted = false;
    bool is_banned = false;
};

struct ServerPlayersState {
    std::vector<ServerPlayerEntry> known_players; // Merged from usercache.json + ops + whitelist + bans
    std::vector<ServerPlayerEntry> ops;
    std::vector<ServerPlayerEntry> whitelist;
    std::vector<ServerPlayerEntry> banned;
};

using ServerStatusCallback = std::function<void(const std::string& status)>;
using ServerLogCallback = std::function<void(const std::string& line)>;

class ServerManager {
public:
    void Load();
    void Save() const;

    const std::vector<ServerInstance>& Servers() const { return servers_; }
    std::vector<ServerInstance>& Servers() { return servers_; }

    std::string SelectedServerId() const { return selected_id_; }
    void SetSelectedServerId(const std::string& id);

    ServerInstance* SelectedServer();
    const ServerInstance* SelectedServer() const;
    ServerInstance* FindById(const std::string& id);
    const ServerInstance* FindById(const std::string& id) const;

    ServerInstance& CreateServer(const std::string& name,
                                 const std::string& platform,
                                 const std::string& mc_version,
                                 int ram_mb,
                                 int port,
                                 bool eula_accepted,
                                 const std::string& loader_version = "",
                                 const std::string& source_instance_id = "");

    bool DeleteServer(const std::string& id);

    std::filesystem::path ServerDir(const ServerInstance& srv) const;

    // Writes eula.txt and server.properties (merging with existing keys on disk)
    void WriteConfigFiles(const ServerInstance& srv) const;

    // Official Minecraft Java Edition default server.properties map (all ~60 standard keys)
    static std::map<std::string, std::string> DefaultServerProperties();

    // Reads all keys from <server_dir>/server.properties merged with official defaults
    // (unescapes \u00a7 -> § and \n for MOTD cleanly).
    static std::map<std::string, std::string> ReadAllProperties(const std::filesystem::path& server_dir,
                                                                const ServerInstance* fallback_srv = nullptr);

    // Writes all provided key-value pairs into <server_dir>/server.properties while preserving
    // comments and any extra modded/Paper keys (escapes § -> \u00a7 and newlines -> \n in MOTD).
    static bool WriteAllProperties(const std::filesystem::path& server_dir,
                                   const std::map<std::string, std::string>& props,
                                   bool eula_accepted,
                                   std::string& out_error);

    // Infer required Java major version & Mojang component for a given MC version
    static void InferJavaRequirement(const std::string& mc_version,
                                     const mojang::VersionManifest& manifest,
                                     int& out_major,
                                     std::string& out_component);

    // Builds JVM flags for the server based on jvm_preset, ram_mb, java_major, and custom_jvm_args
    static std::vector<std::string> BuildJvmArgs(const ServerInstance& srv, int java_major);

    // Ensures server binary / Forge / NeoForge / Quilt installation is ready and produces
    // the exact launch argument list (JVM args + -jar <jar> or @libraries/.../win_args.txt + nogui).
    static bool EnsureServerPrepared(const ServerInstance& srv,
                                     const std::filesystem::path& srv_dir,
                                     const mojang::VersionManifest& manifest,
                                     const std::filesystem::path& java_exe,
                                     int java_major,
                                     ServerStatusCallback on_status,
                                     ServerLogCallback on_log,
                                     const std::atomic<bool>& cancel_flag,
                                     std::vector<std::string>& out_launch_args,
                                     std::string& out_error);

    // Legacy compatibility wrapper for Vanilla / Fabric / Paper / Purpur
    static bool EnsureServerJar(const ServerInstance& srv,
                                const std::filesystem::path& srv_dir,
                                const mojang::VersionManifest& manifest,
                                ServerStatusCallback on_status,
                                const std::atomic<bool>& cancel_flag,
                                int& out_required_java_major,
                                std::string& out_java_component,
                                std::string& out_error);

    // Fetches the exact Minecraft versions that have available server builds for the given platform
    // (Paper via Fill v3, Purpur v2, Vanilla Mojang manifest, Fabric Meta v2, Quilt Meta v3,
    // Forge promotions_slim, NeoForge Maven), sorted newest-first.
    static bool FetchAvailablePlatformVersions(const std::string& platform,
                                               const mojang::VersionManifest& manifest,
                                               bool include_snapshots,
                                               std::vector<std::string>& out_versions,
                                               std::string& out_error);

    // 3-layer client-to-server mod analyzer:
    //   1) Modrinth batch server_side metadata (when allow_network = true)
    //   2) Direct in-JAR fabric.mod.json / quilt.mod.json / neoforge.mods.toml / mods.toml inspection
    //   3) Curated pure client-only mod ID / filename list
    static std::vector<ModServerAnalysis> AnalyzeInstanceModsForServer(
        const std::filesystem::path& instance_game_dir,
        bool allow_network = true);

    static bool ImportWorld(const std::filesystem::path& instance_dir,
                            const std::filesystem::path& server_dir,
                            const std::string& world, std::string& error);

    static bool SyncInstanceModsToServerIncremental(
        const std::filesystem::path& instance_dir, const std::filesystem::path& server_dir,
        const std::string& platform, const std::vector<std::string>& removed_files,
        int& copied, int& removed, int& skipped_client, bool& needs_meta_lookup, std::string& error);

    // Copies selected mods + optional configs/scripts/kubejs/defaultconfigs/global_packs from a client
    // instance into a dedicated server directory.
    static bool SyncFilesFromInstance(const std::filesystem::path& instance_game_dir,
                                      const std::filesystem::path& server_dir,
                                      const std::set<std::string>& included_mod_files,
                                      bool copy_configs,
                                      bool clean_removed_mods,
                                      int& out_mods_copied,
                                      int& out_config_files_copied,
                                      std::string& out_error);

    // Scans recent server console logs for client-only mod crashes (DEDICATED_SERVER / net.minecraft.client)
    // and maps the stack trace back to an installed .jar in <server_dir>/mods/.
    static ClientCrashModDetection DetectClientOnlyCrashMod(
        const std::filesystem::path& server_dir,
        const std::vector<std::string>& recent_logs);

    // Player management JSON files (ops.json, whitelist.json, banned-players.json)
    static ServerPlayersState LoadPlayersState(const std::filesystem::path& server_dir);
    static std::string ResolvePlayerUuid(const std::string& username, bool online_mode);
    static bool AddOp(const std::filesystem::path& server_dir, const std::string& username, int level, bool online_mode, std::string& out_error);
    static bool RemoveOp(const std::filesystem::path& server_dir, const std::string& username, std::string& out_error);
    static bool AddWhitelist(const std::filesystem::path& server_dir, const std::string& username, bool online_mode, std::string& out_error);
    static bool RemoveWhitelist(const std::filesystem::path& server_dir, const std::string& username, std::string& out_error);
    static bool AddBan(const std::filesystem::path& server_dir, const std::string& username, const std::string& reason, bool online_mode, std::string& out_error);
    static bool RemoveBan(const std::filesystem::path& server_dir, const std::string& username, std::string& out_error);

    // True for modded platforms that use mods/ (Fabric, Quilt, Forge, NeoForge)
    static bool IsModdedPlatform(const std::string& platform);
    // True for plugin platforms that use plugins/ (Paper, Purpur)
    static bool IsPluginPlatform(const std::string& platform);

private:
    std::vector<ServerInstance> servers_;
    std::string selected_id_;
};

} // namespace blaze::servers
