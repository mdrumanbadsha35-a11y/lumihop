#pragma once

#include "backend/computermanager.h"
#include "streaming/session.h"

#include <QAbstractListModel>
#include <QVector>

class ComputerModel : public QAbstractListModel
{
    Q_OBJECT

    enum Roles
    {
        NameRole = Qt::UserRole,
        OnlineRole,
        PairedRole,
        BusyRole,
        WakeableRole,
        StatusUnknownRole,
        ServerSupportedRole,
        DetailsRole,
        UuidRole,
        LastUsedRole,
        PictureRole,
        PictureEnabledRole
    };

public:
    explicit ComputerModel(QObject* object = nullptr);

    // Must be called before any QAbstractListModel functions
    Q_INVOKABLE void initialize(ComputerManager* computerManager);

    QVariant data(const QModelIndex &index, int role) const override;

    int rowCount(const QModelIndex &parent) const override;

    virtual QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void deleteComputer(QString uuid);

    Q_INVOKABLE QString generatePinString();

    Q_INVOKABLE void pairComputer(int computerIndex, QString pin);

    Q_INVOKABLE void testConnectionForComputer(int computerIndex);

    Q_INVOKABLE void wakeComputer(int computerIndex);

    Q_INVOKABLE void renameComputer(QString uuid, QString name);

    Q_INVOKABLE Session* createSessionForCurrentGame(int computerIndex);

    // What opens when the user picks a PC: whatever is running there, or else its desktop.
    // Empty if the PC offers neither, so that the user has to choose an app.
    Q_INVOKABLE QString getDefaultAppName(int computerIndex);

    // Null if getDefaultAppName() is empty
    Q_INVOKABLE Session* createDefaultSession(int computerIndex);

    // The PC that was used last, or the first one if none was used yet
    Q_INVOKABLE int getMostRecentIndex();

    Q_INVOKABLE void setPictureEnabled(QString uuid, bool enabled);

    // Reads the times and pictures again, which a stream changes
    Q_INVOKABLE void refresh();

signals:
    void pairingCompleted(QVariant error);
    void connectionTestCompleted(int result, QString blockedPorts);

private slots:
    void handleComputerStateChanged(QSharedPointer<NvComputer> computer);

    void handlePairingCompleted(QSharedPointer<NvComputer> computer, QString error);

private:
    NvApp findDefaultApp(int computerIndex);

    QVector<QSharedPointer<NvComputer>> m_Computers;
    ComputerManager* m_ComputerManager;
    QString m_PairingComputerUuid;
};
