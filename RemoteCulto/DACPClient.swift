import Foundation

/// Fala com o iTunes/Música do computador (protocolo do iTunes Remote).
final class DACPClient {
    let host: String
    let port: Int
    private let guid: String
    private(set) var sessionID = 0
    private(set) var dbID = 1
    private(set) var dbPersistent = ""
    var onLog: ((String) -> Void)?

    private let session: URLSession
    private let pollSession: URLSession

    init(host: String, port: Int, guid: String) {
        self.host = host
        self.port = port
        self.guid = guid
        let normal = URLSessionConfiguration.ephemeral
        normal.timeoutIntervalForRequest = 15
        session = URLSession(configuration: normal)
        let long = URLSessionConfiguration.ephemeral
        long.timeoutIntervalForRequest = 130
        long.timeoutIntervalForResource = 130
        pollSession = URLSession(configuration: long)
    }

    /// Codifica um valor para a URL (mantém a vírgula)
    static func q(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~,")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private func get(_ pathAndQuery: String, poll: Bool = false) async throws -> Data {
        guard let url = URL(string: "http://\(host):\(port)\(pathAndQuery)") else { throw DACPError.badURL }
        var req = URLRequest(url: url)
        req.setValue("1", forHTTPHeaderField: "Viewer-Only-Client")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, resp) = try await (poll ? pollSession : session).data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !poll {
            let short = pathAndQuery.replacingOccurrences(of: "session-id=\(sessionID)", with: "")
            onLog?("\(code)  \(short.prefix(110))")
        }
        if code >= 400 { throw DACPError.http(code) }
        return data
    }

    // MARK: Conexão

    func login() async throws {
        let data = try await get("/login?pairing-guid=0x\(guid)")
        guard let sid = DMAP.root(data)?.child("mlid") else { throw DACPError.bad("login") }
        sessionID = sid.int
        let dbData = try await get("/databases?session-id=\(sessionID)")
        let items = DMAP.root(dbData)?.child("mlcl")?.all("mlit") ?? []
        let library = items.first { $0.child("mdbk")?.int == 1 } ?? items.first
        dbID = library?.child("miid")?.int ?? 1
        dbPersistent = library?.child("mper")?.hex64 ?? ""
        onLog?("Sessão \(sessionID), biblioteca \(dbID)")
    }

    // MARK: Controles

    func command(_ name: String) async throws {
        _ = try await get("/ctrl-int/1/\(name)?session-id=\(sessionID)")
    }

    func setVolume(_ percent: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dmcp.volume=\(percent).000000&session-id=\(sessionID)")
    }

    func getVolume() async throws -> Int {
        let data = try await get("/ctrl-int/1/getproperty?properties=dmcp.volume&session-id=\(sessionID)")
        return DMAP.root(data)?.child("cmvo")?.int ?? 0
    }

    func seek(ms: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.playingtime=\(ms)&session-id=\(sessionID)")
    }

    func setShuffle(_ on: Bool) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.shufflestate=\(on ? 1 : 0)&session-id=\(sessionID)")
    }

    func setRepeat(_ mode: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.repeatstate=\(mode)&session-id=\(sessionID)")
    }

    // MARK: Estado

    func status(revision: Int) async throws -> PlayStatus {
        let data = try await get("/ctrl-int/1/playstatusupdate?revision-number=\(revision)&session-id=\(sessionID)", poll: true)
        guard let root = DMAP.root(data), root.tag == "cmst" else { throw DACPError.bad("estado") }
        var s = PlayStatus()
        for n in root.children {
            switch n.tag {
            case "cmsr": s.revision = n.int
            case "caps": s.state = n.int
            case "cash": s.shuffle = n.int != 0
            case "carp": s.repeatMode = n.int
            case "cann": s.title = n.string
            case "cana": s.artist = n.string
            case "canl": s.album = n.string
            case "cast": s.totalMs = n.int
            case "cant": s.remainingMs = n.int
            default: break
            }
        }
        return s
    }

    func artwork() async -> Data? {
        guard let data = try? await get("/ctrl-int/1/nowplayingartwork?mw=600&mh=600&session-id=\(sessionID)"),
              !data.isEmpty else { return nil }
        return data
    }

    // MARK: Biblioteca

    func playlists() async throws -> [Playlist] {
        let meta = "dmap.itemname,dmap.itemcount,dmap.itemid,dmap.persistentid,daap.baseplaylist,com.apple.itunes.special-playlist,dmap.parentcontainerid"
        let data = try await get("/databases/\(dbID)/containers?session-id=\(sessionID)&meta=\(Self.q(meta))")
        guard let root = DMAP.root(data) else { throw DACPError.bad("playlists") }
        var result: [Playlist] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            if item.child("abpl") != nil { continue }
            if let special = item.child("aeSP"), special.int != 0 { continue }
            let name = item.child("minm")?.string ?? ""
            if name.isEmpty { continue }
            result.append(Playlist(
                id: item.child("miid")?.int ?? 0,
                persistent: item.child("mper")?.hex64 ?? "",
                name: name,
                count: item.child("mimc")?.int ?? 0))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func tracks(in playlist: Playlist) async throws -> [Track] {
        let meta = "dmap.itemname,dmap.itemid,daap.songartist,daap.songalbum,dmap.containeritemid,daap.songtime"
        let data = try await get("/databases/\(dbID)/containers/\(playlist.id)/items?session-id=\(sessionID)&meta=\(Self.q(meta))&type=music")
        guard let root = DMAP.root(data) else { throw DACPError.bad("faixas") }
        var result: [Track] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            result.append(Track(
                id: item.child("miid")?.int ?? 0,
                containerItemID: item.child("mcti")?.int ?? 0,
                name: item.child("minm")?.string ?? "",
                artist: item.child("asar")?.string ?? "",
                album: item.child("asal")?.string ?? "",
                ms: item.child("astm")?.int ?? 0))
        }
        return result
    }

    /// Toca uma playlist (a partir de uma faixa, ou do começo)
    func play(playlist: Playlist, from track: Track?) async throws {
        var itemID = track?.containerItemID ?? 0
        if track == nil {
            let list = try await tracks(in: playlist)
            guard let first = list.first else { throw DACPError.bad("playlist vazia") }
            itemID = first.containerItemID
        }
        func spec(_ key: String, _ value: String) -> String {
            "&\(key)=\(Self.q("'\(value)'"))"
        }
        var path = "/ctrl-int/1/playspec?session-id=\(sessionID)"
        path += spec("database-spec", "dmap.persistentid:\(dbPersistent)")
        path += spec("container-spec", "dmap.persistentid:\(playlist.persistent)")
        path += spec("container-item-spec", "dmap.containeritemid:0x" + String(itemID, radix: 16))
        _ = try await get(path)
    }
}
