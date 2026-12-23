# Laporan Pembersihan & Optimasi Workspace Proyek SeraMove

- **Tanggal**: 2026-12-19
- **Lokasi proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Status Git**: Bukan repositori Git (`.git` tidak ada) — karena itu seluruh file backup/log historis **dipindahkan ke folder karantina**, bukan dihapus permanen.
- **Folder karantina**: `C:\Users\Heru\FlutterProjects\seramove_cleanup_quarantine_20261219-155725`

---

## 1. Ringkasan Ukuran Sebelum & Sesudah

| Tahap | Jumlah File | Ukuran Total | Perubahan vs Awal |
|---|---:|---:|---:|
| Sebelum pembersihan | 880 | **520,26 MB** (545.532.656 bytes) | — |
| Setelah karantina + `flutter clean` | 299 | **101,67 MB** | **-418,59 MB (-80,5%)**, -581 file |
| Setelah validasi (`flutter pub get` + `flutter test`) | 368 | **199,56 MB** | **-320,70 MB (-61,6%)**, -512 file |

> **Catatan**: Selisih antara `101,67 MB` dan `199,56 MB` berasal dari cache uji baru yang dibuat otomatis oleh `flutter test` (`build/unit_test_assets/`, `build/test_cache/`, `.dart_tool/`). Output lama yang sudah tidak terpakai seperti `build/preview_v120/` (74,40 MB), `build/web/` (56,51 MB), `build/flutter_assets/` (37,37 MB), serta duplikat `hook.dill` (3 × 10,67 MB) sudah bersih.

---

## 2. Folder & File Terbesar Sebelum Pembersihan

### Folder Terbesar (Sebelum Pembersihan)

| Folder | Jumlah File | Ukuran (MB) |
|---|---:|---:|
| `build/` | 208 | 307,55 |
| `.dart_tool/` | 312 | 110,07 |
| `test/` (`test/fixtures/` = 65,30 MB) | 74 | 65,63 |
| `assets/` | 27 | 34,25 |
| `research_output/` | 26 | 0,97 |
| `lib/` | 59 | 0,56 |

### File Terbesar (Sebelum Pembersihan)

| Ukuran (MB) | Path | Status |
|---:|---|---|
| 52,119 | `build\33e6bff9ca1b4d57ca658f601197011d.cache.dill.track.dill` | **Dihapus** (cache build, regenerable) |
| 50,970 | `build\test_cache\build\35f7207ec3804874317b37f2fa395041.cache.dill.track.dill` | **Dihapus** (dibuat ulang saat `flutter test`) |
| 39,470 | `test\fixtures\python_reference_v120\dynamic_traffic_time_results_v120.json` | **Dipertahankan** (parity fixture) |
| 33,884 | `.dart_tool\flutter_build\9f79a0f9e650600685132cb3421382cf\app.dill` | **Dihapus** (cache build) |
| 33,709 | `.dart_tool\flutter_build\81ad80e884d89ef7baa79da79d752d1e\app.dill` | **Dihapus** (cache build) |
| 21,476 | `test\fixtures\python_reference_v120\distance_fare_regression_results_v120.json` | **Dipertahankan** (parity fixture) |
| 10,670 | `.dart_tool\hooks_runner\objective_c\*\hook.dill` (×3 identik, SHA-256 `2888AD7CABD6CD3D...`) | **Dihapus** (cache hook duplikat) |
| 8,012 | `assets\data_v1_2_0\transport_edge_geometries.json` (identik SHA-256 di `data_v1_1_0`) | **Dipertahankan** (dipakai runtime & test v1.1.0/v1.2.0) |
| 4,916 | `assets\data_v1_2_0\transport_graph_edges.json` (identik SHA-256 di `data_v1_1_0`) | **Dipertahankan** (dipakai runtime & test v1.1.0/v1.2.0) |
| 2,531 | `assets\data_v1_2_0\traffic_od_index.json` | **Dipertahankan** (dataset v1.2.0) |
| 2,483 | `assets\data\transport_graph_edges.json` | **Dipertahankan** (dataset v1.0.0 / legacy test) |
| 2,243 | `assets\data_v1_2_0\traffic_corridor_index.json` | **Dipertahankan** (dataset v1.2.0) |

