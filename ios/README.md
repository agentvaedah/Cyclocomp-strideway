# Strideway Rekam untuk iPhone

Prototipe native untuk iPhone dengan iOS 17 atau lebih baru. Tab **Rekam** menampilkan lintasan, kecepatan, jarak, durasi aktif dan waktu bergerak. Tab **Riwayat** membuka perjalanan yang sudah disimpan beserta lintasannya. Core Location menyediakan posisi, MapKit menampilkan peta, dan SwiftData menyimpan rekaman di perangkat. Perekaman dan pembacaan data perjalanan berfungsi offline. Ketersediaan peta dasar Apple bergantung pada jaringan atau cache peta.

## Menjalankan di Xcode

1. Di Mac, pasang Xcode 16 atau lebih baru beserta runtime simulator iOS melalui **Xcode → Settings → Components**. Pengujian proyek ini memakai Xcode 26.6 dan runtime iOS 26.5.
2. Dari akar repositori, jalankan `open ios/Strideway.xcodeproj`. Pilih skema **Strideway** dan tujuan **iPhone Simulator**, kemudian tekan **⌘R**. Simulator bisa dijalankan tanpa akun Apple, profil provisioning, atau API key.
3. Tekan **Mulai merekam**, izinkan lokasi **Saat App Digunakan** dan aktifkan **Lokasi Tepat**. Tekan **Jeda** untuk menghentikan GPS dan jam sesi. **Lanjutkan** memulai segmen baru. **Selesai → Simpan perjalanan** mengarsipkan sesi ke Riwayat.

## Mencoba GPS dan pemulihan

Jalankan dengan satu iPhone Simulator aktif, lalu masukkan rute berikut di Terminal. Jika ada beberapa simulator aktif, ganti `booted` dengan UDID tujuan dari `xcrun simctl list devices booted`.

```sh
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

4. Akhiri dan simpan. Buka **Riwayat** untuk melihat satu perjalanan dengan segmen terpisah. Untuk menguji simpan langsung setelah interupsi, ulangi langkah 1–2 lalu pilih **Selesai → Simpan perjalanan** pada layar pemulihan. Akhiri simulasi lokasi dengan `xcrun simctl location booted clear`.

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

Untuk menjalankan dari Xcode pada iPhone fisik, aktifkan Developer Mode, pasangkan perangkat ke Mac, pilih team milik Anda di **Signing & Capabilities** dan sesuaikan bundle identifier jika diperlukan. Uji penerimaan GPS di luar ruangan, perekaman dengan layar terkunci, pencabutan izin, hemat daya dan dampak baterai pada perangkat. Proyek ini hanya mencakup prototipe lokal.
