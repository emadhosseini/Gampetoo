import Foundation

public struct SupabaseConfig: Sendable, Equatable {
    public let url: URL
    public let anonKey: String

    public init?(urlString: String, anonKey: String) {
        guard let url = URL(string: urlString), !anonKey.isEmpty else { return nil }
        self.url = url
        self.anonKey = anonKey
    }
}

public struct AuthSession: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let userId: String
    public let email: String
    public let expiresAt: Date

    public var isExpiredOrExpiringSoon: Bool {
        Date().addingTimeInterval(60) >= expiresAt
    }
}

public struct RemoteUserDataRow: Sendable {
    public let values: [String: String]
    public let times: [String: String]
    public let updatedAt: String
    public let hasMeta: Bool
}

public enum SupabaseError: LocalizedError, Sendable {
    case notConfigured
    case invalidCredentials
    case alreadyRegistered
    case pinTooShort(Int)
    case unauthorized
    case network(String)
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            "همگام‌سازی با سرور فعال نیست."
        case .invalidCredentials:
            "نام کاربری یا رمز اشتباه است."
        case .alreadyRegistered:
            "این نام کاربری قبلاً ثبت شده. از گزینه «ورود» استفاده کن."
        case .pinTooShort(let min):
            "رمز باید حداقل \(min) کاراکتر باشد."
        case .unauthorized:
            "نشست معتبر نیست. دوباره وارد شو."
        case .network(let msg):
            "ارتباط با سرور برقرار نشد: \(msg)"
        case .server(let msg):
            msg
        }
    }
}

/// Zero-dependency native URLSession client for Supabase Auth, `user_data`
/// PostgREST endpoints, and Gampetoo's Edge Functions.
public final class SupabaseService: @unchecked Sendable {
    public static let minPinLength = 6
    private static let emailDomain = "gampetoo.local"
    private static let sessionKeychainAccount = "supabase_auth_session_v1"

    public let config: SupabaseConfig?
    private let urlSession: URLSession
    private let keychain: KeychainStore
    private let lock = NSLock()
    private var cachedSession: AuthSession?

    public init(
        config: SupabaseConfig?,
        urlSession: URLSession = .shared,
        keychain: KeychainStore = KeychainStore()
    ) {
        self.config = config
        self.urlSession = urlSession
        self.keychain = keychain
        if let data = keychain.load(account: Self.sessionKeychainAccount),
           let restored = try? JSONDecoder().decode(AuthSession.self, from: data) {
            self.cachedSession = restored
        }
    }

    public var isConfigured: Bool { config != nil }

    public var currentSession: AuthSession? {
        lock.withLock { cachedSession }
    }

    public static func usernameToEmail(_ username: String) -> String {
        "\(username.lowercased())@\(emailDomain)"
    }

    // MARK: - Auth

