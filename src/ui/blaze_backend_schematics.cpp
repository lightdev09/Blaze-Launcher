#include "ui/blaze_backend.h"
#include "ui/backend_format.h"
#include "core/paths.h"
#include "core/process.h"
#include <QUrl>
#include <algorithm>
#include <unordered_set>
#ifdef _WIN32
#include <windows.h>
#include <shellapi.h>
#endif

namespace blaze::ui {

// =============================================================================
// Built-In 3D Schematics Browser (<instance>/.minecraft/schematics & WorldEdit)
// =============================================================================
void BlazeBackend::refreshInstanceSchematics() {
    cached_schematics_list_.clear();
    const auto* inst = instances_.SelectedInstance();
    if (!inst) {
        emit schematicsChanged();
        return;
    }

    const auto game_dir = instances_.InstanceGameDir(*inst);
    std::error_code ec;

    struct SchemRow {
        std::string file_name;
        std::string rel_path;
        std::filesystem::path full_path;
        std::string format;
        std::string source_label;
        uint64_t bytes = 0;
        std::filesystem::file_time_type mtime{};
    };
    std::vector<SchemRow> rows;
    std::unordered_set<std::string> seen;

    auto scan_root = [&](const std::filesystem::path& root_dir, const std::string& source_lbl) {
        if (!std::filesystem::exists(root_dir, ec) || !std::filesystem::is_directory(root_dir, ec)) return;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(
                 root_dir, std::filesystem::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            const std::string ext = ToLowerAscii(entry.path().extension().string());
            if (ext != ".litematic" && ext != ".schem" && ext != ".nbt" && ext != ".schematic") continue;
            const std::string key = ToLowerAscii(entry.path().string());
            if (!seen.insert(key).second) continue;

            SchemRow r;
            r.file_name = entry.path().filename().string();
            const auto rel = std::filesystem::relative(entry.path(), root_dir, ec);
            r.rel_path = ec ? r.file_name : rel.generic_string();
            r.full_path = entry.path();
            r.format = ext.substr(1);
            for (char& c : r.format) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
            r.source_label = source_lbl;
            r.bytes = entry.file_size(ec);
            r.mtime = entry.last_write_time(ec);
            rows.push_back(std::move(r));
        }
    };

    scan_root(game_dir / "schematics", "schematics");
    scan_root(game_dir / "config" / "worldedit" / "schematics", "worldedit");

    std::sort(rows.begin(), rows.end(), [](const SchemRow& a, const SchemRow& b) {
        if (a.mtime != b.mtime) return a.mtime > b.mtime;
        return a.file_name < b.file_name;
    });

    cached_schematics_list_.reserve(static_cast<qsizetype>(rows.size()));
    for (const auto& r : rows) {
        QVariantMap m;
        m["fileName"] = QString::fromStdString(r.file_name);
        m["displayName"] = QString::fromStdString(r.full_path.stem().string());
        m["relPath"] = QString::fromStdString(r.rel_path);
        m["fullPath"] = QString::fromStdString(r.full_path.string());
        m["format"] = QString::fromStdString(r.format);
        m["sourceLabel"] = QString::fromStdString(r.source_label);
        m["sizeLabel"] = FormatBytesCompact(r.bytes);
        m["dateLabel"] = FormatFileModifiedTime(r.mtime);
        cached_schematics_list_.append(std::move(m));
    }
    emit schematicsChanged();
}

void BlazeBackend::importSchematicFile(const QString& fileUrlOrPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileUrlOrPath.trimmed().isEmpty()) return;

    QString local = fileUrlOrPath.trimmed();
    if (local.startsWith(QStringLiteral("file://"), Qt::CaseInsensitive)) {
        local = QUrl(local).toLocalFile();
    }
    const std::filesystem::path src(paths::Utf8ToWide(local.toStdString()));
    std::error_code ec;
    if (!std::filesystem::exists(src, ec) || !std::filesystem::is_regular_file(src, ec)) {
        error_banner_ = QStringLiteral("Schematic file not found.");
        emit stateChanged();
        return;
    }
    const std::string ext = ToLowerAscii(src.extension().string());
    if (ext != ".litematic" && ext != ".schem" && ext != ".nbt" && ext != ".schematic") {
        error_banner_ = QStringLiteral("Unsupported schematic format. Use .litematic, .schem, .nbt, or .schematic.");
        emit stateChanged();
        return;
    }

    const auto dst_dir = instances_.InstanceGameDir(*inst) / "schematics";
    std::filesystem::create_directories(dst_dir, ec);
    const auto dst = dst_dir / src.filename();
    std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to import schematic: " + ec.message());
    } else {
        notice_banner_ = QString("Imported schematic '%1'.").arg(QString::fromStdString(src.filename().string()));
        error_banner_.clear();
        refreshInstanceSchematics();
    }
    emit stateChanged();
}

void BlazeBackend::deleteSchematicFile(const QString& fullPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fullPath.trimmed().isEmpty()) return;

    std::error_code ec;
    const auto game_dir = std::filesystem::weakly_canonical(instances_.InstanceGameDir(*inst), ec);
    const auto target = std::filesystem::weakly_canonical(paths::Utf8ToWide(fullPath.trimmed().toStdString()), ec);
    // Safety check: only allow deleting files inside this instance's game directory
    const std::string g_low = ToLowerAscii(game_dir.string());
    const std::string t_low = ToLowerAscii(target.string());
    if (g_low.empty() || t_low.rfind(g_low, 0) != 0) return;

    const std::string fname = target.filename().string();
    std::filesystem::remove(target, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to delete schematic: " + ec.message());
    } else {
        notice_banner_ = QString("Deleted schematic '%1'.").arg(QString::fromStdString(fname));
        error_banner_.clear();
        refreshInstanceSchematics();
    }
    emit stateChanged();
}

void BlazeBackend::revealSchematicFile(const QString& fullPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    const auto schem_dir = instances_.InstanceGameDir(*inst) / "schematics";
    std::error_code ec;
    if (fullPath.trimmed().isEmpty()) {
        std::filesystem::create_directories(schem_dir, ec);
        proc::OpenFolderInExplorer(schem_dir);
        return;
    }
    const std::filesystem::path target(paths::Utf8ToWide(fullPath.trimmed().toStdString()));
    if (!std::filesystem::exists(target, ec)) {
        std::filesystem::create_directories(schem_dir, ec);
        proc::OpenFolderInExplorer(schem_dir);
        return;
    }
#ifdef _WIN32
    std::wstring arg = L"/select,\"" + target.wstring() + L"\"";
    ShellExecuteW(nullptr, L"open", L"explorer.exe", arg.c_str(), nullptr, SW_SHOWNORMAL);
#else
    proc::OpenFolderInExplorer(target.parent_path());
#endif
}

} // namespace blaze::ui
