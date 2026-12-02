# Strideway untuk iPhone

Aplikasi SwiftUI untuk iPhone dengan iOS 17 atau lebih baru. SwiftData menyimpan rute, aktivitas, jadwal latihan dan garasi di perangkat. Beranda, Peta, Rekam, Latihan dan Profil dapat dibuka dari bilah tab. AI Coach dapat dibuka dari Beranda, Latihan atau Profil.

## Alur dari rute sampai riwayat

1. Buka **Peta → Rencanakan rute**. Ketuk peta, cari tempat atau masukkan lintang dan bujur desimal. Urutkan titik dengan panah atau balik arah. Pilih Sepeda/Lari dan hitung melalui BRouter, lalu beri nama dan simpan. **Impor GPX, TCX atau FIT** juga menerima berkas lokal langsung. Dokumen dibatasi 12 MiB dan 60.000 titik. Garis tidak menyambung antarsegmen impor.
2. Di **Beranda**, pilih salah satu rute sebagai event. Atur kecepatan target, waktu berhenti dan COT. Estimasi selesai adalah jarak dibagi kecepatan, ditambah berhenti. **Rekam event ini** memasang rute di Rekam. Pilihan event Beranda tetap tersimpan ketika Rekam memakai rute lain.
3. Di **Latihan**, buat jadwal dari tujuan, level, tanggal dan hari latihan. Buka sesi dan pilih **Pakai latihan di Rekam**. Rute dengan olahraga sama tetap terpasang. Memilih olahraga berbeda melepaskan pilihan yang tidak cocok.
4. Di **Rekam**, mulai ketika siap. Garis putus-putus menunjukkan rute rencana, garis jingga menunjukkan lintasan GPS. Jarak ke jalur di atas 75 m memunculkan informasi di luar rute. Kunci sentuhan dapat dibuka dengan menahan dua detik atau tindakan aksesibilitas VoiceOver. Interval mengikuti durasi aktif. COT mengikuti jam sejak start termasuk jeda dan interupsi.
5. Selesaikan perjalanan. Di **Profil → Riwayat aktivitas**, cari judul atau olahraga, filter berdasarkan waktu, buka lintasan dan profil elevasi, simpan sebagai rute, atau ekspor GPX ke Files. **Garasi sepeda** memakai aktivitas sepeda selesai untuk memperbarui kilometer komponen.
6. Buka **AI Coach** untuk mengevaluasi ringkasan tujuh hari dan berkas GPX/TCX/FIT secara lokal. Untuk jawaban model, masukkan kunci OpenRouter sendiri melalui **Kunci dan model**. Kunci hanya di Keychain (perangkat ini, saat terbuka). Tinjau teks lengkap, model dan penerima sebelum menyetujui setiap permintaan. Ringkasan lampiran dapat berisi HR/kadens/daya bila tersedia. Koordinat dan berkas mentah tidak disertakan otomatis. Pilih ID model yang diizinkan akun. Model awal `openrouter/free` mengikuti ketersediaan OpenRouter.

## Cakupan dibanding Android

