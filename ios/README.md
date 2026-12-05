# Strideway untuk iPhone

Aplikasi SwiftUI untuk iPhone dengan iOS 17 atau lebih baru. SwiftData menyimpan rute, aktivitas, jadwal latihan dan garasi di perangkat. Beranda, Peta, Rekam, Latihan dan You dapat dibuka dari bilah tab. AI Coach dapat dibuka dari Beranda, Latihan atau You.

## Alur dari rute sampai riwayat

1. Buka **Peta → Rencana rute**. Ketuk peta, cari tempat atau masukkan lintang dan bujur desimal. Urutkan titik dengan panah atau balik arah. Pilih Sepeda/Lari dan hitung melalui BRouter, lalu beri nama dan simpan. **Impor GPX, TCX atau FIT** juga menerima berkas lokal langsung. Dokumen dibatasi 12 MiB dan 60.000 titik. Garis tidak menyambung antarsegmen impor.
2. Di **Beranda**, pilih salah satu rute sebagai event. Atur kecepatan target, waktu berhenti dan COT. Estimasi selesai adalah jarak dibagi kecepatan, ditambah berhenti. **Rekam event ini** memasang rute di Rekam. Pilihan event Beranda tetap tersimpan ketika Rekam memakai rute lain.
3. Di **Latihan**, buat jadwal dari tujuan, level, tanggal dan hari latihan. Buka sesi dan pilih **Pakai latihan di Rekam**. Rute dengan olahraga sama tetap terpasang. Memilih olahraga berbeda melepaskan pilihan yang tidak cocok.
4. Di **Rekam**, mulai ketika siap. Garis putus-putus menunjukkan rute rencana, garis jingga menunjukkan lintasan GPS. Jarak ke jalur di atas 50 m selama 5 detik memunculkan peringatan. Kunci sentuhan dapat dibuka dengan menahan dua detik atau tindakan aksesibilitas VoiceOver. Interval mengikuti durasi aktif. COT mengikuti jam sejak start termasuk jeda dan interupsi.
5. Selesaikan perjalanan. Di **You → Aktivitas**, cari judul atau olahraga, filter berdasarkan waktu, buka lintasan dan profil elevasi, simpan sebagai rute, atau ekspor GPX ke Files. **Garasi sepeda** memakai aktivitas sepeda selesai untuk memperbarui kilometer komponen.
6. Buka **AI Coach** untuk mengevaluasi ringkasan tujuh hari dan berkas GPX/TCX/FIT secara lokal. Untuk jawaban model, masukkan kunci OpenRouter sendiri melalui **Kunci dan model**. Kunci hanya di Keychain (perangkat ini, saat terbuka). Tinjau teks lengkap, model dan penerima sebelum menyetujui setiap permintaan. Ringkasan lampiran dapat berisi HR/kadens/daya bila tersedia. Koordinat dan berkas mentah tidak disertakan otomatis. Pilih ID model yang diizinkan akun. Model awal `openrouter/free` mengikuti ketersediaan OpenRouter.

## Cakupan dibanding Android

