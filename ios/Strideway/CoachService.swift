import Foundation
import Security

struct KeychainCredential {
    static let coach = Self(service: "id.web.agentvaedah.strideway.coach", account: "openrouter")
    static let mapbox = Self(service: "id.web.agentvaedah.strideway.map", account: "mapbox")
    let service: String
    let account: String
    private var query: [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account
    ] }
    func read() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw StrideError("Keychain tidak dapat dibaca.") }
        return key
    }
    func set(_ value: String?) throws {
        if let value {
            let update: [String: Any] = [kSecValueData as String: Data(value.utf8),
                                         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
            let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            if status == errSecItemNotFound {
                guard SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil) == errSecSuccess else {
                    throw StrideError("Gagal menyimpan kunci ke Keychain.")
                }
            } else if status != errSecSuccess { throw StrideError("Gagal memperbarui kunci.") }
        } else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw StrideError("Gagal menghapus kunci.") }
        }
    }
}

struct FileAnalysis {
    let name: String
    let summary: String
    init(_ route: RouteShape) {
        name = route.name
        let stats = RouteStats(route.samples)
        var fields = ["Lintasan \(route.source), \(RideFormat.km(stats.meters)), naik \(RideFormat.ascent(stats.ascent))."]
        if let seconds = stats.trackedSeconds {
            fields.append("Durasi antartitik dalam segmen \(RideFormat.duration(seconds)).")
        }
        func average(_ values: [Int], _ unit: String) {
            if !values.isEmpty {
                fields.append("Rerata \(unit) \(RideFormat.number(values.reduce(0.0) { $0 + Double($1) } / Double(values.count), digits: 0)) dari \(values.count) sampel.")
            }
        }
        average(route.samples.compactMap(\.hr), "detak jantung (bpm)")
        average(route.samples.compactMap(\.cadence), "kadens (rpm)")
        average(route.samples.compactMap(\.power), "daya (W)")
        summary = fields.joined(separator: " ")
    }
}

struct CoachRequest: Identifiable {
    let id = UUID()
    let model: String
    let content: String
}

private final class NoCoachRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct CoachService {
    let session: URLSession
    private static let privateSession = URLSession(configuration: .ephemeral, delegate: NoCoachRedirect(), delegateQueue: nil)
    init(session: URLSession? = nil) {
        self.session = session ?? Self.privateSession
    }
    func send(_ approved: CoachRequest, key: String) async throws -> String {
        guard !key.isEmpty, !approved.model.isEmpty else { throw StrideError("Isi kunci dan model OpenRouter.") }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": approved.model, "max_tokens": 700,
            "messages": [
                ["role": "system", "content": "Anda pelatih olahraga. Jawab singkat dalam bahasa Indonesia berdasarkan data yang tersedia. Jangan mengarang telemetri atau diagnosis."],
                ["role": "user", "content": approved.content]
            ]
        ])
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        switch status {
        case 200: break
        case 401, 403: throw StrideError("Kunci atau akses model ditolak OpenRouter.")
        case 402, 429: throw StrideError("Kuota atau saldo OpenRouter tidak mencukupi. Analisis lokal tersedia.")
        default: throw StrideError("OpenRouter gagal menjawab. Coba lagi atau gunakan analisis lokal.")
        }
        struct Response: Decodable {
            struct Choice: Decodable { struct Message: Decodable { let content: String }; let message: Message }
            let choices: [Choice]
        }
        guard let text = try? JSONDecoder().decode(Response.self, from: data).choices.first?.message.content,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StrideError("Jawaban model kosong.") }
        return text
    }
}
