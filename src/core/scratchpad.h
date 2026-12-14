#pragma once

#include <QObject>
#include <QVariantMap>
#include <filesystem>

namespace blaze {

class Scratchpad final : public QObject {
    Q_OBJECT
public:
    explicit Scratchpad(std::filesystem::path root);
    Q_INVOKABLE QVariantList notes(const QString& key) const;
    Q_INVOKABLE QString newNoteId() const;
    Q_INVOKABLE QVariantMap readNote(const QString& key, const QString& id) const;
    Q_INVOKABLE bool saveNote(const QString& key, const QString& id, const QString& text) const;
    Q_INVOKABLE bool removeNote(const QString& key, const QString& id);
    Q_INVOKABLE QVariantList lists(const QString& key) const;
    Q_INVOKABLE bool storeList(const QString& key, const QString& source, const QString& title,
                               const QString& unit, const QString& order, const QVariantList& rows);
    Q_INVOKABLE bool checkItem(const QString& key, const QString& id, int index, bool checked);
    Q_INVOKABLE bool removeList(const QString& key, const QString& id);
    Q_INVOKABLE QString preview(const QString& markdown) const;
    Q_INVOKABLE QString plainText(const QString& markdown) const;
signals:
    void listsChanged(const QString& key, const QString& id);

private:
    std::filesystem::path root_;
    std::filesystem::path folder(const QString& key) const;
};
} // namespace blaze
