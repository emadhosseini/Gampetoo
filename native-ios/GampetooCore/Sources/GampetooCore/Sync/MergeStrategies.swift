import Foundation

/// Exact Swift port of `src/sync/mergeStrategies.ts` and `mergeByKey` from
/// `src/sync/remoteSync.ts` so iOS Native and Web PWA resolve multi-device
/// conflicts identically.
public enum MergeStrategies {
    public struct MergeResult: Equatable, Sendable {
        public var values: [String: String]
        public var times: [String: String]

        public init(values: [String: String], times: [String: String]) {
            self.values = values
            self.times = times
        }
    }

    // MARK: - Top-level mergeByKey

    public static func mergeByKey(
        local: [String: String],
        localTimes: [String: String],
        remote: [String: String],
        remoteTimes: [String: String],
        dirtyKeys: Set<String>,
        todayISO: String = DateUtility.todayLocalISO(),
        nowUTCISO: String = DateUtility.nowUTCISO8601()
    ) -> MergeResult {
        var values: [String: String] = [:]
        var times: [String: String] = [:]

        let deletedIds = Set(safeIdList(local[SyncKeys.dailyLogDeleted]) + safeIdList(remote[SyncKeys.dailyLogDeleted]))

        for base in SyncKeys.allSyncedBaseKeys {
            let lt = localTimes[base]
            let rt = remoteTimes[base]

            let isDirtyDeletion = dirtyKeys.contains(base) && local[base] == nil
            let combined: String? = isDirtyDeletion
                ? nil
                : mergeCollection(
                    base: base,
                    local: local[base],
                    remote: remote[base],
                    deletedIds: deletedIds
                )

            var value: String?
            var time: String?

            if isDirtyDeletion {
                value = nil
                time = lt ?? nowUTCISO
            } else if let combined {
                value = combined
                if let lt, let rt {
                    time = lt > rt ? lt : rt
                } else {
                    time = lt ?? rt
                }
            } else if SyncKeys.dayScopedKeys.contains(base)
                        && isAboutToday(remote[base], todayISO: todayISO) != isAboutToday(local[base], todayISO: todayISO) {
                let preferRemote = isAboutToday(remote[base], todayISO: todayISO)
                value = preferRemote ? remote[base] : local[base]
                time = preferRemote ? rt : lt
            } else if dirtyKeys.contains(base) {
                value = local[base]
                time = lt ?? nowUTCISO
            } else if let lt, (rt == nil || lt > rt!) {
                value = local[base]
                time = lt
            } else if let rt {
                value = remote[base]
                time = rt
            } else {
                value = local[base] ?? remote[base]
            }

            if let value { values[base] = value }
            if let time { times[base] = time }
        }

        return MergeResult(values: values, times: times)
    }

    // MARK: - Collection dispatcher

    public static func mergeCollection(
        base: String,
        local: String?,
        remote: String?,
        deletedIds: Set<String>
    ) -> String? {
        guard let local, let remote else { return nil }

        if base == SyncKeys.dailyLog {
            return mergeDailyLog(localRaw: local, remoteRaw: remote, deletedIds: deletedIds)
        }
        if SyncKeys.metricLogKeys.contains(base) {
            return mergeMetricLog(localRaw: local, remoteRaw: remote)
        }
        if base == SyncKeys.programs {
            return mergeProgramsState(localRaw: local, remoteRaw: remote)
        }
        if base == SyncKeys.dailyLogDeleted {
            return mergeIdList(localRaw: local, remoteRaw: remote)
        }
        if base == SyncKeys.workoutCompletionLog {
            return mergeCompletionLog(localRaw: local, remoteRaw: remote)
        }
        return nil
    }

    // MARK: - 1. emad-daily-log

