import Foundation
import Network

/// A very small web server. It shows one page and takes one song per request.
/// Nothing is accepted without the code on the phone's screen.
nonisolated final class TransferServer: @unchecked Sendable {
    enum Event: Sendable {
        case ready(port: UInt16)
        case failed(String)
        case newCode(String)
        case expecting(Int)
        case began(id: UUID, name: String, bytes: Int)
        case progress(id: UUID, Double)
        case arrived(id: UUID, name: String, bytes: Int, file: URL)
        case dropped(id: UUID)
        case refused(name: String, why: String)
    }

    let events: AsyncStream<Event>
    private let send: AsyncStream<Event>.Continuation
    /// All state below belongs to this queue.
    private let line = DispatchQueue(label: "deadwax.transfer")
    private var listener: NWListener?
    private var guests: [ObjectIdentifier: Guest] = [:]
    private var code: String
    private var wrong = 0
    private var stopped = false
    /// The port that worked, kept so the address stays the same after a nap.
    private var goodPort: UInt16?
    private let page: Data
    private let isHere: @Sendable (String, Int) async -> Bool

    init(code: String, page: Data, isHere: @escaping @Sendable (String, Int) async -> Bool) {
        self.code = code
        self.page = page
        self.isHere = isHere
        (events, send) = AsyncStream.makeStream()
    }

    static func randomCode() -> String { String(format: "%04d", Int.random(in: 0...9999)) }

    func start() { line.async { self.listen(on: 8080) } }

    func stop() {
        line.async {
            self.stopped = true
            self.listener?.cancel()
            self.listener = nil
            for g in self.guests.values { g.close() }
            self.guests = [:]
        }
    }

    private func listen(on port: UInt16) {
        guard listener == nil, !stopped else { return }
        guard port < 8090 else { send.yield(.failed("No free address on this Wi-Fi. Close Deadwax and open it again.")); return }
        let settings = NWParameters.tcp
        settings.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: settings, on: NWEndpoint.Port(rawValue: port)!) else { return listen(on: port + 1) }
        listener = l
        l.newConnectionHandler = { [weak self] c in self?.welcome(c) }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self, let l, l === self.listener else { return }
            switch state {
            case .ready:
                goodPort = port
                send.yield(.ready(port: port))
            case .failed:
                l.cancel()
                listener = nil
                if goodPort == port {
                    // iOS took the socket away while the app slept. Come back at the same address.
                    line.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listen(on: port) }
                } else {
                    listen(on: port + 1)
                }
            default: break
            }
        }
        l.start(queue: line)
    }

    private func welcome(_ c: NWConnection) {
        guard guests.count < 24 else { c.cancel(); return }
        let g = Guest(c, server: self)
        guests[ObjectIdentifier(g)] = g
        g.start(on: line)
    }

    private func leave(_ g: Guest) { guests[ObjectIdentifier(g)] = nil }

    /// Ten wrong guesses change the code.
    private func check(_ guess: String?) -> Bool {
        if guess == code { wrong = 0; return true }
        if guess?.isEmpty == false {
            wrong += 1
            if wrong >= 10 {
                wrong = 0
                code = Self.randomCode()
                send.yield(.newCode(code))
            }
        }
        return false
    }

    // MARK: One browser connection

    private final class Guest: @unchecked Sendable {
        private let c: NWConnection
        private let server: TransferServer
        private var buffer = Data()
        private var upload: Upload?
        private var line: DispatchQueue { server.line }
        private var closed = false
        private var lastHeard = Date()

        private struct Upload {
            var id = UUID()
            var name: String
            var size: Int
            var got = 0
            var url: URL
            var handle: FileHandle
            var shown = 0.0
        }

        init(_ c: NWConnection, server: TransferServer) { self.c = c; self.server = server }

        func start(on q: DispatchQueue) {
            c.stateUpdateHandler = { [weak self] s in
                switch s {
                case .failed, .cancelled: self?.close()
                default: break
                }
            }
            c.start(queue: q)
            readHead()
            watchSilence()
        }

        /// A browser that goes quiet for a minute is let go.
        private func watchSilence() {
            line.asyncAfter(deadline: .now() + 20) { [weak self] in
                guard let self, !closed else { return }
                if Date().timeIntervalSince(lastHeard) > 60 { close() } else { watchSilence() }
            }
        }

        func close() {
            guard !closed else { return }
            closed = true
            if let u = upload {
                try? u.handle.close()
                try? FileManager.default.removeItem(at: u.url)
                server.send.yield(.dropped(id: u.id))
                upload = nil
            }
            c.cancel()
            server.leave(self)
        }

        private func readHead() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, end, error in
                guard let self, !closed else { return }
                if let data { buffer.append(data); lastHeard = Date() }
                if let r = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    guard let head = HTTPHead(buffer[..<r.lowerBound]) else { return answer(400, "Bad request") }
                    let rest = Data(buffer[r.upperBound...])
                    buffer = Data()
                    return route(head, rest)
                }
                if end || error != nil || buffer.count > 32_768 { return close() }
                readHead()
            }
        }

        private func route(_ head: HTTPHead, _ rest: Data) {
            switch (head.method, head.path) {
            case ("GET", "/"):
                answer(200, server.page, type: "text/html; charset=utf-8")
            case ("POST", "/hello"):
                server.check(head.headers["x-code"]) ? answer(200, "ok") : answer(401, "Wrong code")
            case ("POST", "/batch"):
                guard server.check(head.headers["x-code"]) else { return answer(401, "Wrong code") }
                if let n = head.query["count"].flatMap({ Int($0) }), (1...100_000).contains(n) { server.send.yield(.expecting(n)) }
                answer(200, "ok")
            case ("POST", "/song"):
                guard server.check(head.headers["x-code"]) else { return answer(401, "Wrong code") }
                take(head, rest)
            default:
                answer(404, "Not found")
            }
        }

        private func take(_ head: HTTPHead, _ rest: Data) {
            guard let name = HTTPHead.safeName(head.query["name"] ?? "") else { return answer(400, "That file has no usable name") }
            guard let size = head.length, size > 0 else { return refuse(411, name, "Empty file") }
            guard Shelf.kinds.contains((name as NSString).pathExtension.lowercased()) else {
                return refuse(415, name, "Not a kind of audio this iPhone plays")
            }
            let free = (try? Shelf.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
            guard Int64(size) + 100_000_000 < free else { return refuse(507, name, "This iPhone is out of space") }

            Task { [weak self] in
                guard let self else { return }
                let here = await server.isHere(name, size)
                line.async {
                    guard !self.closed else { return }
                    here ? self.refuse(409, name, "Already on this iPhone") : self.open(head, name, size, rest)
                }
            }
        }

        private func open(_ head: HTTPHead, _ name: String, _ size: Int, _ rest: Data) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("arriving-" + UUID().uuidString)
            guard FileManager.default.createFile(atPath: url.path, contents: nil), let handle = try? FileHandle(forWritingTo: url) else {
                return refuse(500, name, "Could not save the file")
            }
            let u = Upload(name: name, size: size, url: url, handle: handle)
            upload = u
            server.send.yield(.began(id: u.id, name: name, bytes: size))
            if head.headers["expect"]?.lowercased() == "100-continue" {
                c.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
            }
            store(rest)
        }

        private func store(_ data: Data) {
            guard var u = upload else { return }
            let part = data.prefix(u.size - u.got)
            do { if !part.isEmpty { try u.handle.write(contentsOf: part) } } catch {
                return answer(507, "Could not save the file")
            }
            u.got += part.count
            let done = Double(u.got) / Double(u.size)
            if done - u.shown >= 0.02 { u.shown = done; server.send.yield(.progress(id: u.id, done)) }
            upload = u
            guard u.got >= u.size else { return readBody() }
            try? u.handle.close()
            upload = nil
            server.send.yield(.arrived(id: u.id, name: u.name, bytes: u.size, file: u.url))
            answer(200, "ok")
        }

        private func readBody() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, end, error in
                guard let self, !closed else { return }
                lastHeard = Date()
                if let data, !data.isEmpty { return store(data) }
                if end || error != nil { return close() }
                readBody()
            }
        }

        private func refuse(_ status: Int, _ name: String, _ why: String) {
            server.send.yield(.refused(name: name, why: why))
            answer(status, why)
        }

        private func answer(_ status: Int, _ text: String) { answer(status, Data(text.utf8), type: "text/plain; charset=utf-8") }

        private func answer(_ status: Int, _ body: Data, type: String) {
            let head = """
            HTTP/1.1 \(status) \(status == 200 ? "OK" : "Refused")\r
            Content-Type: \(type)\r
            Content-Length: \(body.count)\r
            Cache-Control: no-store\r
            X-Content-Type-Options: nosniff\r
            X-Frame-Options: DENY\r
            Connection: close\r
            \r

            """
            c.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                // Read what the browser is still sending for a moment, so it gets to see the answer.
                guard let self else { return }
                drain(until: Date().addingTimeInterval(2))
            })
        }

        private func drain(until end: Date) {
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] _, _, done, error in
                guard let self, !closed else { return }
                if done || error != nil || Date() > end { return close() }
                drain(until: end)
            }
            line.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.close() }
        }
    }
}

/// This phone's address on the Wi-Fi.
nonisolated enum WiFi {
    static func address() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        var item = list
        while let i = item?.pointee {
            item = i.ifa_next
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), Int32(i.ifa_flags) & IFF_UP != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !text.hasPrefix("169.254") { found[String(cString: i.ifa_name)] = text }
        }
        // en0 is Wi-Fi on iPhone. bridge100 is the phone's own hotspot.
        return found["en0"] ?? found["bridge100"] ?? found.filter { $0.key.hasPrefix("en") }.sorted { $0.key < $1.key }.first?.value
    }
}
