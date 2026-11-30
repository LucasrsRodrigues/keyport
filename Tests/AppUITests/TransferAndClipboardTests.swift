import AppKit
import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

private let link = "otpauth://totp/Acme:qa@acme.test?secret=JBSWY3DPEHPK3PXP&issuer=Acme"

@Test func clipboardOfferOnlyForNewMFALinks() {
    let offer = ClipboardOffer.evaluate([link]) { _ in false }
    #expect(offer?.payloads == [link] && offer?.summary == "Acme · qa@acme.test" && offer?.isMigration == false)
    #expect(ClipboardOffer.evaluate([link]) { _ in true } == nil)
    #expect(ClipboardOffer.evaluate(["https://example.com", "hello"]) { _ in false } == nil)
    let migration = ClipboardOffer.evaluate(["otpauth-migration://offline?data=abc"]) { _ in false }
    #expect(migration?.isMigration == true)
}

@Test func qrImageRoundTrips() throws {
    let image = try #require(QRCodeImage.make(link))
    let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    #expect(QRScanner.scan(cg) == [link])
}

@Test @MainActor func transferQRNeedsTouchID() async throws {
    let auth = FakeAuthenticator()
    let services = AppServices(container: try LibraryStore.makeContainer(inMemory: true), vault: InMemoryVault(), authenticator: auth)
    services.library.ensureDefaultGroups()
    let record = try services.library.add(try OTPAccount(uri: link), to: services.library.groups()[0])
    auth.answer = false
    await services.showTransferQR(record)
    #expect(services.transferQR == nil)
    auth.answer = true
    await services.showTransferQR(record)
    let uri = try #require(services.transferQR?.uri)
    #expect(try OTPAccount(uri: uri).secret == Base32.decode("JBSWY3DPEHPK3PXP"))
}

@Test func steamDetectedFromIssuerWithFiveDigits() throws {
    let steam = try OTPAccount(uri: "otpauth://totp/Steam:lucas?secret=JBSWY3DPEHPK3PXP&issuer=Steam&digits=5")
    #expect(steam.kind == .steam)
    let normal = try OTPAccount(uri: "otpauth://totp/Steam:lucas?secret=JBSWY3DPEHPK3PXP&issuer=Steam")
    #expect(normal.kind == .totp(period: 30))
}
