import Foundation
import Testing
@testable import Deadwax

@Suite(.serialized) struct TransferTests {
    @Test func readsRequests() throws {
        let h = try #require(HTTPHead(Data("POST /song?name=a%20b.mp3 HTTP/1.1\r\nContent-Length: 12\r\nX-Code: 1234".utf8)))
        #expect(h.path == "/song"); #expect(h.query["name"] == "a b.mp3"); #expect(h.length == 12); #expect(h.headers["x-code"] == "1234")
        #expect(HTTPHead(Data("hello".utf8)) == nil)
    }
    @Test func namesStayInsideTheFolder() {
        #expect(HTTPHead.safeName("../../etc/a.mp3") == "a.mp3"); #expect(HTTPHead.safeName("..\\b.mp3") == "b.mp3")
        #expect(HTTPHead.safeName(".hidden.mp3") == nil); #expect(HTTPHead.safeName("a/") == nil)
    }

    @Test func wholeConversation() async throws {
        let server = TransferServer(code: "0427", page: Data("<h1>hi</h1>".utf8)) { name, _ in name == "old.mp3" }
        server.start()
        defer { server.stop() }
        var events = server.events.makeAsyncIterator()
        guard case .ready(let port)? = await events.next() else { Issue.record("not ready"); return }
        func call(_ method: String, _ path: String, _ code: String?, _ body: Data? = nil) async throws -> (Int, Data) {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!); r.httpMethod = method; r.timeoutInterval = 10
            r.setValue(code, forHTTPHeaderField: "X-Code")
            let (d, a) = try await URLSession.shared.upload(for: r, from: body ?? Data())
            return ((a as! HTTPURLResponse).statusCode, d)
        }
        let song = Data((0..<900_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        #expect(try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/")!).0 == Data("<h1>hi</h1>".utf8))
        #expect(try await call("POST", "/hello", "9999").0 == 401)
        #expect(try await call("POST", "/hello", "0427").0 == 200)
        #expect(try await call("POST", "/song?name=a.mp3", nil, song).0 == 401)
        #expect(try await call("POST", "/song?name=a.txt", "0427", song).0 == 415)
        #expect(try await call("POST", "/song?name=old.mp3", "0427", song).0 == 409)
        #expect(try await call("POST", "/song?name=a%20%26%20b.mp3", "0427", song).0 == 200)
        while let e = await events.next() {
            if case .arrived(_, let name, let bytes, let file) = e {
                #expect(name == "a & b.mp3"); #expect(bytes == song.count); #expect(try Data(contentsOf: file) == song)
                try FileManager.default.removeItem(at: file); break
            }
        }
        // Guessing ends with a new code.
        for i in 0..<10 { _ = try await call("POST", "/hello", "x\(i)") }
        #expect(try await call("POST", "/hello", "0427").0 == 401)
    }
}