| Alur | Tersedia di iPhone | Batas dan verifikasi lanjutan |
| --- | --- | --- |
| Identitas dan navigasi | Font, palet terang/gelap/sistem, aset ikon, splash lima detik yang dapat dilewati, lima posisi navigasi Home/Peta/Rekam/Latihan/You | Safe area, dialog izin dan pemilih dokumen mengikuti iOS |
| Home | Tiga metrik mingguan, target, event, beban TRIMP, fitness/fatigue/form 42 hari, sesi hari ini, feed dengan peta | Form memakai estimasi 60% HR reserve bila aktivitas tidak memuat HR |
| Insight | Carousel Snapshot, Progres, Sepeda, Kalender, Analisis HR dan Streak. Progres 7H/1B/3B/6B/YTD/1T. Tiga tantangan bulanan dengan penghargaan | Analisis HR merangkum detak rata-rata berbobot durasi. Distribusi waktu di setiap zona masih berbeda |
| Event | Pilihan rute independen, profil elevasi, jarak, total naik, target kecepatan, waktu berhenti, COT dan margin | COT memakai waktu nyata sejak mulai. Elevasi parsial tetap ditandai belum diketahui |
| Peta | MapLibre dengan OpenFreeMap, OSM, Esri satelit/hybrid, Topo, CyclOSM, POI vektor, heatmap pribadi, kompas, kamera miring, lokasi sekarang. Cuaca Open-Meteo untuk pusat peta, 24 jam dan 7 hari | Mapbox Streets, Outdoors dan Satelit memakai token publik pribadi. Overlay analisis medan DEM belum tersedia. Peta dasar memerlukan jaringan/cache |
| Rencana rute | Pencarian tempat, 2–16 waypoint, balik/urutkan/hapus, hingga tiga alternatif BRouter, filter urutan jarak/tanjakan/aspal, gambar mengikuti jalan dan undo. AI Route dengan tinjauan permintaan, pencarian tempat, dan BRouter | Pencarian memakai Apple Maps. Routing butuh internet. Kegagalan pencarian dan routing bisa dicoba lagi. Penyelesaian AI secara live memerlukan kunci |
| Impor dan rute | GPX/TCX/FIT, batas 12 MiB dan 60.000 titik, segmen terpisah, daftar tersimpan dan profil elevasi. Pilihan simpan sebagai aktivitas untuk dokumen bertimestamp. TCX dengan beberapa aktivitas memberi pilihan per latihan | Riwayat dan garasi memakai aktivitas selesai dari penyimpanan lokal. Rute tanpa waktu tetap dapat disimpan untuk navigasi |
| Rekam | Peta standby, Ride/Run, Mulai, rute, metrik/peta yang dapat diperbesar, pace lari, kecepatan, jarak, durasi aktif/bergerak, elevasi, COT, interval, sensor, kunci sentuh, jeda dan pemulihan | Layout landscape khusus, kendali tombol volume, substitusi posisi saat GPS hilang serta deteksi jeda otomatis belum tersedia |
| Navigasi dan suara | Hint belokan BRouter atau perkiraan dari geometri impor, sisa jarak, suara lokal opsional, peringatan keluar rute 50 m/5 detik, suara pergantian interval | Pengaturan Rekam memungkinkan hitung ulang via BRouter setelah peringatan keluar jalur bertahan 10 detik. Posisi dan tujuan dikirim hanya ketika opsi ini diaktifkan. Banner belokan di atas peta Rekam menampilkan panah, jarak ke belokan, belokan berikutnya, sisa rute dan perkiraan tiba. Rute bisa dipasang, diganti atau dilepas saat merekam. Kartu bawah menampilkan profil elevasi rute dengan posisi, sisa tanjakan dan tanjakan berikutnya, lalu Jarak, Durasi, Bergerak dan HR sensor. Nama jalan belum ditampilkan. Belum ada penyedia suara cloud. Uji navigasi dan audio di lapangan diperlukan |
| Latihan | Rencana periodisasi offline hingga 366 hari, Pemula–Elite, opsi siklus dari OpenRouter setelah persetujuan, 16 sesi pustaka sepeda dengan target FTP/cadence, interval lari, tes FTP dan 7 zona daya | Hasil tes FTP dihitung dari watt yang dimasukkan atlet. Belum ada penawaran FTP otomatis dari daya terbaik sensor |
| AI Coach | Evaluasi lokal, ringkasan aktivitas dan berkas GPX/TCX/FIT, OpenRouter opsional dengan pratinjau tujuan dan teks per permintaan, Keychain, riwayat jawaban dan hapus lokal | Belum ada CSV/JSON, Ollama/9Router atau provider langsung lain. Jawaban live memerlukan kunci, kuota dan akses model |
| You | Profil, Progress/Aktivitas, grafik, streak, rekor jarak/laju, penghargaan, cari/filter dan grup kegiatan per bulan. Pengaturan tema, target, zona HR/daya, FTP, sensor dan suara | Parameter atlet Android (jenis kelamin, tinggi, berat, usia, FTP, HR max/istirahat, berat sepeda, bio, jenis sepeda) tersedia. Backup & restore memakai format JSON `strideway-backup` Android versi 2 untuk aktivitas, titik lintasan, rute, COT, profil, Privacy Zone dan garasi. Daftar sensor dan tempat tersimpan dari Android dipertahankan apa adanya. Rencana latihan, foto dan riwayat Coach tidak ikut. Pemulihan file iPhone di perangkat Android belum diuji di perangkat. Kalori belum dihitung. Belum ada sinkronisasi otomatis lintas OS atau pengingat energi |
| Detail aktivitas | Peta, elevasi, HR rata-rata, kecepatan rata-rata berdasarkan waktu bergerak, judul, hapus, simpan rute, ekspor GPX dan TCX. Privacy Zone memotong titik sebelum ditampilkan/diekspor | Belum ada potong rekaman, sepuluh template poster Android atau replay animasi 3D |
| Garasi | 15 jenis komponen, jarak dari aktivitas sepeda selesai sejak pemasangan, interval, servis dan penggantian | Riwayat servis disimpan lokal |
| Perangkat | Core Location, CoreBluetooth opsional untuk HR/cadence/daya dan lingkungan, SwiftData, Keychain. Sensor kedaluwarsa ditampilkan kosong | Paket BLE diuji dengan data protokol. Pairing nyata, background saat terkunci, GPS lapangan, baterai dan VoiceOver pada perangkat masih perlu diuji |
| Distribusi | Build simulator dan kompilasi Release perangkat tanpa signing dapat dibuat di Mac | Pemasangan di iPhone memerlukan development signing. TestFlight dan App Store memerlukan akses Apple dan otorisasi rilis |

