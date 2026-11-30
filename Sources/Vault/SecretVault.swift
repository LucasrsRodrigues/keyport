import Foundation
import LocalAuthentication
import Security

/// Onde ficam os segredos (semente do MFA, senhas, códigos de recuperação).
/// O banco guarda só a referência (`ref`). Mesmo desenho do Shellport.
public protocol SecretVault: Sendable {
    func store(_ secret: Data, label: String, requireUserPresence: Bool) throws -> String
    func update(_ secret: Data, ref: String) throws
    /// Lê o segredo; pede Touch ID (ou senha do Mac) se o item exigir presença do usuário.
    func read(ref: String, reason: String) throws -> Data
    /// Lê sem pedir presença. Só para quem já autenticou o usuário (exportar backup) ou para o
    /// backup automático configurado por ele.
    func readSkippingPresence(ref: String) throws -> Data
    func delete(ref: String) throws
}

public enum VaultError: Error, Equatable, CustomStringConvertible {
    case notFound
    case authenticationFailed
    case keychain(OSStatus)

    public var description: String {
        switch self {
        case .notFound: "segredo não encontrado no Keychain"
        case .authenticationFailed: "autenticação cancelada ou recusada"
        case .keychain(let s): "Keychain: \(SecCopyErrorMessageString(s, nil) as String? ?? "erro \(s)")"
        }
    }
}

/// Cofre no Keychain do macOS (um item genérico por segredo).
///
/// Sem assinatura de uma equipe da Apple não dá para usar o keychain de proteção de dados com
/// ACL biométrica. A presença do usuário é exigida pelo app via `LAContext` antes de ler (ONDAS.md).
public final class KeychainVault: SecretVault, @unchecked Sendable {
    public static let defaultService = "app.keyport.secrets"
    public let service: String
    private let authenticate: @Sendable (String) -> Bool

    public init(service: String = KeychainVault.defaultService,
                authenticate: @escaping @Sendable (String) -> Bool = KeychainVault.deviceOwnerAuthentication) {
        self.service = service
        self.authenticate = authenticate
    }

    public func store(_ secret: Data, label: String, requireUserPresence: Bool) throws -> String {
        let ref = UUID().uuidString
        var query = baseQuery(ref)
        query[kSecValueData as String] = secret
        query[kSecAttrLabel as String] = "Keyport: \(label)"
        query[kSecAttrComment as String] = requireUserPresence ? "presence" : ""
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        return ref
    }

    public func update(_ secret: Data, ref: String) throws {
        let status = SecItemUpdate(baseQuery(ref) as CFDictionary, [kSecValueData as String: secret] as CFDictionary)
        if status == errSecItemNotFound { throw VaultError.notFound }
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }

    public func read(ref: String, reason: String) throws -> Data {
        var attrs = baseQuery(ref)
        attrs[kSecReturnAttributes as String] = true
        var item: CFTypeRef?
        var status = SecItemCopyMatching(attrs as CFDictionary, &item)
        if status == errSecItemNotFound { throw VaultError.notFound }
        guard status == errSecSuccess, let dict = item as? [String: Any] else { throw VaultError.keychain(status) }
        if (dict[kSecAttrComment as String] as? String) == "presence", !authenticate(reason) {
            throw VaultError.authenticationFailed
        }
        var query = baseQuery(ref)
        query[kSecReturnData as String] = true
        item = nil
        status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { throw VaultError.keychain(status) }
        return data
    }

    public func readSkippingPresence(ref: String) throws -> Data {
        var query = baseQuery(ref)
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { throw VaultError.notFound }
        guard status == errSecSuccess, let data = item as? Data else { throw VaultError.keychain(status) }
        return data
    }

    public func delete(ref: String) throws {
        let status = SecItemDelete(baseQuery(ref) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.keychain(status) }
    }

    private func baseQuery(_ ref: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ref,
        ]
    }

    /// Touch ID, Apple Watch ou senha do Mac (o que o sistema oferecer).
    public static let deviceOwnerAuthentication: @Sendable (String) -> Bool = { reason in
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var ok = false
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            ok = success
            done.signal()
        }
        done.wait()
        return ok
    }
}

/// Cofre em memória, para testes, previews e snapshots.
public final class InMemoryVault: SecretVault, @unchecked Sendable {
    private var items: [String: (Data, Bool)] = [:]
    private let lock = NSLock()
    public var allowPresence = true

    public init() {}

    public var count: Int { lock.withLock { items.count } }

    public func store(_ secret: Data, label: String, requireUserPresence: Bool) throws -> String {
        let ref = UUID().uuidString
        lock.withLock { items[ref] = (secret, requireUserPresence) }
        return ref
    }

    public func update(_ secret: Data, ref: String) throws {
        try lock.withLock {
            guard let old = items[ref] else { throw VaultError.notFound }
            items[ref] = (secret, old.1)
        }
    }

    public func read(ref: String, reason: String) throws -> Data {
        try lock.withLock {
            guard let (data, presence) = items[ref] else { throw VaultError.notFound }
            if presence && !allowPresence { throw VaultError.authenticationFailed }
            return data
        }
    }

    public func readSkippingPresence(ref: String) throws -> Data {
        try lock.withLock {
            guard let (data, _) = items[ref] else { throw VaultError.notFound }
            return data
        }
    }

    public func delete(ref: String) throws {
        lock.withLock { _ = items.removeValue(forKey: ref) }
    }
}
