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
#include <QUuid>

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

QString NoteFile(const std::filesystem::path& dir, const QString& id) {
    // Original installations used note.md for the only note in each scope.
    static const QRegularExpression valid("^(note|[0-9a-f]{32})$");
    if (!valid.match(id).hasMatch()) return {};
    return QString::fromStdWString((dir / (id.toStdString() + ".md")).wstring());
}

constexpr auto markdownFeatures = QTextDocument::MarkdownFeatures(QTextDocument::MarkdownDialectGitHub) | QTextDocument::MarkdownNoHTML;
} // namespace

Scratchpad::Scratchpad(std::filesystem::path root) : root_(std::move(root)) {}

std::filesystem::path Scratchpad::folder(const QString& key) const {
    return root_ / (key == "global" ? "global" : Digest(key).toStdString());
}

QString Scratchpad::newNoteId() const {
    return QUuid::createUuid().toString(QUuid::Id128);
}

QVariantList Scratchpad::notes(const QString& key) const {
    const QDir dir(QString::fromStdWString(folder(key).wstring()));
    QVariantList result;
    for (const auto& file : dir.entryInfoList({"*.md"}, QDir::Files, QDir::Time)) {
        const auto id = file.completeBaseName();
        if (NoteFile(folder(key), id).isEmpty()) continue;
        QFile input(file.absoluteFilePath());
        QString title;
        if (input.open(QIODevice::ReadOnly)) {
            const auto first = QString::fromUtf8(input.read(2048)).trimmed().section('\n', 0, 0);
            title = plainText(first).simplified();
        }
        result.append(QVariantMap{{"id", id}, {"title", title.isEmpty() ? QStringLiteral("Untitled note") : title}});
    }
    return result;
}

QVariantMap Scratchpad::readNote(const QString& key, const QString& id) const {
    const auto path = NoteFile(folder(key), id);
    if (key.isEmpty() || path.isEmpty()) return {{"ok", false}};
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {{"ok", false}};
    const auto bytes = file.readAll();
    return {{"ok", file.error() == QFileDevice::NoError}, {"text", QString::fromUtf8(bytes)}};
}

bool Scratchpad::saveNote(const QString& key, const QString& id, const QString& text) {
    const auto path = NoteFile(folder(key), id);
    if (key.isEmpty() || path.isEmpty() || !files::WriteAtomic(path.toStdWString(), text.toUtf8().toStdString())) return false;
    const auto source = "note/" + key + "/" + id;
    for (const auto& pin : std::as_const(pins_)) {
        if (pin.toMap().value("source") == source) {
            refreshPins(source, noteRows(text, version_));
            break;
        }
    }
    return true;
}

bool Scratchpad::removeNote(const QString& key, const QString& id) {
    const auto path = NoteFile(folder(key), id);
    if (key.isEmpty() || path.isEmpty() || !QFile::remove(path)) return false;
    refreshPins("note/" + key + "/" + id, {});
    return true;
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
    refreshPins("list/" + key + "/" + id, saved);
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
    if (!WriteList(file, list)) return false;
    if (checked) refreshPins("list/" + key + "/" + id, rows);
    return true;
}

bool Scratchpad::removeList(const QString& key, const QString& id) {
    const auto file = ListFile(folder(key), id);
    if (file.isEmpty() || !QFile::remove(file)) return false;
    refreshPins("list/" + key + "/" + id, {});
    emit listsChanged(key, {});
    return true;
}

static bool SameItem(const QVariantMap& first, const QVariantMap& second) {
    return first.value("blockId") == second.value("blockId") &&
           first.value("occurrence").toInt() == second.value("occurrence").toInt();
}

void Scratchpad::setPin(const QString& instance, const QString& source, const QVariantMap& row, bool pin) {
    if (source.isEmpty() || row.value("blockId").toString().isEmpty()) return;
    for (int i = 0; i < pins_.size(); ++i) {
        const auto item = pins_[i].toMap();
        if (item.value("instance") != instance || item.value("source") != source || !SameItem(item, row)) continue;
        if (pin) return;
        pins_.removeAt(i);
        emit pinsChanged();
        return;
    }
    if (!pin || row.value("checked").toBool() || row.value("count").toInt() <= 0) return;
    auto item = row;
    item["instance"] = instance;
    item["source"] = source;
    pins_.append(item);
    emit pinsChanged();
}

void Scratchpad::refreshPins(const QString& source, const QVariantList& rows) {
    auto next = pins_;
    for (int i = next.size() - 1; i >= 0; --i) {
        const auto pin = next[i].toMap();
        if (pin.value("source") != source) continue;
        QVariantMap replacement;
        for (const auto& entry : rows) {
            auto row = entry.toMap();
            if (!SameItem(pin, row) || row.value("checked").toBool()) continue;
            replacement = row;
            replacement["source"] = source;
            replacement["instance"] = pin.value("instance");
            break;
        }
        if (replacement.isEmpty()) next.removeAt(i);
        else next[i] = replacement;
    }
    if (next != pins_) {
        pins_ = next;
        emit pinsChanged();
    }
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
