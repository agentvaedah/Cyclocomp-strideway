import MapKit
import SwiftUI

extension CoachRequest {
    static func route(_ prompt: String, sport: Sport, model: String) -> Self {
        .init(model: model, content: """
        Tafsirkan permintaan rute \(sport.title.lowercased()) berikut. Balas hanya JSON {"places":["nama awal","nama tujuan"],"name":"nama rute"}. Isi 2–8 nama tempat nyata berurutan lengkap dengan kota. Untuk rute melingkar, ulangi awal sebagai tujuan. Jangan mengarang koordinat.
        \(prompt)
        """)
    }
    static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end,
              let result = try? JSONDecoder().decode(type, from: Data(text[start...end].utf8)) else {
            throw StrideError("Format jawaban model tidak sesuai. Periksa permintaan dan coba lagi.")
        }
        return result
    }
}

struct ProviderConsent: View {
    let payload: CoachRequest
    let additional: String?
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Tujuan") { Text("OpenRouter dan penyedia model " + payload.model + ". Penggunaan dapat memakai kuota Anda.") }
                if let additional { Text(additional) }
                Section("Data yang akan dikirim") { Text(payload.content).textSelection(.enabled) }
                Button("Setuju dan kirim", action: send)
            }.navigationTitle("Persetujuan data").toolbar { Button("Batal") { dismiss() } }
        }
    }
}

struct AIRouteView: View {
    struct Intent: Decodable { let places: [String]; let name: String }
    let sport: Sport
    let accept: (RouteShape) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("coach.model") private var model = "openrouter/free"
    @State private var text = ""
    @State private var error: String?
    @State private var consent: CoachRequest?
    @State private var keys = false
    @State private var task: Task<Void,Never>?
    @State private var status = ""
    @State private var shape: RouteShape?

    var body: some View {
        NavigationStack {
            Form {
                Section("Permintaan rute") {
                    TextField("Contoh: dari Monas Jakarta ke Taman Suropati via Bundaran HI", text: $text, axis: .vertical)
                    Button("Tinjau permintaan") {
                        do {
                            guard try KeychainCredential.coach.read() != nil else { keys = true; return }
                            consent = .route(text,sport: sport,model: model)
                        } catch { self.error = error.localizedDescription }
                    }.disabled(task != nil || !(4...2000).contains(text.count))
                }
                if task != nil { ProgressView(status) }
                if let shape {
                    Section(shape.name) {
                        TrackMap(segments: shape.sections, follow: false, emptyMessage: "").frame(height: 180)
                        Text(RideFormat.km(RouteStats(shape.samples).meters))
                        Button("Pilih rute ini") { accept(shape) }
                    }
                }
                if let error { Text(error) }
            }.navigationTitle("AI Route")
            .toolbar { Button("Tutup") { dismiss() } }
            .sheet(isPresented: $keys) { CoachSettings() }
            .sheet(item: $consent) { payload in
                ProviderConsent(payload: payload, additional: "Nama tempat dari jawaban akan dicari melalui Apple Maps, lalu koordinatnya dikirim ke BRouter untuk mencari jalan.") {
                    consent = nil; calculate(payload)
                }
            }
            .onDisappear { task?.cancel() }
        }
    }
    private func calculate(_ request: CoachRequest) {
        error = nil; shape = nil
        task = Task {
            defer { task = nil }
            do {
                guard let key = try KeychainCredential.coach.read() else { throw StrideError("Kunci belum tersedia.") }
                status = "Membaca permintaan"
                let reply = try await CoachService().send(request,key: key)
                let intent = try CoachRequest.decode(Intent.self, from: reply)
                guard (2...8).contains(intent.places.count), intent.places.allSatisfy({ (2...200).contains($0.count) }) else {
                    throw StrideError("Model belum menentukan 2–8 tempat yang valid.")
                }
                var points: [GeoSample] = []
                for place in intent.places {
                    try Task.checkCancellation()
                    status = "Mencari " + place
                    let query = MKLocalSearch.Request(); query.naturalLanguageQuery = place
                    if let near = points.last { query.region = .init(center: near.coordinate, latitudinalMeters: 80000, longitudinalMeters: 80000) }
                    let result = try await MKLocalSearch(request: query).start()
                    guard let position = result.mapItems.first?.placemark.coordinate else { throw StrideError("Tempat belum ditemukan · " + place) }
                    points.append(.init(latitude: position.latitude, longitude: position.longitude))
                }
                try Task.checkCancellation()
                status = "Menghitung rute di jalan"
                var result = try await RoadRouter().calculate(stops: points, sport: sport, alternative: 0)
                try Task.checkCancellation(); result.name = String(intent.name.prefix(100)); result.source = "AI Route · BRouter"
                shape = result
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
