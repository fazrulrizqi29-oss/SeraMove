# Audit Seluruh Folder SeraMove di `C:\Users\Heru\FlutterProjects`

- **Tanggal audit**: 2026-12-19
- **Direktori induk**: `C:\Users\Heru\FlutterProjects`
- **Mode audit**: **Read-only** — tidak ada folder, source code, atau dataset yang dihapus, dipindahkan, atau diubah.
- **Jumlah folder yang diaudit**: **8 folder** (1 proyek aktif + 6 folder backup/snapshot + 1 folder karantina hasil pembersihan sebelumnya).
- **Metode perbandingan**: Inventaris rekursif, timestamp modifikasi, dan perbandingan checksum **SHA-256** terhadap `transit_route_optimizer` (mengecualikan `build/` dan `.dart_tool/` pada proyek utama: **315 file**) serta `seramove_cleanup_quarantine_20261219-155725` (**47 file**).

---

## 1. Tabel Ringkasan Audit Folder

| Nama folder | Ukuran | Tanggal modifikasi | Status | Perbedaan dengan proyek utama | Apakah diperlukan | Rekomendasi tindakan |
|---|---:|---|---|---|---|---|
| `transit_route_optimizer` | **199,57 MB** (369 file; termasuk cache uji) | `2026-12-19 15:59:50` | **Proyek aktif** | Proyek utama berisi dataset v1.0.0, v1.1.0, v1.2.0, implementasi 14C/14D, UI `SeraMoveScreen` + legacy `MapScreen`, dan seluruh pengujian terbaru | **Ya (Wajib)** | **Dipertahankan** & dibuka langsung sebagai root workspace IDE |
| `seramove_cleanup_quarantine_20261219-155725` | **0,96 MB** (47 file) | `2026-12-19 15:57:26` | **Karantina pembersihan terbaru** | Berisi 47 file yang baru dipindahkan dari `transit_route_optimizer` (2 file `backup_trayek_20261216-101010`, 27 file `*.bak`/`*.backup-*`, 18 log audit `.txt`/`.csv` root). Satu-satunya salinan snapshot lama untuk 26 file `.bak` & 2 file `backup_trayek` karena proyek belum memakai Git | **Opsional (rollback)** | **Arsipkan** ke luar folder `FlutterProjects` atau simpan sementara sampai stabil, lalu evaluasi penghapusan setelah persetujuan |
| `seramove_pre_v120_20261219-114455` | **24,88 MB** (526 file) | `2026-12-19 04:10:42` *(file terbaru `10:56:07`)* | **Versi pengembangan sebelumnya / Backup proyek lama** | 250 file identik, **0 file non-ephemeral unik**, 234 file `ephemeral/`, 32 file di karantina. Berbeda pada 11 file `lib/*.dart` (versi pra-14C/14D sebelum integrasi v1.2.0 dynamic traffic; `lib/app.dart` **identik** SHA-256 `41F8FE48E9A8`), `pubspec.yaml`, dan 6 file `research_output/` | **Tidak (hanya rollback v1.1.0→v1.2.0)** | **Diarsipkan** (paling bernilai di antara snapshot penuh sebagai titik rollback v1.1.0 lengkap) & keluarkan dari workspace IDE |
| `seramove_code_backups` | **0,38 MB** (24 file, 12 subfolder) | `2026-12-19 12:47:03` *(subfolder `flutter_13D4C` s.d. `14F2`)* | **Backup kode parsial (snapshot per tahap)** | Berisi backup pre-edit dari tahap `13D4C`, `13D5A`, `13F`, `13H4`, `13I2`, `13J`, `14D`, `14CD`, `14CD2`, `14E1`, `14E2`, `14F2`. Mencakup snapshot historis `parity_differences.json` (12,3 KB) saat parity v1.1.0 belum bersih. Seluruh file aktifnya sudah ada di proyek utama | **Opsional (riwayat patch)** | **Arsipkan** ke luar `FlutterProjects` (ukuran sangat kecil, 0,38 MB, bernilai sebagai riwayat debug karena tidak ada Git) |
| `seramove_pre_v110_20261219-023507` | **6,76 MB** (450 file) | `2026-12-19 02:35:14` *(file terbaru `01:05:39`)* | **Versi pengembangan sebelumnya** | 185 file identik, **0 file non-ephemeral unik**, 234 file `ephemeral/`, 12 file di karantina. Berbeda pada 16 file `lib/*.dart` (versi pra-v1.1.0 state-expanded), `pubspec.yaml`, `lib/app.dart` lama (`D32952700296`), dan 4 file `research_output/` | **Tidak (superseded)** | **Dapat diarsipkan** atau **berpotensi dihapus** setelah persetujuan (sudah tergantikan oleh `seramove_pre_v120` & proyek aktif) |
| `seramove_pre_ui_20261219-003809` | **3,80 MB** (72 file) | `2026-12-19 00:38:10` *(file terbaru `00:36:26`)* | **Versi pengembangan sebelumnya** | 44 file identik, **0 file non-ephemeral unik**, 0 file `ephemeral/`, 12 file di karantina. Berbeda pada 11 file `lib/*.dart` (pra-UI & pra-v1.1.0), `pubspec.yaml`, `lib/app.dart` lama (`D32952700296`), dan 4 file `research_output/` | **Tidak (superseded)** | **Berpotensi dihapus** setelah persetujuan |
| `seramove_baseline_20261219-001007` | **5,99 MB** (398 file) | `2026-12-19 00:10:13` *(file terbaru `00:08:24`)* | **Backup proyek lama (baseline awal)** | 162 file identik, **0 file non-ephemeral unik**, 234 file `ephemeral/`, 9 file di karantina. Hanya berbeda pada `lib/app.dart` (`D32952700296`), `pubspec.yaml`, dan 2 file generate iOS (`Generated.xcconfig`, `flutter_export_environment.sh`) | **Tidak (superseded)** | **Berpotensi dihapus** setelah persetujuan (cukup arsipkan `seramove_pre_v120` + `seramove_code_backups` jika butuh riwayat) |
| `seramove_backup_20261218-235947` | **0,39 MB** (28 file) | `2026-12-18 23:59:47` *(file terbaru `2026-12-17 20:20:47`)* | **Backup proyek lama (parsial legacy)** | Snapshot parsial paling awal (hanya `assets/data/nodes.csv`, `lib/` legacy 9-lokasi, `test/widget_test.dart`, `web/`, `pubspec.*`). 17 file identik, **0 file non-ephemeral unik**, 8 file sudah di karantina. Hanya berbeda pada `lib/app.dart` (`D32952700296`), `pubspec.yaml`, dan `test/widget_test.dart` | **Tidak (superseded)** | **Berpotensi dihapus** setelah persetujuan |

