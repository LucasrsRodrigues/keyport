import AppKit
import CoreGraphics
import LocalAuthentication
import Vault

/// Touch ID / senha do Mac. Injetável para testes.
public protocol Authenticating: Sendable {
    func authenticate(reason: String) async -> Bool
}

public struct SystemAuthenticator: Authenticating {
    public init() {}
    public func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

extension AppSettings {
    public static let lockOnLaunch = "security.lockOnLaunch"
    /// Minutos sem uso até bloquear; 0 = nunca.
    public static let lockAfterMinutes = "security.lockAfterMinutes"
    public static let lockWithScreen = "security.lockWithScreen"
    public static let hideFromCapture = "security.hideFromCapture"

    static var lockAfter: Int { UserDefaults.standard.object(forKey: lockAfterMinutes) as? Int ?? 5 }
}

/// Proteção por grupo e bloqueio do app (Figma 04 [1], 10). A semente continua no Keychain;
/// o que a proteção controla é mostrar e copiar o código.
extension AppServices {
    /// Quanto tempo o código fica visível depois de um Touch ID em grupo “a cada cópia”.
    static let revealDuration: TimeInterval = 30

    public func protection(of record: AccountRecord) -> GroupProtection {
        GroupProtection(rawValue: record.group?.protection ?? "") ?? .none
    }

    /// O código pode aparecer agora?
    public func isCodeVisible(_ record: AccountRecord, at date: Date = .now) -> Bool {
        guard !isLocked else { return false }
        switch protection(of: record) {
        case .none: return true
        case .oncePerSession: return record.group.map { authorizedGroups.contains($0.id) } ?? true
        case .everyCopy: return (revealedUntil[record.id] ?? .distantPast) > date
        }
    }

    /// Pede Touch ID conforme a proteção do grupo. “A cada cópia” sempre pede.
    public func authorize(_ record: AccountRecord, reason: String) async -> Bool {
        if isLocked, !(await unlock()) { return false }
        switch protection(of: record) {
        case .none:
            return true
        case .oncePerSession:
            guard let id = record.group?.id else { return true }
            if authorizedGroups.contains(id) { return true }
            guard await authenticator.authenticate(reason: reason) else { return false }
            authorizedGroups.insert(id)
            return true
        case .everyCopy:
            guard await authenticator.authenticate(reason: reason) else { return false }
            revealedUntil[record.id] = Date().addingTimeInterval(Self.revealDuration)
            return true
        }
    }

    func needsAuthorization(_ record: AccountRecord) -> Bool {
        if isLocked { return true }
        switch protection(of: record) {
        case .none: return false
        case .oncePerSession: return !(record.group.map { authorizedGroups.contains($0.id) } ?? true)
        case .everyCopy: return true
        }
    }

    // MARK: Bloqueio

    public func lock() {
        isLocked = true
        authorizedGroups.removeAll()
        revealedUntil.removeAll()
        library.forgetSecrets()
        toast = nil
    }

    /// Desbloqueia com Touch ID ou a senha do Mac. Evita dois pedidos ao mesmo tempo.
    @discardableResult
    public func unlock() async -> Bool {
        guard isLocked else { return true }
        guard !unlocking else { return false }
        unlocking = true
        defer { unlocking = false }
        if await authenticator.authenticate(reason: "desbloquear o Keyport") {
            isLocked = false
            lockedAt = nil
            return true
        }
        return false
    }

    /// Bloqueio ao abrir, junto com a tela do Mac e por inatividade (Figma 10 [1]).
    public func startSecurityMonitors() {
        if AppSettings.flag(AppSettings.lockOnLaunch), !library.allAccounts().isEmpty { lock() }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AppSettings.flag(AppSettings.lockWithScreen), !self.isLocked else { return }
                self.lock()
                self.lockedAt = .now
            }
        }
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIdle() }
        }
    }

    func checkIdle() {
        let minutes = AppSettings.lockAfter
        guard minutes > 0, !isLocked, !library.allAccounts().isEmpty else { return }
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        if idle >= TimeInterval(minutes * 60) {
            lock()
            lockedAt = .now
        }
    }
}