### Mapbox di iPhone

Di **You → Pengaturan → Peta**, masukkan token publik Mapbox yang berawalan `pk.`, tekan **Simpan token**, lalu pilih **Mapbox Streets**, **Mapbox Outdoors**, atau **Mapbox Satelit**. Gaya juga dapat diganti dari **Peta → Lapisan peta**. Token disimpan di Keychain perangkat. Pemakaian Static Tiles API mengikuti kuota dan tagihan pemilik akun. [Kelola token Mapbox](https://account.mapbox.com/access-tokens/)

Pilihan Mapbox berlaku untuk eksplorasi, perencana rute, Rekam, dan pratinjau lintasan. Pengaturan Privacy Zone tetap memakai Apple Maps. Menghapus token saat gaya Mapbox dipilih mengembalikan pilihan ke Standar. Untuk memeriksa akses live, gunakan token sendiri, buka setiap gaya, lalu geser atau perbesar peta. Tes otomatis memeriksa format permintaan ketiga gaya, pemisahan kredensial, dan perilaku tanpa token.

## Menjalankan di Xcode

1. Di Mac, pasang Xcode 16 atau lebih baru beserta runtime simulator iOS melalui **Xcode → Settings → Components**. Pengujian proyek ini memakai Xcode 26.6 dan runtime iOS 26.5.
2. Dari akar repositori, jalankan `open ios/Strideway.xcodeproj`. Pilih skema **Strideway** dan tujuan **iPhone Simulator**, kemudian tekan **⌘R**. Xcode mengambil versi terkunci MapLibre Native 6.17.1 melalui Swift Package Manager pada build pertama. Simulator memakai signing otomatis Xcode untuk akses Keychain.
3. Buka **Rekam**, tekan **Mulai**, izinkan lokasi **Saat App Digunakan** dan aktifkan **Lokasi Tepat**. Tekan **Jeda** untuk menghentikan GPS dan jam sesi. **Lanjutkan** memulai segmen baru. **Selesai → Simpan perjalanan** mengarsipkan sesi ke Riwayat.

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

4. Akhiri dan simpan. Buka **You → Aktivitas** untuk melihat satu perjalanan dengan segmen terpisah. Untuk menguji simpan langsung setelah interupsi, ulangi langkah 1–2 lalu pilih **Selesai → Simpan perjalanan** pada layar pemulihan. Akhiri simulasi lokasi dengan `xcrun simctl location booted clear`.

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