| Alur | Tersedia di iPhone | Batas dan verifikasi lanjutan |
| --- | --- | --- |
| Beranda | Total jarak, waktu, aktivitas, target mingguan, aktivitas terbaru dan tautan detail | Belum ada seri fitness/fatigue/form 42 hari atau grafik tren Android |
| Event | Pilihan rute independen, jarak, total naik, estimasi, anggaran berhenti, batas waktu dan margin | Hitungan COT memakai waktu nyata sejak mulai. Elevasi ditampilkan belum diketahui jika sumber tidak mencukupi |
| Peta | Pencarian tempat, ketuk peta, input koordinat, urutkan/hapus/balik titik, alternatif jalan BRouter untuk sepeda atau lari | Pencarian tempat memerlukan jaringan. Routing mengirim koordinat titik ke BRouter. Kegagalan ditampilkan dan draf titik dapat dicoba lagi. Belum ada mesin routing offline atau waypoint lewat tekan lama |
| Rute tersimpan | Impor GPX, TCX dan FIT. Jeda segmen, peta, profil elevasi, buka ulang, ubah titik rute terencana, hapus dan pakai di Rekam | Ketersediaan peta dasar Apple mengikuti jaringan/cache. Geometri dan profil tersimpan lokal. Belum ada katalog atau navigasi antarversi rute |
| Rekam | Pilihan sepeda/lari, GPS, peta aktual/rencana, sisa jarak/keluar jalur, COT, elevasi, jarak, laju, durasi aktif/bergerak, interval, kunci sentuh, jeda dan pemulihan | Belum ada petunjuk belokan, reroute otomatis saat merekam, layar landscape khusus, sensor BLE atau pelindung dengan kode |
| Latihan | Jadwal berbasis aturan hingga 366 hari, hari terpilih, fase ringan menjelang target, pustaka interval/RPE, kaitan sesi dengan aktivitas selesai | Belum ada pembuat rencana AI atau penyesuaian beban otomatis |
| AI Coach | Evaluasi lokal deterministik, data aktual tujuh hari, ringkasan berkas dan sensor jika tersedia, OpenRouter opsional dengan persetujuan per permintaan | Belum ada CSV/JSON, riwayat chat persisten, Ollama/9Router, atau pilihan provider langsung lainnya. Respons live memerlukan kunci, kuota dan model yang tersedia |
| Profil | Nama, sepeda, target mingguan, olahraga awal, preferensi kunci, total sepanjang waktu dan aktivitas terjauh | Belum ada pengaturan zona daya/HR atau akun cloud |
| Riwayat dan detail | Pencarian, filter olahraga/30 hari, ubah judul, hapus, lintasan, elevasi, laju, ekspor GPX, simpan rute | Belum ada replay 3D/video, ekspor FIT atau poster berbagi. Rekaman iPhone saat ini tidak mengukur HR/daya |
| Garasi | 15 jenis komponen, jarak dari perjalanan sepeda selesai sejak pemasangan, interval servis, catatan servis dan penggantian | Data dan riwayat perawatan disimpan di perangkat |
| Perangkat | Core Location saat sesi berjalan, SwiftData lokal, Keychain, layout SwiftUI, label aksesibilitas dan mode gelap | Uji lapangan untuk GPS, elevasi, latar belakang dengan layar terkunci, baterai, jaringan benar-benar mati dan ergonomi VoiceOver masih diperlukan |
| Distribusi | Build simulator dan kompilasi Release perangkat tanpa signing dapat dibuat di Mac | Pemasangan di iPhone memerlukan development signing. TestFlight dan App Store memerlukan akses Apple dan otorisasi rilis |

## Menjalankan di Xcode

1. Di Mac, pasang Xcode 16 atau lebih baru beserta runtime simulator iOS melalui **Xcode → Settings → Components**. Pengujian proyek ini memakai Xcode 26.6 dan runtime iOS 26.5.
2. Dari akar repositori, jalankan `open ios/Strideway.xcodeproj`. Pilih skema **Strideway** dan tujuan **iPhone Simulator**, kemudian tekan **⌘R**. Simulator bisa dijalankan tanpa akun Apple, profil provisioning, atau API key.
3. Buka **Rekam**, tekan **Mulai merekam**, izinkan lokasi **Saat App Digunakan** dan aktifkan **Lokasi Tepat**. Tekan **Jeda** untuk menghentikan GPS dan jam sesi. **Lanjutkan** memulai segmen baru. **Selesai → Simpan perjalanan** mengarsipkan sesi ke Riwayat.

## Mencoba GPS dan pemulihan

Jalankan dengan satu iPhone Simulator aktif, lalu masukkan rute berikut di Terminal. Jika ada beberapa simulator aktif, ganti `booted` dengan UDID tujuan dari `xcrun simctl list devices booted`.

```sh
xcrun simctl location booted set -6.17510,106.82490
xcrun simctl location booted start --speed=6 --interval=1 \
  -6.17510,106.82490 -6.17180,106.82490 -6.17180,106.82830
```

