import CommonCrypto
import CryptoKit
import Foundation

enum ClientError: LocalizedError {
    case invalidEndpoint, foreignURL, maintenance, invalidSession, invalidResponse
    case http(Int), crypto, corruptMaster

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "Enter the HTTPS origin of your Re-Union-X server."
        case .foreignURL: return "The server advertised a URL outside the configured origin. Check KHUX_SESSION_BASE."
        case .maintenance: return "The server reports maintenance or an expired session. Reconnect to try again."
        case .invalidSession: return "The server returned invalid session credentials."
        case .invalidResponse: return "The response did not match the Re-Union-X protocol."
        case .http(let code): return "The server returned HTTP \(code)."
        case .crypto: return "The server payload could not be encrypted or decrypted."
        case .corruptMaster: return "The stage table did not match its advertised checksum."
        }
    }
}

struct Quest: Codable, Identifiable {
    let stageId: Int
    let useAp: Int
    let score: UInt64
    let playStatus: Int
    let clearMissionIds: [Int]
    var id: Int { stageId }
}

struct Stage: Codable {
    let id: Int
    let stageId: Int
    let stageKind: Int
}

struct Player: Codable {
    let userId: UInt64
    let userName: String
}

struct Snapshot: Codable {
    let endpoint: URL
    let updated: Date
    let player: Player?
    let newcomer: Bool
    let masterRevision: Int
    let resourceVersion: Int
    let nextStageId: Int
    let quests: [Quest]
    let stages: [Stage]
}

private struct Bootstrap: Decodable {
    let url: URL
    let nativeToken: String
}
private struct Session: Decodable {
    let nativeSessionId: String
    let sharedSecurityKey: String
}
private struct Status: Decodable {
    let isMaintenance: Bool
    let isKhuxMaintenance: Bool
    let sessionTO: Bool
    let versionRes: Int

    func validate() throws {
        if isMaintenance || isKhuxMaintenance || sessionTO { throw ClientError.maintenance }
    }
}
private struct Login: Decodable {
    struct Flags: Decodable { let newcomerKhux: Bool }
    let ret: Status
    let systemLogin: Flags
}
private struct Check: Decodable { let ret: Status }
private struct PlayerResponse: Decodable {
    struct UserData: Decodable { let user: Player }
    let ret: Status
    let userData: UserData
}
private struct StoryResponse: Decodable {
    let ret: Status
    let newStageId: Int
    let stories: [Quest]
}
private struct Master: Decodable {
    struct Revision: Decodable { let revision: Int }
    struct Table: Decodable {
        let url: URL
        let key: String
        let md5: String
    }
    let ret: Status
    let master: Revision
    let stage: Table?
}