    public func signIn(username: String, pin: String) async throws -> AuthSession {
        guard let config else { throw SupabaseError.notConfigured }
        guard pin.count >= Self.minPinLength else { throw SupabaseError.pinTooShort(Self.minPinLength) }

        let url = config.url.appendingPathComponent("auth/v1/token")
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "grant_type", value: "password")]

        let body = ["email": Self.usernameToEmail(username), "password": pin]
        let (data, response) = try await performJSONRequest(url: comps.url!, method: "POST", body: body, token: nil)

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.invalidCredentials
        }
        return try saveAuthResponse(data)
    }

    public func signUp(username: String, pin: String) async throws -> AuthSession {
        guard let config else { throw SupabaseError.notConfigured }
        guard pin.count >= Self.minPinLength else { throw SupabaseError.pinTooShort(Self.minPinLength) }

        let url = config.url.appendingPathComponent("auth/v1/signup")
        let body = ["email": Self.usernameToEmail(username), "password": pin]
        let (data, response) = try await performJSONRequest(url: url, method: "POST", body: body, token: nil)

        guard (200...299).contains(response.statusCode) else {
            let msg = extractErrorMessage(from: data)?.lowercased() ?? ""
            if msg.contains("already registered") {
                throw SupabaseError.alreadyRegistered
            }
            throw SupabaseError.server(extractErrorMessage(from: data) ?? "خطا در ثبت‌نام.")
        }
        return try saveAuthResponse(data)
    }

    public func signInOrSignUp(username: String, pin: String) async throws -> AuthSession {
        do {
            return try await signIn(username: username, pin: pin)
        } catch SupabaseError.invalidCredentials {
            do {
                return try await signUp(username: username, pin: pin)
            } catch SupabaseError.alreadyRegistered {
                throw SupabaseError.invalidCredentials
            }
        }
    }

    public func validAccessToken() async throws -> AuthSession {
        guard let session = currentSession else { throw SupabaseError.unauthorized }
        if !session.isExpiredOrExpiringSoon {
            return session
        }
        return try await refreshSession(refreshToken: session.refreshToken)
    }

    public func refreshSession(refreshToken: String) async throws -> AuthSession {
        guard let config else { throw SupabaseError.notConfigured }
        let url = config.url.appendingPathComponent("auth/v1/token")
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]

        let (data, response) = try await performJSONRequest(
            url: comps.url!,
            method: "POST",
            body: ["refresh_token": refreshToken],
            token: nil
        )

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.unauthorized
        }
        return try saveAuthResponse(data)
    }

    public func signOut() {
        lock.withLock { cachedSession = nil }
        keychain.delete(account: Self.sessionKeychainAccount)
    }

    // MARK: - user_data PostgREST

    public func fetchUserData() async throws -> RemoteUserDataRow? {
        guard let config else { throw SupabaseError.notConfigured }
        let session = try await validAccessToken()

        var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/user_data"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "select", value: "data,updated_at"),
            URLQueryItem(name: "user_id", value: "eq.\(session.userId)"),
        ]

        let (data, response) = try await performJSONRequest(
            url: comps.url!,
            method: "GET",
            body: nil,
            token: session.accessToken
        )

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.server("خطا در خواندن اطلاعات از سرور (\(response.statusCode)).")
        }

        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = rows.first else {
            return nil
        }

        let updatedAt = first["updated_at"] as? String ?? DateUtility.nowUTCISO8601()
        let payload = first["data"] as? [String: Any] ?? [:]

        var values: [String: String] = [:]
        for base in SyncKeys.allSyncedBaseKeys {
            if let str = payload[base] as? String {
                values[base] = str
            }
        }

        let meta = payload[SyncKeys.metaKey] as? [String: Any]
        let hasMeta = meta != nil
        var times: [String: String] = [:]
        if let metaTimes = meta?["updatedAt"] as? [String: String] {
            times = metaTimes
        } else {
            for key in values.keys {
                times[key] = updatedAt
            }
        }

        return RemoteUserDataRow(values: values, times: times, updatedAt: updatedAt, hasMeta: hasMeta)
    }

    public func upsertUserData(values: [String: String], times: [String: String], updatedAt: String) async throws {
        guard let config else { throw SupabaseError.notConfigured }
        let session = try await validAccessToken()

        let url = config.url.appendingPathComponent("rest/v1/user_data")
        var dataPayload: [String: Any] = values
        dataPayload[SyncKeys.metaKey] = [
            "v": SyncKeys.snapshotVersion,
            "updatedAt": times,
        ]

        let row: [String: Any] = [
            "user_id": session.userId,
            "data": dataPayload,
            "updated_at": updatedAt,
        ]

        let (_, response) = try await performJSONRequest(
            url: url,
            method: "POST",
            body: row,
            token: session.accessToken,
            extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
        )

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.server("ذخیره اطلاعات روی سرور انجام نشد (\(response.statusCode)).")
        }
    }

    // MARK: - Edge Functions

    public func parseMealWithAI(text: String) async throws -> [ParsedAIMealItem] {
        guard let config else { throw SupabaseError.notConfigured }
        let session = try? await validAccessToken()
        let url = config.url.appendingPathComponent("functions/v1/parse-meal")

        let (data, response) = try await performJSONRequest(
            url: url,
            method: "POST",
            body: ["text": text],
            token: session?.accessToken
        )

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.server(extractErrorMessage(from: data) ?? "خطا در تحلیل هوش مصنوعی.")
        }

        struct Wrapper: Decodable { let items: [ParsedAIMealItem] }
        if let wrapped = try? JSONDecoder().decode(Wrapper.self, from: data) {
            return wrapped.items
        }
        return (try? JSONDecoder().decode([ParsedAIMealItem].self, from: data)) ?? []
    }

    public func deleteAccount() async throws {
        guard let config else { return }
        let session = try await validAccessToken()
        let url = config.url.appendingPathComponent("functions/v1/delete-account")

        let (data, response) = try await performJSONRequest(
            url: url,
            method: "POST",
            body: nil,
            token: session.accessToken
        )

        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.server(extractErrorMessage(from: data) ?? "حذف حساب روی سرور انجام نشد.")
        }
        signOut()
    }

    // MARK: - Push tokens (`public.device_push_tokens`, see supabase/push_notifications.sql)

    /// Port of `syncPushTokenToSupabase`: upserts `(user_id, token, platform: "ios", updated_at)` on `user_id,token`.
    /// Silently returns when not signed in; throws on transport/HTTP failure (callers ignore, like the web).
    public func upsertPushToken(_ token: String) async throws {
        guard let config else { throw SupabaseError.notConfigured }
        let session = try await validAccessToken()
        var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/device_push_tokens"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "on_conflict", value: "user_id,token")]
        let row: [String: Any] = [
            "user_id": session.userId,
            "token": token,
            "platform": "ios",
            "updated_at": DateUtility.nowUTCISO8601(),
        ]
        let (_, response) = try await performJSONRequest(
            url: comps.url!, method: "POST", body: row, token: session.accessToken,
            extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
        )
        guard (200...299).contains(response.statusCode) else {
            throw SupabaseError.server("ثبت توکن پوش انجام نشد (\(response.statusCode)).")
        }
    }

    /// Port of `sendTestPushNotification`'s edge-function call (`send-push` with `{ selfTest: true }`).
    public func sendTestPush() async -> (ok: Bool, message: String) {
        guard let config else { return (false, "اتصال به سرور فعال نیست.") }
        guard let session = try? await validAccessToken() else { return (false, "اتصال به سرور فعال نیست.") }
        let url = config.url.appendingPathComponent("functions/v1/send-push")
        guard let (data, response) = try? await performJSONRequest(
            url: url, method: "POST", body: ["selfTest": true], token: session.accessToken
        ) else {
            return (false, "تابع send-push روی Supabase دیپلوی نشده یا تنظیمات APNs کامل نیست.")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200...299).contains(response.statusCode) else {
            if let msg = obj?["error"] as? String { return (false, msg) }
            return (false, "تابع send-push روی Supabase دیپلوی نشده یا تنظیمات APNs کامل نیست.")
        }
        if let msg = obj?["error"] as? String { return (false, msg) }
        if let sent = (obj?["sent"] as? NSNumber)?.intValue, sent > 0 {
            return (true, "پوش تستی با موفقیت ارسال شد ✅")
        }
        return (false, "ارسال پوش توسط APNs پذیرفته نشد.")
    }

    // MARK: - HTTP Helpers

    private func performJSONRequest(
        url: URL,
        method: String,
        body: Any?,
        token: String?,
        extraHeaders: [String: String] = [:]
    ) async throws -> (Data, HTTPURLResponse) {
        guard let config else { throw SupabaseError.notConfigured }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://pwa.gampetoo.com", forHTTPHeaderField: "Origin")
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        do {
            let (data, response) = try await urlSession.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw SupabaseError.network("پاسخ نامعتبر از سرور.")
            }
            return (data, http)
        } catch let err as SupabaseError {
            throw err
        } catch {
            throw SupabaseError.network(error.localizedDescription)
        }
    }

    private func saveAuthResponse(_ data: Data) throws -> AuthSession {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = obj["access_token"] as? String,
              let refreshToken = obj["refresh_token"] as? String,
              let user = obj["user"] as? [String: Any],
              let userId = user["id"] as? String else {
            throw SupabaseError.server("پاسخ احراز هویت نامعتبر بود.")
        }
        let email = (user["email"] as? String) ?? ""
        let expiresIn = (obj["expires_in"] as? Double) ?? 3600
        let session = AuthSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            userId: userId,
            email: email,
            expiresAt: Date().addingTimeInterval(expiresIn)
        )
        lock.withLock { cachedSession = session }
        if let encoded = try? JSONEncoder().encode(session) {
            keychain.save(encoded, account: Self.sessionKeychainAccount)
        }
        return session
    }

    private func extractErrorMessage(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (obj["error_description"] as? String)
            ?? (obj["msg"] as? String)
            ?? (obj["error"] as? String)
            ?? (obj["message"] as? String)
    }
}
