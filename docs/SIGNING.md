# Signing dan export IPA

Workflow membuat `GTASAPC-unsigned.ipa` di setiap build. IPA bertanda tangan hanya
dibuat jika Anda menambahkan secret berikut di **Settings → Secrets and variables →
Actions** repository. Jangan pernah menempelkan isi sertifikat ke chat, issue, atau log.

| Secret | Isi |
| --- | --- |
| `BUILD_CERTIFICATE_BASE64` | Sertifikat `.p12` (Apple Development atau Apple Distribution) dalam base64: `base64 -i cert.p12 \| pbcopy` |
| `P12_PASSWORD` | Kata sandi file `.p12` |
| `BUILD_PROVISION_PROFILE_BASE64` | Profil `.mobileprovision` untuk bundle ID `io.github.bxiidn.gtasapc` (atau wildcard), dalam base64 |
| `TEAM_ID` | Team ID Apple Developer (10 karakter) |
| `KEYCHAIN_PASSWORD` | Opsional, kata sandi keychain sementara di runner |

Lalu jalankan workflow secara manual (**Actions → iOS build → Run workflow**) dan pilih
`export_method`:

- `development`: perangkat yang terdaftar di profil development.
- `release-testing` / `ad-hoc`: perangkat yang terdaftar di profil ad hoc.
- `app-store-connect`: unggah ke TestFlight (perlu App ID dan profil App Store).

Skrip `ci/sign_and_export.sh` membuat keychain sementara, memasang profil, mengarsipkan
dengan signing manual, membuat `ExportOptions.plist` dari metode yang dipilih, lalu
menjalankan `xcodebuild -exportArchive`. Keychain dihapus di akhir job.

Catatan:

- Jalur ini belum diuji di repository ini karena belum ada secret signing. Jika gagal,
  log job menunjukkan langkah mana yang ditolak `xcodebuild`.
- Aplikasi tidak memakai entitlement JIT atau `dynamic-codesigning`. `ci/scan_ipa.sh`
  menggagalkan build jika entitlement itu muncul.
- Tidak ada jaminan penandatanganan permanen; masa berlaku mengikuti sertifikat dan profil Anda.
