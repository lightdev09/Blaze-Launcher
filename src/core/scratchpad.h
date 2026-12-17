#pragma once

#include <QObject>
#include <QHash>
#include <QVariantMap>
#include <filesystem>

namespace blaze {

class Scratchpad final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList pins READ pins NOTIFY pinsChanged)
public:
    explicit Scratchpad(std::filesystem::path root);
    Q_INVOKABLE QVariantList notes(const QString& key) const;
    Q_INVOKABLE QString newNoteId() const;
    Q_INVOKABLE QVariantMap readNote(const QString& key, const QString& id) const;
    Q_INVOKABLE bool saveNote(const QString& key, const QString& id, const QString& text);
    Q_INVOKABLE bool removeNote(const QString& key, const QString& id);
    Q_INVOKABLE QVariantList lists(const QString& key) const;
    Q_INVOKABLE bool storeList(const QString& key, const QString& source, const QString& title,
                               const QString& unit, const QString& order, const QVariantList& rows);
    Q_INVOKABLE bool checkItem(const QString& key, const QString& id, int index, bool checked);
    Q_INVOKABLE bool removeList(const QString& key, const QString& id);
    Q_INVOKABLE QString preview(const QString& markdown) const;
    Q_INVOKABLE QString plainText(const QString& markdown) const;
    Q_INVOKABLE QVariantList suggestions(const QString& text, int cursor, const QString& version);
    Q_INVOKABLE QVariantList noteRows(const QString& text, const QString& version);
    QVariantList pins() const { return pins_; }
    Q_INVOKABLE void setPin(const QString& instance, const QString& source, const QVariantMap& row, bool pin);
signals:
    void listsChanged(const QString& key, const QString& id);
    void pinsChanged();

private:
    std::filesystem::path root_;
    std::filesystem::path folder(const QString& key) const;
    void loadMaterials(const QString& version);
    QVariantList matches(const QString& line, bool suggest) const;
    struct Material { QString id, name, search; };
    QString version_;
    QList<Material> materials_;
    QHash<QString, int> names_;
    QVariantList pins_;
    void refreshPins(const QString& source, const QVariantList& rows);
};
} // namespace blaze
