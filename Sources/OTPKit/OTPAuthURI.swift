import Foundation

public enum OTPAuthURIError: Error, Equatable {
    case notOTPAuth
    case unsupportedType(String)
    case missingSecret
    case invalidSecret
    case invalidParameter(String)
}

/// Formato `otpauth://TYPE/LABEL?PARAMETERS` (Key Uri Format, Google Authenticator wiki).
extension OTPAccount {
    public init(uri: String) throws {
        guard let components = URLComponents(string: uri.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "otpauth" else { throw OTPAuthURIError.notOTPAuth }
        let type = (components.host ?? "").lowercased()
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            query[item.name.lowercased()] = item.value ?? ""
        }

        guard let secretText = query["secret"], !secretText.isEmpty else { throw OTPAuthURIError.missingSecret }
        guard let secret = Base32.decode(secretText), !secret.isEmpty else { throw OTPAuthURIError.invalidSecret }

        // Rótulo "Emissor:conta" (o ":" pode vir codificado como %3A).
        var label = components.path
        if label.hasPrefix("/") { label.removeFirst() }
        var labelIssuer: String?
        var name = label
        if let colon = label.firstIndex(of: ":") {
            labelIssuer = String(label[..<colon]).trimmingCharacters(in: .whitespaces)
            name = String(label[label.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        let issuer = query["issuer"].flatMap { $0.isEmpty ? nil : $0 } ?? labelIssuer

        var algorithm = OTPAlgorithm.sha1
        if let raw = query["algorithm"] {
            guard let parsed = OTPAlgorithm(rawValue: raw.uppercased()) else { throw OTPAuthURIError.invalidParameter("algorithm") }
            algorithm = parsed
        }
        var digits = 6
        if let raw = query["digits"] {
            guard let parsed = Int(raw), (5...10).contains(parsed) else { throw OTPAuthURIError.invalidParameter("digits") }
            digits = parsed
        }

        // Steam Guard: tipo “steam”, encoder=steam ou (como exportam alguns apps) emissor Steam com 5 dígitos.
        let isSteam = type == "steam" || query["encoder"]?.lowercased() == "steam"
            || (issuer?.lowercased() == "steam" && query["digits"] == "5")
        let kind: OTPKind
        switch type {
        case _ where isSteam:
            kind = .steam
        case "totp":
            var period = 30
            if let raw = query["period"] {
                guard let parsed = Int(raw), parsed > 0 else { throw OTPAuthURIError.invalidParameter("period") }
                period = parsed
            }
            kind = .totp(period: period)
        case "hotp":
            guard let raw = query["counter"], let counter = UInt64(raw) else { throw OTPAuthURIError.invalidParameter("counter") }
            kind = .hotp(counter: counter)
        default:
            throw OTPAuthURIError.unsupportedType(type)
        }

        self.init(issuer: issuer, name: name, secret: secret, algorithm: algorithm, digits: digits, kind: kind)
    }

    /// URI para exportar ou mostrar como QR. Inclui só o segredo e os parâmetros.
    public var uri: String {
        var components = URLComponents()
        components.scheme = "otpauth"
        let label = issuer.map { "\($0):\(name)" } ?? name
        components.path = "/" + label
        var items = [URLQueryItem(name: "secret", value: Base32.encode(secret))]
        if let issuer { items.append(URLQueryItem(name: "issuer", value: issuer)) }
        switch kind {
        case .totp(let period):
            components.host = "totp"
            items.append(URLQueryItem(name: "algorithm", value: algorithm.rawValue))
            items.append(URLQueryItem(name: "digits", value: String(digits)))
            items.append(URLQueryItem(name: "period", value: String(period)))
        case .hotp(let counter):
            components.host = "hotp"
            items.append(URLQueryItem(name: "algorithm", value: algorithm.rawValue))
            items.append(URLQueryItem(name: "digits", value: String(digits)))
            items.append(URLQueryItem(name: "counter", value: String(counter)))
        case .steam:
            components.host = "totp"
            items.append(URLQueryItem(name: "encoder", value: "steam"))
        }
        components.queryItems = items
        return components.string ?? ""
    }
}