1. Biarkan rute berjalan selama 10–15 detik. Amati garis lintasan dan metrik. Tekan **Jeda**, tunggu beberapa detik, lalu **Lanjutkan**. Jarak dan durasi tetap selama jeda.
2. Saat masih merekam, paksa proses berhenti. Tunggu, pindahkan posisi jauh dari rute pertama, lalu buka aplikasi kembali.

   ```sh
   xcrun simctl terminate booted id.web.agentvaedah.strideway.prototype
   xcrun simctl location booted set -6.2000,106.8500
   xcrun simctl launch booted id.web.agentvaedah.strideway.prototype
   ```

3. **Sesi dipulihkan** menampilkan metrik dari penyimpanan terakhir. Pilih **Lanjutkan** dan jalankan rute kedua dari posisi baru. Periksa bahwa jarak tidak melonjak dan waktu aplikasi tertutup tidak ditambahkan.

   ```sh
   xcrun simctl location booted start --speed=6 --interval=1 \
     -6.20000,106.85000 -6.19700,106.85000
   ```

4. Akhiri dan simpan. Buka **Profil → Riwayat aktivitas** untuk melihat satu perjalanan dengan segmen terpisah. Untuk menguji simpan langsung setelah interupsi, ulangi langkah 1–2 lalu pilih **Selesai → Simpan perjalanan** pada layar pemulihan. Akhiri simulasi lokasi dengan `xcrun simctl location booted clear`.

## Menjalankan tes

Tekan **⌘U** di Xcode, atau jalankan dari akar repositori dengan satu simulator iPhone yang sudah menyala.

```sh
DEVICE_ID=$(xcrun simctl list devices booted -j | python3 -c \
  'import json,sys; print(next(d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"].startswith("iPhone")))')
xcodebuild -project ios/Strideway.xcodeproj -scheme Strideway \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO test
```

XCTest memeriksa penyaringan titik, penghitungan metrik, jeda, hilangnya GPS dan pemulihan dari basis data yang dibuka kembali. Saat merekam, titik baru dan totalnya disimpan bersama setiap batch lokasi. Jam sesi juga disimpan setiap lima detik saat aplikasi berjalan serta ketika aplikasi berpindah ke latar belakang. Penghentian mendadak dapat menghilangkan waktu sejak penyimpanan terakhir. Sesi yang dipulihkan menunggu tindakan pengguna.

## Pengujian pada iPhone

Mode latar belakang **Location updates** menjaga sesi yang dimulai pengguna tetap berjalan saat layar terkunci. Aplikasi memakai izin saat digunakan dan meminta iOS menampilkan indikator lokasi selama perekaman di latar belakang. Jeda atau selesai menghentikan pembaruan lokasi.

Untuk menjalankan dari Xcode pada iPhone fisik, aktifkan Developer Mode, pasangkan perangkat ke Mac, pilih team milik Anda di **Signing & Capabilities** dan sesuaikan bundle identifier jika diperlukan. Uji penerimaan GPS di luar ruangan, perekaman dengan layar terkunci, pencabutan izin, hemat daya dan dampak baterai pada perangkat. Untuk TestFlight atau App Store diperlukan kepesertaan Apple Developer Program, akses tim dan App Store Connect, identitas penandatanganan/distribution provisioning, metadata privasi/lokasi dan persetujuan pemilik.

## Build perangkat dan paket simulator

Dari akar repositori:

```sh
xcodebuild -project ios/Strideway.xcodeproj -scheme Strideway -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

xcodebuild -project ios/Strideway.xcodeproj -scheme Strideway -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/simulator build
ditto -c -k --keepParent build/simulator/Build/Products/Release-iphonesimulator/Strideway.app Strideway-Simulator.zip
```

Ekstrak ZIP simulator di Mac. Setelah iPhone Simulator menyala, gunakan `xcrun simctl install booted Strideway.app` dan `xcrun simctl launch booted id.web.agentvaedah.strideway.prototype`. Build Release perangkat tanpa signing memverifikasi kompilasi dan linking. Untuk pemasangan fisik ikuti prosedur signing di atas.

Workflow GitHub **iOS** menjalankan XCTest di simulator macOS dan mengompilasi Release untuk SDK perangkat. Tes mencakup migrasi dari skema perekam, geometri jalur dan celah segmen, pelacakan serta pemulihan event/latihan, parser FIT/TCX, GPX, perhitungan garasi, progres interval dan respons jaringan simulasi untuk BRouter/OpenRouter.
