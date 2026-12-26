// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CryptoKit
import Security
import IOKit

struct AccountCredentials: Codable, Sendable {
    var cookie: String
    var source: String
    var deviceID: String = ""
    var installID: String = ""
    var device: [String: String] = [:]
    var appDeviceCookie: String = ""

    func appDevice(base: [String: String]) -> [String: String] {
        var profile = base.merging(device) { _, registered in registered }
        profile["device_id"] = deviceID
        profile["iid"] = installID
        return profile
    }

    var appRequestCookie: String {
        var pairs = Self.cookiePairs(cookie)
        for (key, value) in Self.cookiePairs(appDeviceCookie) where ["install_id", "ttreq", "store-region", "store-region-src"].contains(key) {
            pairs[key] = value
        }
        pairs["install_id"] = installID
        return pairs.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    static func cookiePairs(_ value: String) -> [String: String] {
        value.split(separator: ";").reduce(into: [:]) { result, part in
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty { result[pair[0]] = pair[1] }
        }
    }
}

struct AccountDeviceIdentity: Codable, Equatable, Sendable {
    let deviceID: String
    let installID: String
    let profile: [String: String]
    let appDeviceCookie: String

    func credentials(cookie: String) -> AccountCredentials {
        AccountCredentials(cookie: cookie, source: "APP", deviceID: deviceID, installID: installID,
                           device: profile, appDeviceCookie: appDeviceCookie)
    }
}

/// Registration belongs to the installation. Its storage and key outlive individual account sessions.
actor AccountDeviceStore {
    private let file: URL
    private let key: @Sendable (Bool) throws -> SymmetricKey
    private var registration: Task<AccountDeviceIdentity, Error>?

    init(file: URL, key: @escaping @Sendable (Bool) throws -> SymmetricKey) {
        self.file = file
        self.key = key
    }

    func identity(register: @escaping @Sendable () async throws -> AccountDeviceIdentity) async throws -> AccountDeviceIdentity {
        try Task.checkCancellation()
        if let registration { return try await registration.value }
        if let saved = try load() { return saved }

        let encryptionKey = try key(true)
        let task = Task {
            let registered = try await register()
            try save(registered, key: encryptionKey)
            return registered
        }
        registration = task
        defer { registration = nil }
        return try await task.value
    }

    private func load() throws -> AccountDeviceIdentity? {
        let encrypted: Data
        do { encrypted = try Data(contentsOf: file) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        catch { throw HGError.message("账号设备档案无法读取，请稍后重试。") }
        guard encrypted.count <= 64 * 1024 else { throw HGError.message("账号设备档案格式无效。") }
        let encryptionKey = try key(false)
        do {
            let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: encryptionKey)
            return try JSONDecoder().decode(AccountDeviceIdentity.self, from: clear)
        } catch { throw HGError.message("账号设备档案无法读取，请稍后重试。") }
    }

    private func save(_ identity: AccountDeviceIdentity, key encryptionKey: SymmetricKey) throws {
        do {
            let clear = try JSONEncoder().encode(identity)
            guard let encrypted = try AES.GCM.seal(clear, using: encryptionKey).combined else {
                throw HGError.message("账号设备档案无法加密。")
            }
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            #if os(iOS)
            try encrypted.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try encrypted.write(to: file, options: .atomic)
            #endif
        } catch { throw HGError.message("账号设备档案无法保存，请稍后重试。") }
    }
}

enum AccountStorageKey {
    private static func query(service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "encryption-v1"]
    }

    static func key(service: String, create: Bool) throws -> SymmetricKey {
        let query = query(service: service)
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &result)
        if status == errSecSuccess, let bytes = result as? Data, bytes.count == 32 { return SymmetricKey(data: bytes) }
        if create, status == errSecItemNotFound {
            let fresh = SymmetricKey(size: .bits256)
            var add = query
            add[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { return fresh }
        }
        // Ad-hoc signed macOS builds cannot own keychain items (errSecMissingEntitlement).
        // Derive a stable key from this machine so the encrypted vault still works.
        if let machine = machineIdentifier() {
            let seed = SymmetricKey(data: Data("\(machine)|\(service)".utf8))
            return HKDF<SHA256>.deriveKey(inputKeyMaterial: seed,
                                          salt: Data("hongguo-account-key-v1".utf8),
                                          outputByteCount: 32)
        }
        throw HGError.message("账号安全存储暂不可用")
    }

    private static func machineIdentifier() -> String? {
        let ioService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard ioService != 0 else { return nil }
        defer { IOObjectRelease(ioService) }
        let property = IORegistryEntryCreateCFProperty(ioService, "IOPlatformUUID" as CFString,
                                                       kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        guard let value = property, !value.isEmpty else { return nil }
        return value
    }

    static func clear(service: String) throws {
        // Deleting can fail on ad-hoc signed builds; the encrypted blob is removed separately.
        _ = SecItemDelete(query(service: service) as CFDictionary)
    }
}