    public static func mergeDailyLog(
        localRaw: String?,
        remoteRaw: String?,
        deletedIds: Set<String>
    ) -> String {
        let local = parseJSONObject(localRaw)
        let remote = parseJSONObject(remoteRaw)
        var merged: [String: Any] = [:]

        let allDates = Set(local.keys).union(remote.keys)
        for date in allDates {
            let localMeals = (local[date] as? [String: Any])?["meals"] as? [String: Any] ?? [:]
            let remoteMeals = (remote[date] as? [String: Any])?["meals"] as? [String: Any] ?? [:]
            var mergedMeals: [String: Any] = [:]

            for mealId in Set(localMeals.keys).union(remoteMeals.keys) {
                var byId: [String: [String: Any]] = [:]
                var order: [String] = []

                let remoteList = remoteMeals[mealId] as? [[String: Any]] ?? []
                let localList = localMeals[mealId] as? [[String: Any]] ?? []

                for entry in remoteList {
                    if let id = entry["id"] as? String, !deletedIds.contains(id) {
                        if byId[id] == nil { order.append(id) }
                        byId[id] = entry
                    }
                }
                for entry in localList {
                    if let id = entry["id"] as? String, !deletedIds.contains(id) {
                        if byId[id] == nil { order.append(id) }
                        byId[id] = entry
                    }
                }

                let finalList = order.compactMap { byId[$0] }
                if !finalList.isEmpty {
                    mergedMeals[mealId] = finalList
                }
            }

            merged[date] = ["meals": mergedMeals]
        }

        return stringifyJSON(merged) ?? "{}"
    }

    // MARK: - 2. Date-keyed Metric Logs

    public static func mergeMetricLog(localRaw: String?, remoteRaw: String?) -> String {
        let local = parseJSONArrayOfObjects(localRaw)
        let remote = parseJSONArrayOfObjects(remoteRaw)

        var byDate: [String: [String: Any]] = [:]

        for entry in remote {
            if let date = entry["date"] as? String {
                byDate[date] = entry
            }
        }

        for entry in local {
            guard let date = entry["date"] as? String else { continue }
            if let existing = byDate[date],
               let existingAt = existing["at"] as? String,
               let entryAt = entry["at"] as? String,
               entryAt < existingAt {
                continue
            }
            byDate[date] = entry
        }

        let sorted = byDate.values.sorted { lhs, rhs in
            let l = lhs["date"] as? String ?? ""
            let r = rhs["date"] as? String ?? ""
            return l < r
        }

        return stringifyJSON(sorted) ?? "[]"
    }

    // MARK: - 3. emad-workout-completion-log

    public static func mergeCompletionLog(localRaw: String?, remoteRaw: String?) -> String {
        func normalize(_ raw: String?) -> [[String: Any]] {
            guard let raw,
                  let data = raw.data(using: .utf8),
                  let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
                return []
            }
            return array.compactMap { item in
                if let date = item as? String {
                    return ["date": date]
                }
                return item as? [String: Any]
            }
        }

        var byDate: [String: [String: Any]] = [:]
        var order: [String] = []

        for entry in normalize(remoteRaw) + normalize(localRaw) {
            guard let date = entry["date"] as? String else { continue }
            if byDate[date] == nil { order.append(date) }
            let existing = byDate[date] ?? [:]
            var combined = existing
            for (k, v) in entry {
                combined[k] = v
            }
            byDate[date] = combined.count >= existing.count ? combined : existing
        }

