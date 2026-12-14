#pragma once

#include <QTemporaryDir>
#include <filesystem>
#include <set>
#include <string>
#include <vector>

namespace blaze::files {

bool WriteAtomic(const std::filesystem::path& path, const std::string& bytes);

// Stage on the destination volume. Keep originals until the caller has
// persisted its metadata. A failed Apply or an early return undoes changes.
class FileBatch {
    using Path = std::filesystem::path;
    struct Change {
        Path target, staged, original;
        bool saved = false;
        bool installed = false;
    };
    QTemporaryDir dir_;
    std::vector<Change> changes_;
    std::set<QString> targets_;
    bool pending_ = false;
    void Undo();
public:
    explicit FileBatch(const Path& root);
    ~FileBatch();
    bool Stage(const Path& source, const Path& target, std::string& error,
               const std::string& expected_sha1 = {});
    bool Remove(const Path& target, std::string& error);
    bool Apply(std::string& error);
    void Commit() { pending_ = false; }
};
} // namespace blaze::files