> **Temuan kunci mengenai 20K+ Problems di IDE**: Keenam folder backup lama (`seramove_backup_*` s.d. `seramove_pre_v120_*` + `seramove_code_backups`) berisi **419 file `.dart` tanpa `.dart_tool/package_config.json`**, sehingga menyumbang **20.852 dari 20.854 diagnostic issues (99,99%)** ketika folder induk `C:\Users\Heru\FlutterProjects` dibuka di IDE.

---

## 2. Verifikasi Checksum SHA-256 File Penting

### A. `lib/app.dart`
| Folder | SHA-256 (12 karakter awal) | Keterangan |
|---|---|---|
| `transit_route_optimizer` | `41F8FE48E9A8` | Versi aktif (UI `SeraMoveScreen` + tombol legacy `MapScreen`) |
| `seramove_pre_v120_20261219-114455` | `41F8FE48E9A8` | **Identik** dengan proyek utama |
| `seramove_pre_v110_20261219-023507` | `D32952700296` | Versi lama (sebelum migrasi `SeraMoveScreen`) |
| `seramove_pre_ui_20261219-003809` | `D32952700296` | Identik dengan snapshot lama |
| `seramove_baseline_20261219-001007` | `D32952700296` | Identik dengan snapshot lama |
| `seramove_backup_20261218-235947` | `D32952700296` | Identik dengan snapshot lama |

### B. `assets/` (Seluruh Dataset)
- **0 file berbeda** pada `assets/` di seluruh 5 folder snapshot dibandingkan `transit_route_optimizer` (seluruh file dataset yang ada di backup lama memiliki hash **identik** dengan proyek aktif).
- Tidak ditemukan dataset JSON/CSV unik yang belum ada di proyek utama.

### C. File Unik & Riwayat di `seramove_code_backups` (24 file, 0,38 MB)
| Subfolder | Jumlah file | Ukuran | Catatan |
|---|---:|---:|---|
| `14CD_20261219-120138` | 5 | 23,95 KB | Pre-edit backup `traffic_engine.dart`, `ucs_engine.dart`, `greedy_engine.dart`, `yen_engine.dart`, `route_search_controller.dart` (semuanya sudah memiliki versi lebih baru di proyek utama) |
| `14CD2_20261219_124703` | 2 | 29,93 KB | Snapshot lama `dynamic_route_search_service_test.dart` & `dynamic_traffic_engine_test.dart` |
| `14D_20261219-115433` | 1 | 7,97 KB | Snapshot lama `route_search_controller.dart` (hash identik dengan versi di `14CD_20261219-120138`: `BDE094AB4A80`) |
| `14E1_20261219_125015` | 1 | 8,97 KB | Snapshot lama `route_geometry_service.dart` |
| `14E2_20261219_125720` | 2 | 19,33 KB | Snapshot lama `preview_seramove.dart` & `transport_map_view.dart` |
| `14F2_20261219_131411` | 2 | 12,23 KB | Snapshot lama `location_selection_panel.dart` & `transit_location.dart` |
| `flutter_13D4C_20261219-033039` | 2 | 15,06 KB | Snapshot lama `graph_geometry_resolver.dart` & test |
| `flutter_13D5A_20261219-033426` | 1 | 4,10 KB | Snapshot lama `route_geometry_service.dart` |
| `flutter_13F_20261219-034804` | 1 | 1,36 KB | Snapshot lama `traffic_engine.dart` |
| `flutter_13H4_20261219-040322` | 3 | 238,03 KB | Snapshot `python_dart_parity_v110_test.dart`, `parity_summary.json`, dan **`parity_differences.json` (12,30 KB — artefak diagnostik historis saat masih ada perbedaan paritas v1.1.0; versi aktif saat ini berukuran 0 byte)** |
| `flutter_13I2_20261219-040609` | 3 | 25,16 KB | Snapshot lama `preview_seramove.dart`, `route_search_controller.dart`, `transport_map_view.dart` |
| `flutter_13J_20261219-041405` | 1 | 2,16 KB | Snapshot lama `app.dart` (`D32952700296`) |

