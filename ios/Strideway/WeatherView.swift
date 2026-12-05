import CoreLocation
import SwiftUI

struct RouteWeather: Decodable {
    struct Current: Decodable {
        let temperature_2m, apparent_temperature, wind_speed_10m, surface_pressure: Double
        let weather_code, relative_humidity_2m: Int
        let uv_index: Double?
    }
    struct Hours: Decodable {
        let time: [String]
        let temperature_2m: [Double?]
        let precipitation_probability: [Int?]
    }
    struct Days: Decodable {
        let time: [String]
        let temperature_2m_min, temperature_2m_max: [Double?]
        let weather_code, precipitation_probability_max: [Int?]
    }
    let current: Current
    let hourly: Hours
    let daily: Days

    static func fetch(_ point: CLLocationCoordinate2D, session: URLSession = .shared) async throws -> Self {
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let params = ["latitude": String(format: "%.3f", point.latitude), "longitude": String(format: "%.3f", point.longitude),
                      "current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,surface_pressure,wind_speed_10m,uv_index",
                      "hourly": "temperature_2m,precipitation_probability", "daily": "temperature_2m_min,temperature_2m_max,weather_code,precipitation_probability_max",
                      "forecast_hours": "24", "forecast_days": "7", "timezone": "auto"]
        url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data,response) = try await session.data(from: url.url!)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw StrideError("Layanan cuaca tidak tersedia.") }
        return try JSONDecoder().decode(Self.self, from: data)
    }
    static func kind(_ wmo: Int) -> String {
        switch wmo {
        case 0: "Cerah"; case 1,2: "Berawan sebagian"; case 3: "Berawan"; case 45,48: "Berkabut"
        case 51...57: "Gerimis"; case 61...86: "Hujan"; case 95...99: "Badai petir"; default: "Tidak diketahui"
        }
    }
    var advice: [String] {
        var notes: [String] = []
        if current.weather_code >= 95 { notes.append("Ada potensi petir. Tunda ride atau pilih rute dekat tempat berteduh.") }
        if current.temperature_2m >= 33 { notes.append("Sangat panas. Bawa cairan lebih banyak dan elektrolit, hindari tengah hari.") }
        else if current.temperature_2m >= 30 { notes.append("Cuaca panas. Minum lebih sering dari biasanya.") }
        let rain = daily.precipitation_probability_max.first.flatMap { $0 } ?? 0
        if rain >= 60 || Self.kind(current.weather_code) == "Hujan" { notes.append("Kemungkinan hujan tinggi. Bawa jas hujan dan nyalakan lampu.") }
        else if rain >= 30 { notes.append("Mungkin hujan. Siapkan jas hujan tipis.") }
        if (current.uv_index ?? 0) >= 8 { notes.append("Indeks UV sangat tinggi. Pakai tabir surya dan kacamata.") }
        if current.wind_speed_10m >= 30 { notes.append("Angin kencang. Kurangi kecepatan di turunan dan jalan terbuka.") }
        return notes.isEmpty ? ["Kondisi bagus untuk latihan."] : notes
    }
}

struct WeatherView: View {
    let point: CLLocationCoordinate2D
    @State private var report: RouteWeather?
    @State private var error: String?
    @State private var refresh = 0

    var body: some View {
        List {
            if let r = report {
                Section("Sekarang") {
                    BrandMetric(label: RouteWeather.kind(r.current.weather_code), value: String(Int(r.current.temperature_2m.rounded())), unit: "°C")
                    LabeledContent("Terasa", value: "\(Int(r.current.apparent_temperature.rounded())) °C")
                    LabeledContent("Angin", value: RideFormat.number(r.current.wind_speed_10m) + " km/j")
                    LabeledContent("Tekanan", value: RideFormat.number(r.current.surface_pressure) + " hPa")
                    LabeledContent("Kelembapan", value: "\(r.current.relative_humidity_2m)%")
                    if let uv = r.current.uv_index { LabeledContent("Indeks UV", value: RideFormat.number(uv)) }
                }
                Section("Untuk latihan") { ForEach(r.advice, id: \.self) { Text($0) } }
                Section("24 jam") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 16) {
                            ForEach(Array(zip(r.hourly.time, zip(r.hourly.temperature_2m, r.hourly.precipitation_probability))), id: \.0) { time, details in
                                VStack {
                                    Text(String(time.suffix(5))).font(BrandFont.label)
                                    Text(details.0.map { "\(Int($0.rounded()))°" } ?? "—")
                                    Text(details.1.map { "\($0)%" } ?? "—").foregroundStyle(Color.muted)
                                }
                            }
                        }
                    }
                }
                Section("7 hari") {
                    ForEach(Array(zip(r.daily.time, zip(r.daily.temperature_2m_min, r.daily.temperature_2m_max))), id: \.0) { day, limits in
                        LabeledContent(day, value: [limits.0,limits.1].map { $0.map { "\(Int($0.rounded()))°" } ?? "—" }.joined(separator: " / "))
                    }
                }
            } else if let error {
                Text(error)
                Button("Coba lagi") { refresh += 1 }
            } else { ProgressView("Memuat cuaca…") }
            Text("Open-Meteo · pusat peta " + String(format: "%.3f, %.3f", point.latitude, point.longitude)).font(BrandFont.label)
        }.navigationTitle("Cuaca")
        .task(id: refresh) {
            error = nil
            do { report = try await RouteWeather.fetch(point) }
            catch { if !Task.isCancelled { self.error = "Cuaca belum tersedia. Periksa internet dan coba lagi." } }
        }
    }
}
