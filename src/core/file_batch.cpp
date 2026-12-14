#include "core/file_batch.h"
#include "core/crypto.h"

#include <QSaveFile>

namespace blaze::files {
namespace fs = std::filesystem;

bool WriteAtomic(const fs::path& path, const std::string& bytes) {
    std::error_code ec;
    if (!path.parent_path().empty()) fs::create_directories(path.parent_path(), ec);
    QSaveFile file(QString::fromStdWString(path.wstring()));
    const auto size = static_cast<qint64>(bytes.size());
    return !ec && file.open(QIODevice::WriteOnly) &&
           file.write(bytes.data(), size) == size && file.commit();
}

FileBatch::FileBatch(const Path& root)
    : dir_(QString::fromStdWString((root / ".blaze-stage-XXXXXX").wstring())) {}

FileBatch::~FileBatch() {
    if (pending_) Undo();
}

bool FileBatch::Stage(const Path& source, const Path& target, std::string& error,
                      const std::string& expected_sha1) {
    if (!dir_.isValid() || !targets_.insert(QString::fromStdWString(target.lexically_normal().wstring()).toCaseFolded()).second) {
        error = "Cannot stage file (duplicate destination or unavailable staging area): " + target.string();
        return false;
    }
    const auto base = Path(dir_.path().toStdWString()) / std::to_string(changes_.size());
    Path staged;
    if (!source.empty()) {
        staged = base;
        std::error_code ec;
        if (!fs::copy_file(source, staged, ec)) {
            error = "Cannot stage " + source.string() + ": " + ec.message();
            return false;
        }
        if (!expected_sha1.empty()) {
            const auto hash = crypto::Sha1FileHex(staged);
            if (!hash || QString::fromStdString(*hash).compare(QString::fromStdString(expected_sha1), Qt::CaseInsensitive)) {
                error = "Snapshot checksum mismatch for " + target.string();
                return false;
            }
        }
    }
    changes_.push_back({target, staged, Path(base).concat(".old")});
    return true;
}

bool FileBatch::Remove(const Path& target, std::string& error) {
    return Stage({}, target, error);
}

bool FileBatch::Apply(std::string& error) {
    pending_ = true;
    for (auto& c : changes_) {
        std::error_code ec;
        if (fs::exists(c.target, ec)) {
            if (!fs::is_regular_file(c.target, ec)) {
                error = "Expected a regular file at " + c.target.string();
                return false;
            }
            fs::rename(c.target, c.original, ec);
            c.saved = !ec;
        }
        if (!ec && !c.staged.empty()) {
            fs::create_directories(c.target.parent_path(), ec);
            if (!ec) fs::rename(c.staged, c.target, ec);
            c.installed = !ec;
        }
        if (ec) {
            error = "Failed to update " + c.target.string() + ": " + ec.message();
            return false;
        }
    }
    return true;
}

void FileBatch::Undo() {
    for (auto it = changes_.rbegin(); it != changes_.rend(); ++it) {
        std::error_code ec;
        if (it->installed) fs::remove(it->target, ec);
        if (!ec && it->saved) fs::rename(it->original, it->target, ec);
        if (ec) dir_.setAutoRemove(false); // Preserve originals if a lock prevents recovery.
    }
}
} // namespace blaze::files
