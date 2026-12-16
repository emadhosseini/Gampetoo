import Foundation

/// Serialized read-merge-write cloud sync engine matching `src/sync/remoteSync.ts`
/// — without any `window.location.reload()`, notifying reactive observers instead.
public actor SyncEngine {
    private let store: KeyValueStore
    private let supabase: SupabaseService
    private let onSnapshotUpdated: @Sendable () -> Void

    private var pushTask: Task<Void, Never>?
    private var isSyncing = false
    private var queuedUsername: String?

    public init(
        store: KeyValueStore,
        supabase: SupabaseService,
        onSnapshotUpdated: @escaping @Sendable () -> Void = {}
    ) {
        self.store = store
        self.supabase = supabase
        self.onSnapshotUpdated = onSnapshotUpdated
    }

    // MARK: - Bookkeeping keys

    private func keyTimesKey(_ u: String) -> String { "gampetoo-key-updated-at:\(u)" }
    private func dirtyKeysKey(_ u: String) -> String { "gampetoo-dirty-keys:\(u)" }
    private func lastSyncedKey(_ u: String) -> String { "gampetoo-last-synced-at:\(u)" }
    private func pendingKey(_ u: String) -> String { "gampetoo-sync-pending:\(u)" }

    /// Port of `resetSyncMarkers`: drops the pending push and every per-user sync bookkeeping key.
    public func resetSyncMarkers(username: String) {
        pushTask?.cancel()
        pushTask = nil
        store.remove(keyTimesKey(username))
        store.remove(dirtyKeysKey(username))
        store.remove(lastSyncedKey(username))
        store.remove(pendingKey(username))
    }

    public func markLocalChange(username: String, baseKey: String, nowUTC: String = DateUtility.nowUTCISO8601()) {
        var times = readKeyTimes(username)
        times[baseKey] = nowUTC
        writeKeyTimes(username, times)

        var dirty = readDirtyKeys(username)
        dirty.insert(baseKey)
        writeDirtyKeys(username, dirty)

        store.set(pendingKey(username), value: "1")
        schedulePush(username: username)
    }

    public func schedulePush(username: String, delayNanoseconds: UInt64 = 1_000_000_000) {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled, let self else { return }
            _ = await self.syncNow(username: username)
        }
    }

    @discardableResult
    public func syncNow(username: String) async -> Bool {
        pushTask?.cancel()
        pushTask = nil

        guard supabase.isConfigured, supabase.currentSession != nil else { return false }

        if isSyncing {
            queuedUsername = username
            return false
        }

        isSyncing = true
        defer { isSyncing = false }

        var anyLocalChange = false
        var target: String? = username

        while let current = target {
            queuedUsername = nil
            let changed = await syncOnce(username: current)
            if changed { anyLocalChange = true }
            target = queuedUsername
        }

        if anyLocalChange {
            onSnapshotUpdated()
        }
        return anyLocalChange
    }

    private func syncOnce(username: String) async -> Bool {
        let remote: RemoteUserDataRow?
        do {
            remote = try await supabase.fetchUserData()
        } catch {
            if !readDirtyKeys(username).isEmpty {
                store.set(pendingKey(username), value: "1")
            }
            return false
        }

        let local = readLocalSnapshot(username)
        let localTimes = readKeyTimes(username)

        guard let remote else {
            await writeRemote(username: username, values: local, times: localTimes)
            return false
        }

        let dirty = readDirtyKeys(username)
        let merged = MergeStrategies.mergeByKey(
            local: local,
            localTimes: localTimes,
            remote: remote.values,
            remoteTimes: remote.times,
            dirtyKeys: dirty
        )

        let localChanged = snapshotsDiffer(local, merged.values)
        if localChanged {
            writeLocalSnapshot(username, merged.values)
        }
        writeKeyTimes(username, merged.times)

        if snapshotsDiffer(remote.values, merged.values) || !remote.hasMeta {
            await writeRemote(username: username, values: merged.values, times: merged.times)
        } else {
            store.set(lastSyncedKey(username), value: remote.updatedAt)
            let remaining = clearConfirmedDirtyKeys(username: username, confirmedValues: merged.values)
            if remaining.isEmpty {
                store.remove(pendingKey(username))
            }
        }

        return localChanged
    }

    private func writeRemote(username: String, values: [String: String], times: [String: String]) async {
        let updatedAt = DateUtility.nowUTCISO8601()
        do {
            try await supabase.upsertUserData(values: values, times: times, updatedAt: updatedAt)
            store.set(lastSyncedKey(username), value: updatedAt)
            let remaining = clearConfirmedDirtyKeys(username: username, confirmedValues: values)
            if remaining.isEmpty {
                store.remove(pendingKey(username))
            }
        } catch {
            store.set(pendingKey(username), value: "1")
        }
    }

    // MARK: - Snapshot helpers

    private func readLocalSnapshot(_ username: String) -> [String: String] {
        var result: [String: String] = [:]
        for base in SyncKeys.allSyncedBaseKeys {
            if let value = store.get(SyncKeys.scoped(base, username: username)) {
                result[base] = value
            }
        }
        return result
    }

    private func writeLocalSnapshot(_ username: String, _ snapshot: [String: String]) {
        for base in SyncKeys.allSyncedBaseKeys {
            let scoped = SyncKeys.scoped(base, username: username)
            if let value = snapshot[base] {
                store.set(scoped, value: value)
            } else {
                store.remove(scoped)
            }
        }
    }

    private func snapshotsDiffer(_ a: [String: String], _ b: [String: String]) -> Bool {
        SyncKeys.allSyncedBaseKeys.contains { a[$0] != b[$0] }
    }

    private func readKeyTimes(_ username: String) -> [String: String] {
        guard let raw = store.get(keyTimesKey(username)),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func writeKeyTimes(_ username: String, _ times: [String: String]) {
        if let data = try? JSONEncoder().encode(times),
           let str = String(data: data, encoding: .utf8) {
            store.set(keyTimesKey(username), value: str)
        }
    }

    private func readDirtyKeys(_ username: String) -> Set<String> {
        guard let raw = store.get(dirtyKeysKey(username)),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(decoded)
    }

    private func writeDirtyKeys(_ username: String, _ keys: Set<String>) {
        if keys.isEmpty {
            store.remove(dirtyKeysKey(username))
        } else if let data = try? JSONEncoder().encode(Array(keys)),
                  let str = String(data: data, encoding: .utf8) {
            store.set(dirtyKeysKey(username), value: str)
        }
    }

    private func clearConfirmedDirtyKeys(username: String, confirmedValues: [String: String]) -> Set<String> {
        var dirty = readDirtyKeys(username)
        guard !dirty.isEmpty else { return dirty }
        let current = readLocalSnapshot(username)
        for base in dirty {
            if current[base] == confirmedValues[base] {
                dirty.remove(base)
            }
        }
        writeDirtyKeys(username, dirty)
        return dirty
    }
}
