import SwiftUI

struct ZoneSettings: View {
    @AppStorage("athlete.ftp") private var ftp = 200
    @AppStorage("athlete.restHR") private var rest = 60
    @AppStorage("athlete.maxHR") private var maxHR = 190
    @AppStorage("athlete.female") private var female = false
    @State private var ramp = false
    @State private var input = ""
    @State private var applied = false
    private var estimate: Int? {
        guard let watts = Int(input), (1...2000).contains(watts) else { return nil }
        return max(1,Int((Double(watts) * (ramp ? 0.75 : 0.95)).rounded()))
    }
    var body: some View {
        Form {
            Section("Tes FTP") {
                Picker("Protokol", selection: $ramp) { Text("20 menit").tag(false); Text("Ramp test").tag(true) }.pickerStyle(.segmented)
                TextField(ramp ? "Daya terbaik 1 menit (W)" : "Daya rata-rata 20 menit (W)", text: $input).keyboardType(.numberPad)
                if let estimate { Button("Gunakan FTP " + String(estimate) + " W") { ftp = estimate; applied = true } }
                if applied { Text("FTP tersimpan.") }
            }
            Section("Zona daya") {
                Stepper("FTP · " + String(ftp) + " W", value: $ftp, in: 1...2000)
                let upper = [0.55,0.75,0.90,1.05,1.20,1.50].map { Int((Double(ftp) * $0).rounded()) }
                let names = ["Pemulihan aktif","Endurance","Tempo","Ambang laktat","VO2max","Anaerobik","Neuromuskular"]
                ForEach(0..<7) { i in
                    let low = i == 0 ? 0 : upper[i-1] + 1
                    LabeledContent("Z" + String(i+1) + " · " + names[i], value: String(low) + (i == 6 ? "+" : "–" + String(upper[i])) + " W")
                }
            }
            Section("Zona detak jantung") {
                Stepper("Istirahat · " + String(rest) + " bpm", value: $rest, in: 25...min(130,maxHR-1))
                Stepper("Maksimal · " + String(maxHR) + " bpm", value: $maxHR, in: max(100,rest+1)...250)
                Picker("Formula TRIMP", selection: $female) { Text("Pria").tag(false); Text("Wanita").tag(true) }
                let bounds = (5...9).map { Int((Double(rest) + Double(maxHR-rest) * Double($0) / 10).rounded()) }
                ForEach(0..<5) { i in LabeledContent("Z" + String(i+1), value: String(bounds[i]) + "–" + String(i == 4 ? maxHR : bounds[i+1]-1) + " bpm") }
            }
        }.navigationTitle("Tes FTP dan zona")
    }
}
