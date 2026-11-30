import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

@MainActor
private func fixture() throws -> (Library, empresa: GroupRecord, clientes: GroupRecord) {
    let library = Library(context: ModelContext(try LibraryStore.makeContainer(inMemory: true)), vault: InMemoryVault())
    library.ensureDefaultGroups()
    let empresa = library.groups()[0]
    let clientes = library.addGroup(name: "Clientes", colorName: "orange", iconName: "briefcase")
    var seed: UInt8 = 0
    func add(_ issuer: String, _ name: String, _ group: GroupRecord) throws -> AccountRecord {
        seed += 1
        return try library.add(OTPAccount(issuer: issuer, name: name, secret: Data(repeating: seed, count: 10)), to: group)
    }
    _ = try add("GitHub", "lucas@empresa.com", empresa)
    _ = try add("GitLab", "lucas", clientes)
    _ = try add("Gitea staging", "qa@acme.test", clientes)
    _ = try add("AWS Console", "root", empresa)
    _ = try add("Digital Ocean", "ops", empresa)
    return (library, empresa, clientes)
}

@Test @MainActor func rankingPrefersIssuerPrefix() throws {
    let (library, _, _) = try fixture()
    let titles = LauncherSearch.flattened(LauncherSearch.sections("git", records: library.allAccounts())).map(\.title)
    #expect(Set(titles.prefix(3)) == ["Gitea staging", "GitHub", "GitLab"])
    #expect(!titles.contains("AWS Console"))
    // Palavra do meio do nome, conta, e-mail e grupo.
    #expect(LauncherSearch.flattened(LauncherSearch.sections("ocean", records: library.allAccounts())).map(\.title) == ["Digital Ocean"])
    #expect(LauncherSearch.flattened(LauncherSearch.sections("acme", records: library.allAccounts())).map(\.title) == ["Gitea staging"])
    #expect(LauncherSearch.flattened(LauncherSearch.sections("clientes git", records: library.allAccounts())).count == 2)
    // Subsequência (“ghb” → GitHub).
    #expect(LauncherSearch.flattened(LauncherSearch.sections("ghb", records: library.allAccounts())).map(\.title) == ["GitHub"])
    #expect(LauncherSearch.sections("zzz", records: library.allAccounts()).isEmpty)
}

@Test @MainActor func recentAndFavoritesBoostAndEmptyQuerySections() throws {
    let (library, _, _) = try fixture()
    let all = library.allAccounts()
    let gitlab = all.first { $0.title == "GitLab" }!
    let aws = all.first { $0.title == "AWS Console" }!
    let now = Date()
    gitlab.lastUsedAt = now.addingTimeInterval(-60)
    library.setFavorite(aws, true)
    // GitLab usado há pouco passa na frente do GitHub com o mesmo prefixo.
    #expect(LauncherSearch.flattened(LauncherSearch.sections("git", records: all, now: now)).first?.title == "GitLab")
    let sections = LauncherSearch.sections("", records: all, now: now)
    #expect(sections.map(\.title) == ["RECENTES", "FAVORITOS", "CONTAS"])
    #expect(sections[0].records.map(\.title) == ["GitLab"])
    #expect(sections[1].records.map(\.title) == ["AWS Console"])
    #expect(LauncherSearch.flattened(sections).count == all.count)
}

@Test @MainActor func hiddenGroupsAndArchivedStayOut() throws {
    let (library, _, clientes) = try fixture()
    clientes.showInMenuBar = false
    let github = library.allAccounts().first { $0.title == "GitHub" }!
    library.setArchived(github, true)
    let titles = LauncherSearch.flattened(LauncherSearch.sections("", records: library.allAccounts())).map(\.title)
    #expect(Set(titles) == ["AWS Console", "Digital Ocean"])
}
