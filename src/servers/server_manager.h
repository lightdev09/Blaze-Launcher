#pragma once

#include "mojang/version_manifest.h"

#include <atomic>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::servers {

struct ServerInstance {
    std::string id;
    std::string name;
    std::string platform = "Paper"; // "Vanilla", "Fabric", "Paper", "Purpur"
    std::string mc_version = "1.21.4";
    int ram_mb = 4096;
    int port = 25565;
    std::string motd = "A Blaze Launcher Server";
    int max_players = 20;
    std::string gamemode = "survival";
    std::string difficulty = "normal";
    bool online_mode = true;
    bool eula_accepted = true;
};

using ServerStatusCallback = std::function<void(const std::string& status)>;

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
                                 bool eula_accepted);

    bool DeleteServer(const std::string& id);

    std::filesystem::path ServerDir(const ServerInstance& srv) const;

    // Writes eula.txt and server.properties (merging with existing keys on disk)
    void WriteConfigFiles(const ServerInstance& srv) const;

    // Ensures server.jar exists for Vanilla / Fabric / Paper / Purpur, downloading it if missing
    static bool EnsureServerJar(const ServerInstance& srv,
                                const std::filesystem::path& srv_dir,
                                const mojang::VersionManifest& manifest,
                                ServerStatusCallback on_status,
                                const std::atomic<bool>& cancel_flag,
                                int& out_required_java_major,
                                std::string& out_java_component,
                                std::string& out_error);

private:
    std::vector<ServerInstance> servers_;
    std::string selected_id_;
};

} // namespace blaze::servers