enum WireCrypto {
    static func aes(_ input: Data, key: String, operation: CCOperation) throws -> Data {
        let key = Data(key.utf8)
        guard key.count == kCCKeySizeAES256 else { throw ClientError.crypto }
        var output = Data(count: input.count + kCCBlockSizeAES128)
        let capacity = output.count
        var written = 0
        let result = output.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
            input.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
                key.withUnsafeBytes { (secret: UnsafeRawBufferPointer) in
                    // CommonCrypto uses a zero IV when nil is supplied in CBC mode.
                    CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                            secret.baseAddress, key.count, nil, source.baseAddress, input.count,
                            target.baseAddress, capacity, &written)
                }
            }
        }
        guard result == kCCSuccess else { throw ClientError.crypto }
        output.count = written
        return output
    }

    static func formValue(_ json: Data, key: String) throws -> String {
        try aes(json, key: key, operation: CCOperation(kCCEncrypt)).base64EncodedString()
    }

    static func md5(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ReunionClient {
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)
    let endpoint: URL
    private let send: Transport

    init(endpoint rawEndpoint: String, transport: Transport? = nil) throws {
        guard var parts = URLComponents(string: rawEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { throw ClientError.invalidEndpoint }
        parts.scheme = "https"
        parts.host = host.lowercased()
        if parts.port == 443 { parts.port = nil }
        parts.path = ""
        guard let url = parts.url else { throw ClientError.invalidEndpoint }
        endpoint = url
        if let transport { send = transport }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            configuration.timeoutIntervalForResource = 60
            configuration.urlCache = nil
            let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
            send = { try await session.data(for: $0) }
        }
    }

    func inspect(deviceID: UUID) async throws -> Snapshot {
        let bootstrap: Bootstrap = try await json(route("/login/token"))
        let sessionBody = try JSONSerialization.data(withJSONObject: [
            "UUID": deviceID.uuidString, "deviceType": 2, "nativeToken": bootstrap.nativeToken
        ])
        let session: Session = try await json(
            withQuery(bootstrap.url, items: [.init(name: "m", value: "0")]), body: sessionBody)
        guard !session.nativeSessionId.isEmpty, session.sharedSecurityKey.utf8.count == 32 else {
            throw ClientError.invalidSession
        }

        // The pinned restoration server logs this body and does not inspect the original binary digest.
        let loginBody = try JSONSerialization.data(withJSONObject: ["appVersion": "4.3.1", "deviceType": 2])
        let login: Login = try await json(route("/system/login"), session: session, body: loginBody)
        try login.ret.validate()
        let coppa: Check = try await json(route("/system/coppa"), session: session)
        try coppa.ret.validate()
        let newcomer = login.systemLogin.newcomerKhux
        var player: Player?
        if !newcomer {
            let gameLogin: Check = try await json(route("/khux/login"), session: session, body: Data("{}".utf8))
            try gameLogin.ret.validate()
            let profile: PlayerResponse = try await json(route("/user"), session: session)
            try profile.ret.validate()
            player = profile.userData.user
        }

        let master: Master = try await json(route("/system/master/20200423"), session: session)
        try master.ret.validate()
        let story: StoryResponse = try await json(route("/stage/160310"), session: session)
        try story.ret.validate()

        var stages: [Stage] = []
        if let table = master.stage {
            let raw = try await data(table.url)
            guard WireCrypto.md5(raw) == table.md5.lowercased(),
                  let encoded = String(data: raw, encoding: .utf8),
                  let encrypted = Data(base64Encoded: encoded) else { throw ClientError.corruptMaster }
            let plain = try WireCrypto.aes(encrypted, key: table.key, operation: CCOperation(kCCDecrypt))
            let visible = Set(story.stories.map(\.stageId))
            stages = try JSONDecoder().decode([Stage].self, from: plain).filter { visible.contains($0.stageId) }
        }
        return Snapshot(endpoint: endpoint, updated: Date(), player: player, newcomer: newcomer,
                        masterRevision: master.master.revision, resourceVersion: login.ret.versionRes,
                        nextStageId: story.newStageId, quests: story.stories, stages: stages)
    }

    private func route(_ path: String) throws -> URL {
        guard var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw ClientError.invalidEndpoint
        }
        parts.path = path
        parts.queryItems = [.init(name: "m", value: "0")]
        guard let url = parts.url else { throw ClientError.invalidEndpoint }
        return url
    }

    private func withQuery(_ url: URL, items: [URLQueryItem]) throws -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw ClientError.foreignURL }
        let names = Set(items.map(\.name))
        parts.queryItems = (parts.queryItems ?? []).filter { !names.contains($0.name) } + items
        guard let result = parts.url else { throw ClientError.foreignURL }
        return result
    }

    private func json<T: Decodable>(_ url: URL, session: Session? = nil, body: Data? = nil) async throws -> T {
        var url = url
        if let session, body == nil {
            url = try withQuery(url, items: [.init(name: "v", value: WireCrypto.formValue(Data("{}".utf8), key: session.sharedSecurityKey))])
            // URLQueryItem leaves + unescaped. The Node form decoder treats it as a space.
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            parts?.percentEncodedQuery = query
            guard let encoded = parts?.url else { throw ClientError.invalidResponse }
            url = encoded
        }
        let payload = try await data(url, session: session, body: body)
        do { return try JSONDecoder().decode(T.self, from: payload) }
        catch { throw ClientError.invalidResponse }
    }

    private func isAllowed(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == endpoint.host?.lowercased()
            && (url.port ?? 443) == (endpoint.port ?? 443) && url.user == nil && url.password == nil
            && url.fragment == nil
    }

    private func data(_ url: URL, session: Session? = nil, body: Data? = nil) async throws -> Data {
        guard isAllowed(url) else { throw ClientError.foreignURL }
        var request = URLRequest(url: url)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let session { request.setValue(session.nativeSessionId, forHTTPHeaderField: "X-HTTP-USER-TOKEN") }
        if let body {
            request.httpMethod = "POST"
            if let session {
                let encoded = try WireCrypto.formValue(body, key: session.sharedSecurityKey)
                let form = encoded.replacingOccurrences(of: "+", with: "%2B")
                    .replacingOccurrences(of: "/", with: "%2F").replacingOccurrences(of: "=", with: "%3D")
                request.httpBody = Data("v=\(form)".utf8)
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            } else {
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        let (bytes, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.http(http.statusCode) }
        return bytes
    }
}
