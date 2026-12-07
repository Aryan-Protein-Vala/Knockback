import CryptoKit
import Foundation

struct RelayInvite: Codable {
    let version: Int
    let id: UUID
    let relay: URL
    let secret: Data

    init(relay: URL, id: UUID = UUID(), secret: Data? = nil) {
        version = 1
        self.id = id
        self.relay = relay
        self.secret = secret ?? SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    func code() throws -> String {
        "kb1." + (try JSONEncoder().encode(self)).base64EncodedString()
    }

    static func parse(_ text: String) throws -> RelayInvite {
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count <= 2_048, code.hasPrefix("kb1."),
              let data = Data(base64Encoded: String(code.dropFirst(4))),
              let invite = try? JSONDecoder().decode(Self.self, from: data),
              invite.version == 1, invite.secret.count == 32,
              (try? PartnerRelay.endpoint(invite.relay.absoluteString)) != nil else {
            throw FriendlyError.message("This Knockback invite is incomplete or invalid.")
        }
        return invite
    }
}

struct SealedKnock: Codable {
    let id: UUID
    let sealed: String
}

private struct KnockPayload: Codable {
    let date: Date
    let rhythm: Rhythm
}

private struct Mailbox {
    let address: String
    let key: SymmetricKey

    init(contact: Contact, incoming: Bool) {
        let direction = (contact.inviting != incoming) ? "a-to-b" : "b-to-a"
        let secret = SymmetricKey(data: contact.secret)
        let salt = Data(contact.id.uuidString.lowercased().utf8)
        let route = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
                                           info: Data("knockback/v1/address/\(direction)".utf8), outputByteCount: 32)
        address = route.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt,
                                     info: Data("knockback/v1/encryption/\(direction)".utf8), outputByteCount: 32)
    }

    func associatedData(_ id: UUID) -> Data {
        Data("knockback/v1/\(address)/\(id.uuidString.lowercased())".utf8)
    }
}

final class PartnerRelay: NSObject, URLSessionTaskDelegate {
    private var session: URLSession!

    override init() {
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 12
        config.urlCache = nil
        config.httpCookieStorage = nil
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    static func endpoint(_ value: String) throws -> URL {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 400, let parts = URLComponents(string: text),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, let url = parts.url else {
            throw FriendlyError.message("Enter the relay’s HTTPS address.")
        }
        let loopback = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        guard parts.scheme?.lowercased() == "https" || (loopback && parts.scheme?.lowercased() == "http") else {
            throw FriendlyError.message("Remote relays need HTTPS. HTTP is available for a relay on this Mac.")
        }
        return url
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func check(_ endpoint: URL) async throws {
        let response = try await request("GET", endpoint.appendingPathComponent("healthz"))
        guard String(data: response, encoding: .utf8) == "knockback-relay/1\n" else {
            throw FriendlyError.message("This address did not answer as a Knockback relay.")
        }
    }

    func send(_ rhythm: Rhythm, to contact: Contact, id: UUID, date: Date) async throws {
        let mailbox = Mailbox(contact: contact, incoming: false)
        let payload = try JSONEncoder().encode(KnockPayload(date: date, rhythm: rhythm))
        let box = try AES.GCM.seal(payload, using: mailbox.key, authenticating: mailbox.associatedData(id))
        guard let combined = box.combined else { throw FriendlyError.message("Could not encrypt this knock.") }
        let url = address(contact, mailbox).appendingPathComponent(id.uuidString.lowercased())
        _ = try await request("PUT", url, body: combined)
    }

    func receive(for contact: Contact) async throws -> [SealedKnock] {
        let mailbox = Mailbox(contact: contact, incoming: true)
        let data = try await request("GET", address(contact, mailbox))
        return try JSONDecoder().decode([SealedKnock].self, from: data)
    }

    func open(_ envelope: SealedKnock, from contact: Contact) -> KnockEntry? {
        let mailbox = Mailbox(contact: contact, incoming: true)
        guard envelope.sealed.utf8.count <= 4_096,
              let combined = Data(base64Encoded: envelope.sealed),
              let box = try? AES.GCM.SealedBox(combined: combined),
              let data = try? AES.GCM.open(box, using: mailbox.key, authenticating: mailbox.associatedData(envelope.id)),
              let payload = try? JSONDecoder().decode(KnockPayload.self, from: data),
              payload.date > Date().addingTimeInterval(-8 * 86_400),
              payload.date < Date().addingTimeInterval(600) else { return nil }
        return KnockEntry(id: envelope.id, contactID: contact.id, rhythm: payload.rhythm,
                          date: payload.date, incoming: true)
    }

    func acknowledge(_ envelope: SealedKnock, from contact: Contact) async throws {
        let mailbox = Mailbox(contact: contact, incoming: true)
        _ = try await request("DELETE", address(contact, mailbox).appendingPathComponent(envelope.id.uuidString.lowercased()))
    }

    private func address(_ contact: Contact, _ box: Mailbox) -> URL {
        contact.relay.appendingPathComponent("v1").appendingPathComponent("boxes").appendingPathComponent(box.address)
    }

    private func request(_ method: String, _ url: URL, body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type") }
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode
            let reason = switch code {
            case 429: "The relay is busy. Try again in a moment."
            case 507: "This relay or mailbox is full. Try again after the recipient opens Knockback."
            default: "The knock relay returned an unexpected response\(code.map { " (\($0))" } ?? "")."
            }
            throw FriendlyError.message(reason)
        }
        guard response.expectedContentLength <= 150_000 else {
            throw FriendlyError.message("The relay response was too large.")
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 150_000 else { throw FriendlyError.message("The relay response was too large.") }
            data.append(byte)
        }
        return data
    }
}
