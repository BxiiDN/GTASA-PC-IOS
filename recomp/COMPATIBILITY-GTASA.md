# Laporan kompatibilitas: Grand Theft Auto: San Andreas (PC) → iOS

Status per judul: **NOT_STARTED** (tidak bisa dimainkan). Tanggal: 2026-12-11.

Laporan ini memisahkan hal yang sudah dibuktikan dari hal yang belum. Tidak ada klaim
bahwa GTA SA PC berjalan di iPhone.

## Yang sudah ada di build ini

| Komponen | Status | Bukti |
| --- | --- | --- |
| Launcher iOS (pustaka, impor data via Files, Main, pengaturan, simpanan, log, diagnostik) | Dibangun, belum diuji di iPhone fisik | CI `Xcode build and IPA`: Mach-O arm64, platform iOS, minos 17.0 |
| Lifter AOT x86-32 → C (`tools/x86lift`) | Bekerja untuk subset integer | Diff test 100.000 tick identik + 13 fungsi semantik × 20.196 input, dijalankan native di arm64 (runner macos-15) |
| Runtime memori tamu (`runtime/`) | Bekerja untuk fixture | Akses memori dicek batasnya, fault dilaporkan, tanpa halaman executable |
| Metal, audio, sentuh, gamepad, keyboard | Bekerja untuk fixture Neon Drift | Dikompilasi; belum ada tangkapan frame dari perangkat |
| Impor data GTA SA | Pemeriksaan keberadaan file + penyalinan bertahap | Belum diuji dengan data asli |
| Modul hasil terjemahan `gta_sa.exe` | **Tidak ada** | `gta_sa.exe` belum tersedia di lingkungan build |

## Mengapa tombol Main untuk GTA SA masih nonaktif

1. **Executable belum diaudit.** File `gta_sa.exe` milik pengguna belum tersedia di
   lingkungan kerja, jadi belum ada hash, peta fungsi, atau survei cakupan yang nyata.
   Jalankan `python3 tools/gtasa/check_install.py "<folder GTA SA>" --report recomp/gtasa-audit.json`
   di komputer yang berisi game.
2. **Cakupan instruksi.** GTA SA dikompilasi MSVC untuk x86 32-bit dan memakai x87 FPU
   serta SSE untuk matematika 3D, fisika dan animasi. `x86lift` saat ini hanya
   menerjemahkan instruksi integer. Instruksi FPU/SSE dilaporkan sebagai tidak didukung
   (lihat `tests/test_x86lift.py::test_survey_reports_unsupported_instead_of_success`).
3. **Panggilan tak langsung.** Kode C++ game memakai vtable dan pointer fungsi secara
   luas. Lifter membutuhkan tabel target yang ditemukan saat build (Ghidra/analisis
   relokasi); panggilan yang tidak dikenal berakhir dengan fault, bukan emulasi.
4. **API Windows.** Executable bergantung pada Direct3D 9 (melalui RenderWare),
   DirectInput 8, DirectSound/EAX, Win32 file, thread dan registry, serta pustaka
   pihak ketiga (misalnya dekoder Ogg Vorbis dari DLL). Setiap API harus punya adaptor
   native: D3D9 → Metal (state, shader, tekstur), DirectSound → AVAudioEngine,
   DirectInput → GameController/UIKit. Belum ada yang ditulis untuk GTA SA.
5. **Versi dan proteksi.** Rilis PC yang berbeda (1.0, 1.01, Steam/Rockstar Launcher)
   punya executable berbeda dan sebagian memakai proteksi salin. Proyek ini tidak
   melewati DRM. Audit harus dilakukan pada build yang dimiliki secara sah, apa adanya.

## Jalur yang realistis

- **Jalur A, lifting langsung `gta_sa.exe`:** perlu x87/SSE di lifter, pemulihan
  target vtable, adaptor D3D9/RenderWare ke Metal dan semua adaptor Win32. Ini pekerjaan
  besar (ribuan fungsi) dan harus diverifikasi per subsistem dengan uji diferensial
  terhadap game asli di Windows.
- **Jalur B, sumber hasil rekonstruksi:** proyek komunitas `gta-reversed` sedang
  menulis ulang fungsi GTA SA 1.0 US, tetapi menurut README-nya hasil build masih berupa
  DLL yang disuntikkan ke `gta_sa.exe` asli (sekitar 50–60% kode). Belum ada executable
  mandiri yang bisa dikompilasi untuk iOS, dan status hukumnya perlu dinilai sendiri.
  Proyek serupa untuk GTA III/VC (re3/reVC) pernah diturunkan lewat DMCA.
- **Jalur resmi:** Rockstar sudah merilis San Andreas untuk iOS. Jika tujuannya
  bermain di iPhone, versi resmi adalah satu-satunya jalur yang sudah terbukti.

## Kriteria agar status naik

| Status berikutnya | Syarat yang harus dibuktikan |
| --- | --- |
| AUDITED | `check_install.py` dijalankan pada `gta_sa.exe` asli: hash, impor, survei cakupan tersimpan di `recomp/gtasa-audit.json` |
| AOT_PARTIAL | Subset fungsi (misalnya matematika vektor, parser file `.dat`/`.ide`) diterjemahkan dan diff test lulus terhadap keluaran game asli |
| FIRST_FRAME | Modul GTA SA dikompilasi ke IPA dan menggambar frame pertama lewat Metal di iPhone fisik (tangkapan frame + log) |
| MENU / GAMEPLAY | Rekaman sesi di iPhone fisik dengan model, versi iOS, versi game, log dan durasi tercatat |

Sampai salah satu syarat di atas terbukti, launcher tetap menampilkan GTA SA sebagai
"Belum bisa dimainkan".