---

## 3. Item yang Dihapus (Regenerable via `flutter clean`)

Seluruh item di bawah ini diverifikasi sebagai hasil build / cache otomatis yang aman dibuat ulang:

- `build/` — **307,55 MB** (208 file, termasuk `preview_v120/` 74,40 MB, `web/` 56,51 MB, `flutter_assets/` 37,37 MB, `unit_test_assets/` 36,19 MB, `test_cache/` 50,97 MB, cache `.dill` 52,12 MB)
- `.dart_tool/` — **110,07 MB** (312 file, termasuk `flutter_build/` 74,85 MB, `hooks_runner/` 32,06 MB, `chrome-device/` 3,14 MB)
- `.flutter-plugins-dependencies` — **0,004 MB** (1 file)
- Platform `ephemeral/` dan file generate Flutter (`Generated.xcconfig`, `flutter_export_environment.sh`)
- `backups/` — folder kosong (0 file, 0 bytes)

**Total dibebaskan oleh `flutter clean`**: **~417,63 MB**.

---

## 4. Item yang Dipindahkan ke Karantina (Tidak Dihapus Permanen)

Seluruh **47 file (978,11 KB)** berikut diverifikasi memiliki **0 referensi** di `lib/`, `test/`, `pubspec.yaml`, dan `analysis_options.yaml`, lalu dipindahkan dengan struktur path asli terjaga ke:

`C:\Users\Heru\FlutterProjects\seramove_cleanup_quarantine_20261219-155725`

### A. Folder `backup_trayek_20261216-101010/` (2 file, 23,35 KB)
Berisi snapshot lama `road_geometries.dart` dan `route_engine.dart` (hash berbeda dari file aktif saat ini di `lib/algorithms/`):
- `backup_trayek_20261216-101010\road_geometries.dart` (11.524 bytes)
- `backup_trayek_20261216-101010\route_engine.dart` (12.388 bytes)

### B. File `.bak` dan `.backup-*` (27 file, 289,91 KB)
1 file **100% byte-identik** dengan file aktif (`EF7D3F6513A0`), dan 26 file merupakan snapshot historis berbeda dari versi aktif:
- `lib\algorithms\route_engine.dart.backup-20261216-114111` (12.152 bytes)
- `lib\algorithms\route_engine.dart.backup-20261216-122304` (12.196 bytes)
- `lib\preview_seramove.dart.20261219-010420.bak` (4.996 bytes)
- `lib\screens\map_screen.dart.backup-20261216-122304` (54.156 bytes)
- `lib\screens\seramove_screen.dart.14G10.bak` (14.893 bytes)
- `lib\screens\seramove_screen.dart.20261219-135553.bak` (14.898 bytes)
- `lib\transport\algorithms\greedy_engine.dart.20261219-002653.bak` (3.451 bytes)
- `lib\transport\algorithms\ucs_engine.dart.20261219-002653.bak` (3.491 bytes)
- `lib\transport\models\graph_edge.dart.20261219-030040.bak` (2.735 bytes)
- `lib\transport\models\graph_node.dart.20261219-025830.bak` (1.180 bytes)
- `lib\transport\models\traffic_scenario.dart.20261219-030536.bak` (1.309 bytes)
- `lib\transport\models\transit_location.dart.20261219-025511.bak` (1.142 bytes)
- `lib\transport\models\transport_config.dart.20261219-030208.bak` (2.012 bytes)
- `lib\transport\repositories\graph_repository.dart.20261219-030835.bak` (8.592 bytes)
- `lib\transport\widgets\location_selection_panel.dart.20261219-004845.bak` (9.943 bytes)
- `lib\transport\widgets\transport_map_view.dart.20261219-010244.bak` (11.957 bytes)
- `lib\widgets\calculation_table_panel.dart.backup-20261216-122304` (14.321 bytes)
- `lib\widgets\calculation_table_panel.dart.backup-20261216-123739` (14.354 bytes)
- `lib\widgets\transit_map_view.dart.backup-20261216-105251` (30.630 bytes)
- `lib\widgets\transit_map_view.dart.backup-20261216-123739` (30.840 bytes)
- `pubspec.yaml.20261219-025331.bak` (4.063 bytes)
- `pubspec.yaml.bak` (4.031 bytes)
- `test\graph_repository_test.dart.20261219-001456.bak` (6.336 bytes)
- `test\python_dart_parity_v120_greedy_test.dart.14G34C.bak` (10.499 bytes — **byte-identik** dengan file aktif)
- `test\transit_location_v110_test.dart.20261219-025624.bak` (4.295 bytes)
- `test\widget_test.dart.20261219-000718.bak` (8.148 bytes)
- `test\widget_test.dart.backup-20261216-123739` (10.244 bytes)

