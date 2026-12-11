# GTASA PC (RecompiOS)

Launcher iOS native untuk menjalankan game Windows yang sudah **diterjemahkan
ahead-of-time** dari x86 ke ARM64, dengan target utama iPhone. Tanpa emulator,
Wine, Box64, FEX, JIT, VM, jailbreak atau streaming.

> **Status jujur:** Grand Theft Auto: San Andreas PC **belum bisa dimainkan**.
> Aplikasi, pipeline penerjemah dan semua backend iOS sudah dibangun dan diuji pada
> fixture orisinal (Neon Drift). Modul hasil terjemahan `gta_sa.exe` belum ada.
> Rinciannya di [recomp/COMPATIBILITY-GTASA.md](recomp/COMPATIBILITY-GTASA.md).

## Isi repository

| Folder | Isi |
| --- | --- |
| `ios/` | Aplikasi SwiftUI: pustaka game, impor data via Files, tombol Main, pengaturan grafis/FPS/resolusi/kontrol, simpanan, log diagnostik; renderer Metal, audio AVAudioEngine, kontrol sentuh, gamepad Bluetooth dan keyboard |
| `tools/x86lift/` | Penerjemah AOT x86-32 PE → C portabel (capstone). Tidak ada yang dijalankan di perangkat selain hasil kompilasi Apple clang |
| `runtime/` | Runtime tamu: memori 16 MiB yang dicek batasnya, ABI cdecl, fault yang dilaporkan |
| `generated/` | Kode C hasil lifter (diverifikasi CI agar sama persis dengan keluaran lifter) |
| `fixtures/` | Sumber dan DLL Windows 32-bit orisinal untuk uji pipeline |
| `tests/` | Uji unit lifter, diff test native vs terjemahan, uji semantik instruksi |
| `tools/gtasa/` | Audit instalasi GTA SA milik pengguna (hanya membaca) dan spesifikasi data |
| `ci/` | Pemeriksaan IPA dan skrip signing resmi |
| `recomp/` | `STATE.md` dan laporan kompatibilitas |

## Cara kerja pipeline

```
neondrift.c ──clang i686-windows──▶ neondrift.dll (PE32)
                                       │  x86lift (di komputer build)
                                       ▼
                     generated/neondrift/*.c  (.text diterjemahkan, data disalin)
                                       │  Apple clang, arm64-apple-ios
                                       ▼
                     GTASAPC.app ── Metal / AVAudioEngine / GameController
```

Bagian executable PE tidak pernah dikemas ke aplikasi. File yang diimpor pengguna
diperlakukan sebagai data: `.exe`, `.dll`, `.asi` dan skrip dilewati saat impor.

## Hasil uji yang sudah tercatat (CI, runner macOS arm64)

- 19 uji unit Python lulus, termasuk pemeriksaan bahwa `generated/` sama dengan keluaran lifter.
- Diff test Neon Drift: 5 seed × 20.000 tick, state dan draw list identik byte demi byte
  antara build native dan hasil terjemahan x86 yang berjalan native di arm64.
- Uji semantik: 13 fungsi (aritmetika 64-bit lewat adc/sbb, mul/imul, div/idiv,
  shift/rotate, shld/shrd, perbandingan, operasi 8/16-bit, loop memori) × 20.196 input.
- Kecepatan fixture di Apple Silicon: sekitar 2,9× lebih lambat dari build native
  (414 vs 143 ns per tick). Belum dioptimalkan.
- Xcode 16.4, iOS SDK 18.5: arsip Release untuk `generic/platform=iOS`, executable
  Mach-O arm64, platform iOS, minimum iOS 17.0.

- iOS Simulator (iPhone 16 Pro Max, iOS 18.5) lewat XCUITest: pustaka tampil, tombol Main
  GTA SA nonaktif, Neon Drift berjalan dengan modul hasil terjemahan (≈555 tick, 20 quad per
  frame, sekitar 60 FPS, skor naik saat tombol tembak ditahan), menu jeda dan keluar berfungsi.
  Screenshot dan catatan ada di branch [`ci-evidence`](../../tree/ci-evidence). Ini bukti simulator,
  bukan bukti perangkat.

Yang **belum** tercatat: instalasi dan jalannya aplikasi di iPhone fisik.

## Build

Semua build dilakukan oleh GitHub Actions (`.github/workflows/ios.yml`) di macOS:

1. `recomp-tests`: uji lifter dan diff test di arm64, kompilasi modul untuk `arm64-apple-ios`.
2. `ios`: XcodeGen → `xcodebuild archive` → `GTASAPC-unsigned.ipa` + pemeriksaan isi IPA.
3. Export bertanda tangan hanya jika secret signing Anda tersedia (lihat [docs/SIGNING.md](docs/SIGNING.md)).
4. `release`: membuat GitHub Release berisi IPA dan laporan uji, setelah semua job hijau.
   Cara memicu dari situs GitHub (bisa dari ponsel): **Actions → iOS build → Run workflow**,
   isi `release_tag` dengan `v0.1.0`, lalu **Run workflow**. Push tag `v*` juga memicu rilis.

## Memasang di iPhone

IPA tanpa tanda tangan tidak bisa dipasang langsung. Pilihan yang sah:

- **Akun Apple Developer**: isi secret signing (docs/SIGNING.md), jalankan workflow,
  unduh IPA hasil export *development* atau *ad-hoc* untuk perangkat yang terdaftar.
- **Apple ID gratis**: tanda tangani ulang `GTASAPC-unsigned.ipa` dengan Apple ID Anda
  sendiri lewat Xcode di Mac atau alat sideload yang memakai sertifikat pengembangan Anda
  (berlaku 7 hari, sesuai aturan Apple).

## Menambahkan data GTA SA

1. Salin folder instalasi GTA SA PC milik Anda ke iCloud Drive atau drive USB.
2. Di aplikasi: Pustaka → Grand Theft Auto: San Andreas → *Impor dari Files*.
3. Aplikasi memeriksa file wajib (`models/gta3.img`, `data/gta.dat`, `text/american.gxt`,
   folder `audio/…`), menolak symlink dan jalur tidak aman, melewati executable, menyalin
   ke folder sementara, lalu baru mengaktifkan data setelah verifikasi ukuran.
4. Simpanan PC (`GTASAsf1.b` … `GTASAsf8.b`) bisa diimpor di layar Simpanan.

Data dan simpanan tetap di perangkat. Tidak ada telemetri.

## Lisensi dan hak

Kode di repository ini orisinal. Repository tidak berisi kode, aset, atau executable
Rockstar Games. Grand Theft Auto dan San Andreas adalah merek dagang Take-Two Interactive.
Gunakan hanya salinan game yang Anda miliki secara sah.
