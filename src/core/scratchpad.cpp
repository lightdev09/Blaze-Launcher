#include "core/scratchpad.h"
#include "core/file_batch.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QTextDocument>
#include <QTextBlock>
#include <QTextList>

namespace blaze {
namespace {
QString Digest(const QString& value) {
    return QString::fromLatin1(QCryptographicHash::hash(value.toUtf8(), QCryptographicHash::Sha256).toHex());
}

QVariantMap ReadList(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {};
    return QJsonDocument::fromJson(file.readAll()).toVariant().toMap();
}

bool WriteList(const QString& file, const QVariantMap& list) {
    return files::WriteAtomic(file.toStdWString(),
        QJsonDocument::fromVariant(list).toJson(QJsonDocument::Compact).toStdString());
}

QString ListFile(const std::filesystem::path& dir, const QString& id) {
    static const QRegularExpression valid("^[0-9a-f]{64}$");
    if (!valid.match(id).hasMatch()) return {};
    return QString::fromStdWString((dir / (id.toStdString() + ".json")).wstring());
}

constexpr auto markdownFeatures = QTextDocument::MarkdownFeatures(QTextDocument::MarkdownDialectGitHub) | QTextDocument::MarkdownNoHTML;
} // namespace

Scratchpad::Scratchpad(std::filesystem::path root) : root_(std::move(root)) {}

std::filesystem::path Scratchpad::folder(const QString& key) const {
    return root_ / (key == "global" ? "global" : Digest(key).toStdString());
}

QVariantMap Scratchpad::readNote(const QString& key) const {
    QFile file(QString::fromStdWString((folder(key) / "note.md").wstring()));
    if (!file.exists()) return {{"ok", true}, {"text", QString()}};
    if (!file.open(QIODevice::ReadOnly)) return {{"ok", false}};
    const auto bytes = file.readAll();
    return {{"ok", file.error() == QFileDevice::NoError}, {"text", QString::fromUtf8(bytes)}};
}

bool Scratchpad::saveNote(const QString& key, const QString& text) const {
    return !key.isEmpty() && files::WriteAtomic(folder(key) / "note.md", text.toUtf8().toStdString());
}

QVariantList Scratchpad::lists(const QString& key) const {
    const QDir dir(QString::fromStdWString(folder(key).wstring()));
    QVariantList result;
    for (const auto& file : dir.entryInfoList({"*.json"}, QDir::Files, QDir::Time)) {
        auto list = ReadList(file.absoluteFilePath());
        if (!list.isEmpty() && list["id"].toString() == file.completeBaseName()) result.append(list);
    }
    return result;
}

bool Scratchpad::storeList(const QString& key, const QString& source, const QString& title,
                           const QString& unit, const QString& order, const QVariantList& rows) {
    if (key.isEmpty() || source.isEmpty() || rows.isEmpty()) return false;
    const auto id = Digest(source);
    const auto file = ListFile(folder(key), id);
    const auto old = ReadList(file);
    if (QFile::exists(file) && old.isEmpty()) return false;
    QHash<QString, int> collected;
    for (const auto& entry : old.value("rows").toList()) {
        const auto row = entry.toMap();
        if (row.value("checked").toBool()) collected.insert(row.value("blockId").toString(), row.value("count").toInt());
    }
    QVariantList saved;
    for (const auto& entry : rows) {
        auto row = entry.toMap();
        if (row.value("blockId").toString().isEmpty() || row.value("count").toInt() <= 0) return false;
        row["checked"] = collected.value(row.value("blockId").toString()) >= row.value("count").toInt();
        saved.append(row);
    }
    if (!WriteList(file, {{"id", id}, {"title", title}, {"unit", unit}, {"order", order}, {"rows", saved}}))
        return false;
    emit listsChanged(key, id);
    return true;
}

bool Scratchpad::checkItem(const QString& key, const QString& id, int index, bool checked) {
    const auto file = ListFile(folder(key), id);
    if (file.isEmpty()) return false;
    auto list = ReadList(file);
    auto rows = list.value("rows").toList();
    if (index < 0 || index >= rows.size()) return false;
    auto row = rows[index].toMap();
    row["checked"] = checked;
    rows[index] = row;
    list["rows"] = rows;
    return WriteList(file, list);
}

bool Scratchpad::removeList(const QString& key, const QString& id) {
    const auto file = ListFile(folder(key), id);
    if (file.isEmpty() || !QFile::remove(file)) return false;
    emit listsChanged(key, {});
    return true;
}

QString Scratchpad::preview(const QString& markdown) const {
    QTextDocument doc;
    doc.setMarkdown(markdown, markdownFeatures);
    return doc.toHtml();
}

QString Scratchpad::plainText(const QString& markdown) const {
    QTextDocument doc;
    doc.setMarkdown(markdown, markdownFeatures);
    QStringList lines;
    for (auto block = doc.begin(); block.isValid(); block = block.next()) {
        auto text = block.text();
        text.remove(QChar::ObjectReplacementCharacter);
        if (text.isEmpty()) continue;
        const auto marker = block.blockFormat().marker();
        if (marker == QTextBlockFormat::MarkerType::Checked) text.prepend("[x] ");
        else if (marker == QTextBlockFormat::MarkerType::Unchecked) text.prepend("[ ] ");
        else if (auto* list = block.textList()) text.prepend(list->itemText(block) + " ");
        lines.append(text);
    }
    return lines.join('\n').trimmed();
}
} // namespace blaze