        let result = order.compactMap { byDate[$0] }
        return stringifyJSON(result) ?? "[]"
    }

    // MARK: - 4. emad-programs

    public static func mergeProgramsState(localRaw: String?, remoteRaw: String?) -> String? {
        guard let localRaw, let remoteRaw else { return nil }
        guard let localData = localRaw.data(using: .utf8),
              let remoteData = remoteRaw.data(using: .utf8),
              let localObj = try? JSONSerialization.jsonObject(with: localData) as? [String: Any],
              let remoteObj = try? JSONSerialization.jsonObject(with: remoteData) as? [String: Any] else {
            return nil
        }

        let localPrograms = localObj["programs"] as? [[String: Any]] ?? []
        let remotePrograms = remoteObj["programs"] as? [[String: Any]] ?? []

        func isUninitializedDefault(_ programs: [[String: Any]]) -> Bool {
            guard programs.count == 1, let only = programs.first else { return false }
            let startDate = (only["startDate"] as? String) ?? ""
            let days = (only["workout"] as? [String: Any])?["days"] as? [Any] ?? []
            return startDate.isEmpty && days.isEmpty
        }

        func hasConfiguredDays(_ programs: [[String: Any]]) -> Bool {
            programs.contains { prog in
                let days = (prog["workout"] as? [String: Any])?["days"] as? [Any] ?? []
                return !days.isEmpty
            }
        }

        if isUninitializedDefault(localPrograms) && hasConfiguredDays(remotePrograms) {
            return remoteRaw
        }
        if isUninitializedDefault(remotePrograms) && hasConfiguredDays(localPrograms) {
            return localRaw
        }

        guard (localObj["activeProgramId"] as? String) == (remoteObj["activeProgramId"] as? String),
              localPrograms.count == remotePrograms.count else {
            return nil
        }

        var remoteById: [String: [String: Any]] = [:]
        for p in remotePrograms {
            if let id = p["id"] as? String { remoteById[id] = p }
        }

        var mergedPrograms: [[String: Any]] = []
        for localProg in localPrograms {
            guard let id = localProg["id"] as? String,
                  let remoteProg = remoteById[id] else {
                return nil
            }

            var localWithoutAnchor = localProg
            localWithoutAnchor.removeValue(forKey: "cycleAnchor")
            var remoteWithoutAnchor = remoteProg
            remoteWithoutAnchor.removeValue(forKey: "cycleAnchor")

            guard canonicalJSON(localWithoutAnchor) == canonicalJSON(remoteWithoutAnchor) else {
                return nil
            }

            let localAnchor = localProg["cycleAnchor"] as? [String: Any]
            let remoteAnchor = remoteProg["cycleAnchor"] as? [String: Any]

            var chosenAnchor = localAnchor ?? remoteAnchor
            if let la = localAnchor, let ra = remoteAnchor {
                let lIdx = (la["dayIndex"] as? Int) ?? (la["dayIndex"] as? NSNumber)?.intValue ?? 0
                let rIdx = (ra["dayIndex"] as? Int) ?? (ra["dayIndex"] as? NSNumber)?.intValue ?? 0
                chosenAnchor = rIdx > lIdx ? ra : la
            }

            var outProg = localProg
            if let chosenAnchor {
                outProg["cycleAnchor"] = chosenAnchor
            }
            mergedPrograms.append(outProg)
        }

        var mergedRoot = localObj
        mergedRoot["programs"] = mergedPrograms
        return stringifyJSON(mergedRoot)
    }

    // MARK: - 5. ID List Union

    public static func mergeIdList(localRaw: String?, remoteRaw: String?) -> String {
        var seen = Set<String>()
        var result: [String] = []
        for id in safeIdList(localRaw) + safeIdList(remoteRaw) {
            if seen.insert(id).inserted {
                result.append(id)
            }
        }
        return stringifyJSON(result) ?? "[]"
    }

    // MARK: - Helpers

    public static func isAboutToday(_ raw: String?, todayISO: String) -> Bool {
        guard let raw,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lastDate = obj["lastDate"] as? String else {
            return false
        }
        return lastDate == todayISO
    }

    private static func safeIdList(_ raw: String?) -> [String] {
        guard let raw,
              let data = raw.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return []
        }
        return list
    }

    private static func parseJSONObject(_ raw: String?) -> [String: Any] {
        guard let raw,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    private static func parseJSONArrayOfObjects(_ raw: String?) -> [[String: Any]] {
        guard let raw,
              let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr
    }

    private static func stringifyJSON(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func canonicalJSON(_ object: Any) -> String? {
        stringifyJSON(object)
    }
}
