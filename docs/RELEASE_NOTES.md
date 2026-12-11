## GTASA PC 0.1.0 (pratinjau pipeline)

**GTA San Andreas PC belum bisa dimainkan di rilis ini.** Tombol Main untuk GTA SA
sengaja dinonaktifkan karena belum ada modul hasil terjemahan `gta_sa.exe`.
Lihat `recomp/COMPATIBILITY-GTASA.md`.

### Isi rilis
- `GTASAPC-unsigned.ipa`: build Release untuk iPhone/iPad (arm64, iOS 17+), **tanpa tanda tangan**.
  Harus ditandatangani dengan sertifikat Apple Anda sendiri sebelum dipasang (lihat `docs/SIGNING.md`).
- `GTASAPC-unsigned.ipa.sha256`, `ipa-audit.json`: hash dan pemeriksaan struktur Mach-O.
- `difftest.txt`, `lift-report.json`: hasil uji penerjemah x86 → ARM64 dari CI.

### Sudah berfungsi (diuji di CI)
- Launcher: pustaka, impor data via Files (validasi, staging, verifikasi), pengaturan grafis/FPS/resolusi/kontrol/audio, simpanan dengan backup, log dan diagnostik.
- Fixture Neon Drift: game orisinal dari DLL Windows 32-bit yang diterjemahkan AOT ke C dan dikompilasi untuk arm64. Renderer Metal, audio AVAudioEngine, kontrol sentuh, gamepad Bluetooth dan keyboard.
- Diff test di Apple Silicon: 100.000 tick identik dengan build native; 13 fungsi semantik instruksi lulus.

- iOS Simulator (XCUITest): Neon Drift berjalan dengan modul terjemahan, Metal menggambar, kontrol sentuh dan menu jeda berfungsi. Screenshot di branch `ci-evidence`.

### Belum diverifikasi
- Instalasi dan jalannya aplikasi di iPhone fisik (belum ada log perangkat).
- Export IPA bertanda tangan (belum ada secret signing di repository).