### C. Log Audit Historis di Root (18 file, 664,85 KB)
- `14G23B_API_AUDIT.txt`, `14G24_RUNTIME_TEST.txt`, `14G25_FULL_REGRESSION.txt`, `14G26_STATIC_ANALYSIS.txt`, `14G28_DATASET_RUNTIME_AUDIT.txt`, `14G29_MAIN_RUNTIME_AUDIT.txt`, `14G30_DYNAMIC_SERVICE_AUDIT.txt`, `14G31_DYNAMIC_RUNTIME_TEST.txt`, `14G32B_FIXTURE_AUDIT.txt`, `14G32C_DYNAMIC_SEARCH_SOURCE.txt`, `14G33A_UCS_ENGINE_AUDIT.txt`, `14G34B_GREEDY_MODEL_AUDIT.txt`
- `diagnostic_13D4.txt`, `geometry_attribute_mismatches.csv`, `geometry_audit_13D1.txt`, `map_integration_13I.txt`, `parity_error_13H.txt`, `production_integration_13J.txt`

---

## 5. Item yang Wajib Dipertahankan (Tidak Diubah)

- Seluruh source code `.dart` di `lib/` (termasuk `road_geometries.dart`, `route_engine.dart`, `ucs_engine.dart`, `greedy_engine.dart`, `yen_engine.dart`, `traffic_engine.dart`, `dynamic_route_search_service.dart`, `graph_repository.dart`, `geometry_repository.dart`, `route_search_controller.dart`, serta seluruh widget/screen).
- Seluruh dataset di `assets/data/` (2,75 MB), `assets/data_v1_1_0/` (13,36 MB), dan `assets/data_v1_2_0/` (18,14 MB).
  - *Catatan duplikasi*: walaupun `transport_edge_geometries.json` (8,01 MB), `transport_graph_edges.json` (4,92 MB), dan `traffic_scenarios.json` (0,004 MB) **100% byte-identik** antara `v1.1.0` dan `v1.2.0`, ketiganya tetap dipertahankan karena dirujuk oleh suite pengujian versi masing-masing.
- Seluruh `test/` dan `test/fixtures/` (65,30 MB).
- `research_output/` (0,97 MB — sebagian ditulis ulang oleh `tearDownAll` test).
- `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.gitignore`, `.metadata`, `README.md`, konfigurasi `android/`, `ios/`, `web/`, `windows/`, `macos/`, `linux/`.
- `SERAMOVE_PERFORMANCE_AUDIT.md`.
- 6 folder backup sibling `C:\Users\Heru\FlutterProjects\seramove_*` (berada di luar direktori proyek ini; tidak disentuh).

---

## 6. Optimasi Workspace Antigravity / VS Code

