import CommonCrypto
import Foundation

private enum Failure: Error {
    case check(String)
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw Failure.check(message) }
}

private final class ServerFixture {
    let key: String
    let emptyForm: String
    let stage: String
    var responses: [String: Any]
    var paths: [String] = []

    init() throws {
        let file = URL(fileURLWithPath: "ios/Tests/protocol-fixture.json")
        let document = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        key = document["key"] as! String
        emptyForm = document["emptyForm"] as! String
        stage = document["stage"] as! String
        responses = document["responses"] as! [String: Any]
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        let path = url.path
        paths.append(path)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        let token = request.value(forHTTPHeaderField: "X-HTTP-USER-TOKEN")
        if path == "/master/stage" {
            try check(token == nil, "master file download must omit session token")
        } else {
            try check(items.first(where: { $0.name == "m" })?.value == "0", "missing m=0")
        }
        switch path {
        case "/login/token":
            try check(request.httpMethod == "GET" && token == nil, "incorrect bootstrap request")
        case "/session":
            try check(request.httpMethod == "POST" && token == nil, "incorrect session request")
            let requestJSON = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            try check(requestJSON["nativeToken"] as? String == "synthetic-token", "native token missing")
            try check(requestJSON["deviceType"] as? Int == 2, "deviceType is not numeric")
            try check(requestJSON["UUID"] as? String == "00000000-0000-0000-0000-000000000001", "incorrect device identity")
        case "/system/login", "/khux/login":
            try check(request.httpMethod == "POST" && token == "synthetic-session", "incorrect encrypted POST")
            let form = String(decoding: request.httpBody!, as: UTF8.self)
            try check(form.hasPrefix("v="), "encrypted form field missing")
            let value = String(form.dropFirst(2)).removingPercentEncoding!
            let data = try WireCrypto.aes(Data(base64Encoded: value)!, key: key, operation: CCOperation(kCCDecrypt))
            if path == "/system/login" {
                let requestJSON = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                try check(requestJSON["appVersion"] as? String == "4.3.1", "incorrect wire profile")
            } else {
                try check(value == emptyForm, "incorrect empty encrypted form")
            }
        case "/master/stage":
            break
        default:
            try check(request.httpMethod == "GET" && token == "synthetic-session", "incorrect encrypted GET")
            try check(items.first(where: { $0.name == "v" })?.value == emptyForm, "incorrect GET ciphertext")
        }
        let body: Data
        if path == "/master/stage" { body = Data(stage.utf8) }
        else if let response = responses[path] { body = try JSONSerialization.data(withJSONObject: response) }
        else { throw Failure.check("unexpected request \(path)") }
        return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func inspect() async throws -> Snapshot {
        let client = try ReunionClient(endpoint: "https://fixture.example/", transport: send)
        return try await client.inspect(deviceID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    }
}

@main
struct ProtocolTests {
    static func main() async throws {
        let server = try ServerFixture()
        let snapshot = try await server.inspect()
        try check(server.paths == ["/login/token", "/session", "/system/login", "/system/coppa",
                                   "/khux/login", "/user", "/system/master/20200423",
                                   "/stage/160310", "/master/stage"], "incorrect action order")
        try check(snapshot.player?.userName == "Fixture", "player decoding failed")
        try check(snapshot.masterRevision == 7 && snapshot.resourceVersion == 5, "revision decoding failed")
        try check(snapshot.quests.first?.stageId == 987001 && snapshot.stages.count == 1, "quest/master decoding failed")
        let restored = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(snapshot))
        try check(restored.quests.first?.score == 1234, "snapshot round trip failed")

        let newcomer = try ServerFixture()
        var login = newcomer.responses["/system/login"] as! [String: Any]
        login["systemLogin"] = ["newcomerKhux": true]
        newcomer.responses["/system/login"] = login
        let fresh = try await newcomer.inspect()
        try check(fresh.newcomer && fresh.player == nil && !newcomer.paths.contains("/khux/login"), "newcomer login mutated server")

        let foreign = try ServerFixture()
        foreign.responses["/login/token"] = ["url": "https://other.example/session", "nativeToken": "synthetic"]
        do {
            _ = try await foreign.inspect()
            throw Failure.check("foreign origin was accepted")
        } catch ClientError.foreignURL {
            try check(foreign.paths == ["/login/token"], "sent to foreign origin")
        }

        let corrupt = try ServerFixture()
        var master = corrupt.responses["/system/master/20200423"] as! [String: Any]
        var table = master["stage"] as! [String: Any]
        table["md5"] = String(repeating: "0", count: 32)
        master["stage"] = table
        corrupt.responses["/system/master/20200423"] = master
        do {
            _ = try await corrupt.inspect()
            throw Failure.check("corrupted stage table was accepted")
        } catch ClientError.corruptMaster {}

        print("Protocol fixtures passed: session, player, newcomer, quest/master, origin and checksum.")
    }
}
