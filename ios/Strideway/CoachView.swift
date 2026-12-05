import SwiftData
import SwiftUI

struct CoachView: View {
    let journal: RideJournal
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse) private var rides: [Ride]
    @AppStorage("coach.model") private var model = "openrouter/free"
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var storage
    @Query(sort: \CoachEntry.date, order: .reverse) private var history: [CoachEntry]
    @State private var historyOpen = false
    @State private var question = ""
    @State private var attachment: FileAnalysis?
    @State private var response = ""
    @State private var origin = ""
    @State private var importing = false
    @State private var processing = false
    @State private var request: Task<Void, Never>?
    @State private var consent: CoachRequest?
    @State private var keys = false
    @State private var error: String?

    private var recent: [Ride] { rides.filter { $0.started >= Calendar.current.date(byAdding: .day, value: -7, to: .now)! } }
    private var context: String {
        let km = recent.reduce(0) { $0 + $1.meters }
        let elapsed = recent.reduce(0) { $0 + $1.elapsed }
        let moving = recent.reduce(0) { $0 + $1.moving }
        var parts = ["Tujuh hari terakhir: \(recent.count) aktivitas, \(RideFormat.km(km)), durasi aktif \(RideFormat.duration(elapsed)), bergerak \(RideFormat.duration(moving))."]
        if let last = recent.first {
            parts.append("Terakhir: \(last.sport.title), \(RideFormat.km(last.meters)), durasi \(RideFormat.duration(last.elapsed)).")
        }
        if let workout = journal.plan.workout { parts.append("Latihan terpilih: \(workout.title), \(workout.minutes) menit.") }
        if let attachment { parts.append("Ringkasan berkas: \(attachment.summary)") }
        return parts.joined(separator: "\n")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Konteks aktivitas") {
                    Text(context).font(.subheadline)
                    if let attachment {
                        LabeledContent("Berkas", value: attachment.name)
                        Button("Lepas berkas") { self.attachment = nil; clearAnswer() }
                    }
                    Button("Lampirkan GPX, TCX atau FIT") { importing = true }
                    if processing { ProgressView("Menganalisis berkas…") }
                }
                Section("Analisis lokal") {
                    Button("Evaluasi latihan di perangkat") {
                        origin = "Evaluasi lokal"
                        let moving = recent.reduce(0) { $0 + $1.moving }
                        let active = recent.reduce(0) { $0 + $1.elapsed }
                        var text = context
                        if active > 0 {
                            text += "\n\nPorsi waktu bergerak \(RideFormat.number(100 * moving / active, digits: 0))%. "
                            text += recent.count >= 4 ? "Sisakan satu hari ringan di antara sesi interval." : "Gunakan sesi daya tahan ringan untuk membangun konsistensi."
                        } else if attachment != nil { text += "\n\nGunakan profil lintasan untuk menetapkan target dan waktu berhenti di Beranda." }
                        else { text += "\n\nMulai dari sesi Pemulihan aktif di Latihan atau lampirkan rekaman untuk dianalisis." }
                        response = text
                        store("Evaluasi latihan di perangkat", text, provider: origin)
                    }
                }
                Section("AI melalui OpenRouter") {
                    TextField("Pertanyaan untuk Coach", text: $question, axis: .vertical).lineLimit(2...5)
                    Button("Tinjau sebelum kirim") { preview() }
                        .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || request != nil || processing)
                    Button("Kunci dan model") { keys = true }
                    if request != nil { ProgressView("Menunggu jawaban…") }
                }
                if let error { Text(error).foregroundStyle(.orange) }
                if !response.isEmpty { Section(origin) { Text(response).textSelection(.enabled) } }
            }
            .navigationTitle("AI Coach")
            .toolbar { ToolbarItem(placement: .primaryAction) { Button("Riwayat") { historyOpen = true } } }
            .sheet(isPresented: $historyOpen) {
                NavigationStack {
                    List {
                        if history.isEmpty { Text("Belum ada percakapan.") }
                        ForEach(history) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.date, format: .dateTime.day().month().hour().minute()).font(BrandFont.label)
                                Text(item.question).font(BrandFont.heading)
                                Text(item.provider).font(BrandFont.label)
                                Text(item.answer).textSelection(.enabled)
                            }
                        }.onDelete { offsets in
                            let entries = offsets.map { history[$0] }
                            do { try storage.transaction { for item in entries { storage.delete(item) } } }
                            catch { self.error = "Riwayat gagal dihapus."; historyOpen = false }
                        }
                    }.navigationTitle("Riwayat Coach").toolbar { Button("Tutup") { historyOpen = false } }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Tutup") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: TrackDocuments.types) { result in
                guard case let .success(url) = result else { return }
                Task {
                    processing = true; defer { processing = false }
                    clearAnswer()
                    do { attachment = try await FileAnalysis(TrackDocuments.read(url, sport: journal.plan.sport)) }
                    catch { attachment = nil; self.error = error.localizedDescription }
                }
            }
            .sheet(isPresented: $keys) { CoachSettings() }
            .sheet(item: $consent) { payload in
                NavigationStack {
                    List {
                        Section("Tujuan") { Text("OpenRouter dan penyedia model \(payload.model). Permintaan dapat memakai kuota akun Anda.") }
                        Section("Data yang akan dikirim") { Text(payload.content).textSelection(.enabled) }
                        Button("Setuju dan kirim") { consent = nil; send(payload) }
                    }
                    .navigationTitle("Persetujuan data").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Batal") { consent = nil } } }
                }
            }
            .onDisappear { request?.cancel() }
        }
    }
    private func store(_ question: String, _ answer: String, provider: String) {
        do { try storage.transaction { storage.insert(CoachEntry(question: question, answer: answer, provider: provider)) } }
        catch { self.error = "Jawaban tersedia, tetapi riwayat gagal disimpan." }
    }
    private func clearAnswer() { error = nil; response = "" }
    private func preview() {
        clearAnswer()
        guard question.count <= 4000 else { error = "Batas pertanyaan 4.000 karakter."; return }
        do {
            guard try KeychainCredential.coach.read() != nil else { error = "Simpan kunci OpenRouter milik Anda terlebih dahulu."; keys = true; return }
            consent = CoachRequest(model: model, content: "\(context)\n\nPertanyaan: \(question)")
        } catch { self.error = error.localizedDescription }
    }
    private func send(_ payload: CoachRequest) {
        let approvedQuestion = question
        request = Task {
            defer { request = nil }
            do {
                guard let key = try KeychainCredential.coach.read() else { throw StrideError("Kunci OpenRouter belum tersedia.") }
                let answer = try await CoachService().send(payload, key: key)
                try Task.checkCancellation()
                origin = "OpenRouter · \(payload.model)"
                response = answer
                store(approvedQuestion, answer, provider: origin)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

struct CoachSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("coach.model") private var model = "openrouter/free"
    @State private var key = ""
    @State private var existing = false
    @State private var draftModel = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("OpenRouter") {
                    SecureField(existing ? "Ganti kunci API" : "Kunci API pribadi", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("ID model", text: $draftModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(existing ? "Kunci tersimpan di Keychain perangkat." : "Gunakan kunci dari akun OpenRouter Anda.").font(.footnote)
                    if existing { Button("Hapus kunci", role: .destructive) { remove() } }
                }
                if let error { Text(error) }
            }
            .navigationTitle("Kunci dan model").navigationBarTitleDisplayMode(.inline)
            .task { draftModel = model; existing = (try? KeychainCredential.coach.read()) != nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Simpan") {
                    let name = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { error = "Isi ID model."; return }
                    do {
                        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !value.isEmpty { try KeychainCredential.coach.set(value) }
                        model = name; key = ""; dismiss()
                    } catch { self.error = error.localizedDescription }
                } }
            }
        }
    }
    private func remove() {
        do { try KeychainCredential.coach.set(nil); existing = false; key = "" }
        catch { self.error = error.localizedDescription }
    }
}
