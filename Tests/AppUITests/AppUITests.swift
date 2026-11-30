import AppKit
import DesignSystem
import Foundation
import OTPKit
import Testing
@testable import AppUI

@Test func codeGrouping() {
    #expect(CodeFormat.grouped("482913") == "482 913")
    #expect(CodeFormat.grouped("48291305") == "4829 1305")
    #expect(CodeFormat.grouped("4829130") == "482 9130")
    #expect(CodeFormat.grouped("K7XQ2") == "K7XQ2")
}

@Test func timerStates() {
    #expect(TimerState(remaining: 30) == .ok)
    #expect(TimerState(remaining: 11) == .ok)
    #expect(TimerState(remaining: 10) == .warn)
    #expect(TimerState(remaining: 6) == .warn)
    #expect(TimerState(remaining: 5) == .danger)
    #expect(TimerState(remaining: 1) == .danger)
}

@Test func parseAddInput() {
    #expect(AccountInput.parse("   ") == .empty)
    guard case .link(let account) = AccountInput.parse(" otpauth://totp/GitHub:me?secret=JBSWY3DPEHPK3PXP&issuer=GitHub ") else {
        Issue.record("link não reconhecido"); return
    }
    #expect(account.issuer == "GitHub" && account.name == "me")
    #expect(AccountInput.parse("jbsw y3dp ehpk 3pxp") == .secret(Base32.decode("JBSWY3DPEHPK3PXP")!))
    if case .invalid = AccountInput.parse("abc!") {} else { Issue.record("segredo inválido aceito") }
    if case .invalid = AccountInput.parse("AB") {} else { Issue.record("segredo curto demais aceito") }
    if case .invalid(let m) = AccountInput.parse("otpauth://totp/X") { #expect(m.contains("secret")) } else { Issue.record() }
    // Exportação do Google: vai para a importação em lote.
    #expect(AccountInput.parse(" otpauth-migration://offline?data=AA ") == .migration("otpauth-migration://offline?data=AA"))
}

@Test @MainActor func clipboardClearsOnlyIfUnchanged() {
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }
    Clipboard.copy("123456", clearAfter: 0, pasteboard: pb)
    #expect(pb.string(forType: .string) == "123456")
    #expect(pb.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
    let count = pb.changeCount
    // Alguém copiou outra coisa: não limpa.
    pb.clearContents(); pb.setString("outra coisa", forType: .string)
    Clipboard.clearIfUnchanged(count, pasteboard: pb)
    #expect(pb.string(forType: .string) == "outra coisa")
    // Nada mudou desde a nossa cópia: limpa.
    Clipboard.clearIfUnchanged(pb.changeCount, pasteboard: pb)
    #expect(pb.string(forType: .string) == nil)
}

@Test @MainActor func brandGlyphsMatchIssuers() {
    #expect(IssuerCatalog.glyph(for: "GitHub") != nil)
    #expect(IssuerCatalog.glyph(for: "GitHub Enterprise") != nil)
    #expect(IssuerCatalog.glyph(for: "Google Workspace") != nil)
    #expect(IssuerCatalog.glyph(for: "Cliente Sem Marca") == nil)
    #expect(IssuerCatalog.glyph(for: "G") == nil)
}