---

## 3. Pemeriksaan Source Code, Dataset, atau Fitur Unik yang Belum Ada di Proyek Utama

- **File non-ephemeral yang hanya ada di folder snapshot**: **0 file** di seluruh 5 folder snapshot (`seramove_backup_20261218-235947`, `seramove_baseline_20261219-001007`, `seramove_pre_ui_20261219-003809`, `seramove_pre_v110_20261219-023507`, `seramove_pre_v120_20261219-114455`).
- 223–234 file yang tidak ada di proyek utama pada `baseline`, `pre_v110`, dan `pre_v120` **seluruhnya** merupakan file otomatis di bawah `*\flutter\ephemeral\` (symlink plugin `jni`).
- **Dataset / aset unik**: **Tidak ada.** Seluruh file `assets/` di semua backup sama persis (SHA-256 identik) dengan `transit_route_optimizer`.
- **Artefak historis unik yang layak dicatat (bukan fitur aplikasi)**:
  - `seramove_code_backups\flutter_13H4_20261219-040322\parity_differences.json` (12,30 KB): catatan historis perbedaan paritas v1.1.0 sebelum diperbaiki.
  - Perbedaan kecil pada `research_output\*.json` di folder snapshot disebabkan perubahan timestamp/runtime ketika test dijalankan ulang.
  - `seramove_cleanup_quarantine_20261219-155725\` menyimpan 18 log audit historis `.txt`/`.csv` dan 27 file `*.bak` / `backup_trayek_20261216-101010` yang dipindahkan dari proyek utama.

---

## 4. Klasifikasi Akhir & Rekomendasi Tindakan

### 1. Aman Dipertahankan (di `C:\Users\Heru\FlutterProjects`)
- **`transit_route_optimizer`** (199,57 MB) — satu-satunya proyek aktif yang berisi seluruh fitur, dataset v1.0.0–v1.2.0, dan test terbaru. **Buka folder ini langsung sebagai workspace IDE.**

### 2. Dapat Diarsipkan (pindahkan ke luar `C:\Users\Heru\FlutterProjects`, mis. `D:\Archive\SeraMove\` atau `C:\Users\Heru\Backups\SeraMove\`)
- **`seramove_pre_v120_20261219-114455`** (24,88 MB) — snapshot lengkap terakhir sebelum migrasi `v1.2.0` dynamic traffic; paling berguna sebagai rollback point penuh (karena belum memakai Git).
- **`seramove_code_backups`** (0,38 MB) — sangat kecil namun menyimpan riwayat rollback per tahap (`13D4C`–`14CD2`) dan artefak historis `parity_differences.json`.
- **`seramove_cleanup_quarantine_20261219-155725`** (0,96 MB) — berisi log audit dan file `.bak` yang baru dikarantina; aman disimpan di arsip eksternal.

### 3. Berpotensi Dihapus Setelah Persetujuan Anda (0 file/fitur unik; sudah tergantikan)
- **`seramove_pre_v110_20261219-023507`** (6,76 MB) — tergantikan oleh `seramove_pre_v120` dan `transit_route_optimizer`.
- **`seramove_pre_ui_20261219-003809`** (3,80 MB) — tergantikan oleh snapshot yang lebih baru.
- **`seramove_baseline_20261219-001007`** (5,99 MB) — baseline awal sebelum UI baru dan v1.1.0; seluruh isinya sudah tercakup.
- **`seramove_backup_20261218-235947`** (0,39 MB) — backup parsial paling awal (legacy 9-lokasi); seluruh file non-ephemeralnya ada di proyek utama/karantina.

> **Total ruang di `C:\Users\Heru\FlutterProjects` yang akan dirapikan** bila kategori (2) diarsipkan ke luar dan kategori (3) dihapus setelah persetujuan: **43,16 MB dan 1.545 file** (termasuk **419 file `.dart`** yang menyebabkan **20.852 Problems** jika folder induk dibuka). Tidak ada satu pun folder yang diubah atau dihapus pada tahap audit ini.
