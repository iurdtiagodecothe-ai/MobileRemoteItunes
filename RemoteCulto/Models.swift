import Foundation

struct FoundHost: Identifiable, Hashable {
    let id: String        // nome do serviço Bonjour
    let library: String   // nome da biblioteca (ex.: "LDS's Library")
    let address: String
    let port: Int
}

struct Playlist: Identifiable, Hashable {
    let id: Int
    let persistent: String
    let name: String
    let count: Int
}

struct Track: Identifiable, Hashable {
    let id: Int
    let containerItemID: Int
    let name: String
    let artist: String
    let album: String
    let ms: Int
}

struct PlayStatus {
    var revision = 1
    var state = 2          // 2 parado, 3 pausado, 4 tocando
    var shuffle = false
    var repeatMode = 0     // 0 desligado, 1 uma música, 2 todas
    var title = ""
    var artist = ""
    var album = ""
    var totalMs = 0
    var remainingMs = 0
    var isPlaying: Bool { state == 4 }
}

enum DACPError: LocalizedError {
    case badURL
    case http(Int)
    case bad(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Endereço inválido"
        case .http(let code): return "O computador respondeu com erro \(code)"
        case .bad(let what): return "Resposta inesperada (\(what))"
        }
    }
}
