#pragma once

#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace blaze::mojang {

struct JavaRuntime {
    std::filesystem::path executable;
    int major_version = 0;
    std::string version_string;
    std::string vendor;
};

class JavaFinder {
public:
    static std::vector<JavaRuntime> DiscoverRuntimes();
    static std::optional<JavaRuntime> InspectJava(const std::filesystem::path& java_exe);
    static std::optional<JavaRuntime> SelectBest(const std::vector<JavaRuntime>& runtimes,
                                                 int required_major,
                                                 const std::string& custom_override_path = "");
};

} // namespace blaze::mojang
