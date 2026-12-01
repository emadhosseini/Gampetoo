import Foundation
import Security

/// Abstraction over local persistence so engines never touch `localStorage`
/// or disk directly, and tests run purely in memory.
public protocol KeyValueStore: AnyObject, Sendable {
    func get(_ key: String) -> String?
    func set(_ key: String, value: String)
    func remove(_ key: String)
    func allEntries() -> [String: String]
}

public final class InMemoryKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String]

    public init(initial: [String: String] = [:]) {
        self.storage = initial
    }

    public func get(_ key: String) -> String? {
        lock.withLock { storage[key] }
    }

    public func set(_ key: String, value: String) {
        lock.withLock { storage[key] = value }
    }

    public func remove(_ key: String) {
        lock.withLock { _ = storage.removeValue(forKey: key) }
    }

    public func allEntries() -> [String: String] {
        lock.withLock { storage }
    }
}

/// Fast in-memory dictionary backed by atomic asynchronous JSON persistence
/// inside Application Support (or an iOS App Group container). Avoids both
/// WebKit's 5MB `localStorage` limit and main-thread disk I/O jank.
public final class FileKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "com.gampetoo.filestore", qos: .utility)
    private var storage: [String: String] = [:]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            self.storage = decoded
        }
    }

    public static func defaultStore(appGroupId: String? = "group.com.gampetoo.app") -> FileKeyValueStore {
        let baseDir: URL
        if let groupId = appGroupId,
           let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) {
            baseDir = groupURL.appendingPathComponent("GampetooStore", isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("GampetooStore", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        return FileKeyValueStore(fileURL: baseDir.appendingPathComponent("kv_store.json"))
    }

    public func get(_ key: String) -> String? {
        lock.withLock { storage[key] }
    }

    public func set(_ key: String, value: String) {
        let snapshot: [String: String] = lock.withLock {
            storage[key] = value
            return storage
        }
        persistAsync(snapshot)
    }

    public func remove(_ key: String) {
        let snapshot: [String: String] = lock.withLock {
            storage.removeValue(forKey: key)
            return storage
        }
        persistAsync(snapshot)
    }

    public func allEntries() -> [String: String] {
        lock.withLock { storage }
    }

    public func flushSync() {
        let snapshot = allEntries()
        writeToDisk(snapshot)
    }

    private func persistAsync(_ snapshot: [String: String]) {
        ioQueue.async { [weak self] in
            self?.writeToDisk(snapshot)
        }
    }

    private func writeToDisk(_ snapshot: [String: String]) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}

/// Secure Keychain storage for Supabase Auth tokens on iOS/macOS.
public final class KeychainStore: Sendable {
    private let service: String

    public init(service: String = "com.gampetoo.app.auth") {
        self.service = service
    }

    public func save(_ data: Data, account: String) {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public func load(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
