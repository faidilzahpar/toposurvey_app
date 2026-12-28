# 🏔️ TopoSurvey BLE v2 — Survei Topografi Multi-HP (Android & iOS)

Aplikasi survei topografi lintas platform (**Android & iOS**) menggunakan **Pure BLE Beacon (Kode Sesi 4 Digit)**, **Trilaterasi / Bilaterasi**, dan **Barometer / GPS Altimetri** untuk mengukur koordinat permukaan tanah `(X, Y, Z)` serta membentuk peta kontur.

---

## 🎯 Arsitektur v2 (Minimalis & Lintas Android ↔ iOS)

- **Tanpa Wi-Fi Hotspot & Tanpa Input MAC Manual:**
  - HP Base (Android maupun iOS) memancarkan **BLE Beacon Native** menggunakan **128-bit Service UUID terstruktur** (`70500000-SSSS-000R-8000-00805f9b34fb`) yang mengkodekan **Kode Sesi 4 digit (`SSSS`)** dan **Identitas Base (`A/B/C`)**.
  - Otomatis **membuang 100% sinyal HP asing** di sekitar dan bebas dari masalah MAC Randomization Android/iOS.
- **Dukungan 4 HP (Trilaterasi Penuh) & 3 HP (Bilaterasi 1-Sisi):**
  - **Ideal (4 HP):** 3 HP diam sebagai **Base A, B, C** membentuk **segitiga** + 1 HP **Rover** dibawa jalan.
  - **Minimal (3 HP):** 2 HP diam sebagai **Base A, B** + 1 HP **Rover** berjalan di satu sisi depan garis patok A–B.
- **Input Jarak Meteran Segitiga:** Cukup ukur jarak antar HP Base pakai meteran gulung (`dAB`, `dAC`, `dBC`) — aplikasi otomatis menghitung koordinat eksak segitiga tanpa kalkulator trigonometri.
- **Elevasi Ketinggian (Z) 3-Tingkat:**
  1. **Barometer Diferensial** (bila Base Android & Rover sama-sama punya barometer).
  2. **Barometer Relatif** (sangat presisi di iPhone Rover — cukup tekan **Set Nol Z di Patok A** sebelum mulai jalan).
  3. **GPS Altitude Fallback** (otomatis untuk HP tanpa sensor barometer).
- **Penyimpanan Lokal Otomatis & Ekspor CSV:** Data titik survei tersimpan permanen di perangkat dan bisa diekspor langsung ke file `.csv` (Excel / Google Sheets).

---

## 🛠️ GitHub Actions CI/CD (APK Android & IPA Sideloadly iOS)

Workflow di [`.github/workflows/build-and-release.yml`](.github/workflows/build-and-release.yml) otomatis menjalankan:
1. `flutter analyze` dan `flutter test`
2. Build **Android Release APK** (`Universal`, `arm64-v8a`, `armeabi-v7a`)
3. Build **iOS Unsigned `.ipa`** siap pasang lewat **Sideloadly / AltStore**
4. Publikasi ke **GitHub Releases**