Saat audit dilakukan, **folder induk `C:\Users\Heru\FlutterProjects` sedang terbuka sebagai workspace**, sehingga Dart Analysis Server memindai 6 folder backup sibling tanpa `.dart_tool/package_config.json` dan menghasilkan **20.852 dari 20.854 Problems (99,99%)**.

Belum ditemukan file `.vscode/settings.json` di proyek maupun di folder induk.

### Langkah Paling Efektif
Tutup folder `C:\Users\Heru\FlutterProjects`, lalu **buka langsung**:

`C:\Users\Heru\FlutterProjects\transit_route_optimizer`

### Rekomendasi `.vscode/settings.json` (opsional, di dalam `transit_route_optimizer/.vscode/`)
```json
{
  "files.exclude": {
    "**/.dart_tool": true,
    "**/build": true
  },
  "files.watcherExclude": {
    "**/.dart_tool/**": true,
    "**/build/**": true,
    "**/test/fixtures/**": true
  },
  "search.exclude": {
    "**/.dart_tool": true,
    "**/build": true,
    "**/test/fixtures": true,
    "**/research_output": true
  },
  "dart.analysisExcludedFolders": [
    "build",
    ".dart_tool"
  ]
}
```

### Rekomendasi tambahan `.gitignore` (jika nanti mengaktifkan Git)
File `.gitignore` yang ada sudah mengecualikan `.dart_tool/`, `/build/`, `.flutter-plugins-dependencies`, dan `.widget_preview/`. Jika suatu saat repositori Git diinisialisasi, pertimbangkan menambahkan:
```gitignore
*.bak
*.backup-*
seramove_cleanup_quarantine_*/
```
*(Konfigurasi `.gitignore` dan `.vscode/settings.json` belum diubah sesuai instruksi.)*

---

## 7. Validasi Setelah Pembersihan

| Pemeriksaan | Hasil |
|---|---|
| `flutter pub get` | **PASS** (exit code 0) |
| `flutter analyze` | **PASS (0 error)** — 2 warning pre-existing `unused_import` pada `test/python_dart_parity_v120_greedy_test.dart:8` dan `test/python_dart_parity_v120_ucs_test.dart:8` |
| Dataset integrity (`graph_repository_test.dart`, `graph_repository_v110_test.dart`, `geometry_repository_test.dart`, `dynamic_traffic_repository_test.dart`) + `python_dart_parity_v120_ucs_test.dart` + `dynamic_traffic_engine_test.dart` + `dynamic_route_search_service_test.dart` + `widget_test.dart` | **PASS — 205/205 lulus** |

> **Catatan kesehatan proyek secara keseluruhan**: Uji paritas UCS v1.2.0 lulus 100%, namun file luar lingkup pembersihan `test/python_dart_parity_v120_greedy_test.dart` (tidak dijalankan dalam daftar di atas dan tidak diubah) diketahui dari regresi sebelumnya masih memiliki 1 kegagalan karena baris 133 memfilter `row['algorithm'] == 'UCS'` alih-alih `'Greedy'`.

---

## 8. Potensi Risiko Pembersihan

- **Sangat rendah**: `build/`, `.dart_tool/`, dan `.flutter-plugins-dependencies` 100% dapat dibuat ulang oleh Flutter (`flutter pub get` / `flutter test` / `flutter build`).
- **Rendah (dapat dipulihkan 100%)**: Karena proyek belum menggunakan Git, 47 file backup & log audit **tidak dihapus permanen** melainkan dipindahkan ke `C:\Users\Heru\FlutterProjects\seramove_cleanup_quarantine_20261219-155725`. Jika di kemudian hari Anda membutuhkan snapshot lama tersebut, cukup salin kembali dari folder karantina.
- **Tindakan lanjut opsional**: Setelah proyek dipastikan stabil dalam beberapa hari, Anda dapat menghapus folder karantina tersebut secara manual untuk membebaskan ~0,96 MB tambahan.
