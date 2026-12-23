# Audit dan Optimasi Performa Proyek SeraMove Flutter

- **Tanggal audit**: 2026-12-19
- **Lokasi proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Workspace induk yang terbuka di IDE**: `C:\Users\Heru\FlutterProjects`
- **Mode audit**: **Read-only** (tidak ada file, folder, kode, konfigurasi, atau dataset yang diubah atau dihapus)

---

## Ringkasan Eksekutif

1. **Penyebab utama 18K+ Problems & IDE sangat berat**: Folder induk `C:\Users\Heru\FlutterProjects` terbuka di IDE dan memuat **6 folder backup sibling** berisi **419 file `.dart`** tanpa `.dart_tool/package_config.json`. Hasil pengukuran `dart analyze` menunjukkan **20.852 dari 20.854 total masalah (99,99%)** berasal dari folder backup sibling tersebut, sedangkan proyek utama `transit_route_optimizer` hanya memiliki **2 warning `unused_import`**.
2. **Penyebab ukuran proyek membengkak (520,23 MB / 0,508 GB)**:
   - `build/`: **307,55 MB (59,1%)** — cache kompilasi `.dill`, `preview_v120`, `web`, dan duplikasi aset ke 4 folder output.
   - `.dart_tool/`: **110,07 MB (21,2%)** — termasuk dua `app.dill` (~33,8 MB) dan tiga salinan byte-identik `hook.dill` (3 × 10,67 MB).
   - `test/fixtures/`: **65,30 MB (12,6%)** — didominasi dua JSON referensi v1.2.0 (`39,47 MB` + `21,48 MB`).
   - `assets/`: **34,25 MB (6,6%)** — termasuk **12,93 MB file JSON yang 100% byte-identik** antara `data_v1_1_0` dan `data_v1_2_0`, lalu seluruh 34,25 MB ini dibundel di `pubspec.yaml` dan digandakan ke semua folder `build/`.
3. **Bottleneck runtime aplikasi utama**:
   - Startup membaca dan melakukan `jsonDecode` **~18,1 MB JSON secara sinkron di main isolate** (`transport_edge_geometries.json` 8,01 MB, `transport_graph_edges.json` 4,92 MB, `traffic_od_index.json` 2,53 MB, `traffic_corridor_index.json` 2,24 MB, `transport_graph_nodes.json` 0,38 MB), ditambah validasi penuh `GraphGeometryResolver` untuk 4.634 edge dan 4.400 record geometri.
   - `SeraMoveScreen`, `TransportMapView`, dan `LocationSelectionPanel` semuanya berlangganan ke `RouteSearchController` yang sama sehingga setiap `notifyListeners()` memicu **rebuild berlapis (triple rebuild)**, termasuk pembuatan ulang `Polyline`, `StrokePattern.dashed`, dan perhitungan ulang `_visibleDynamicTraffic`.
   - Pencarian rute (`UcsEngine`, `GreedyEngine`, `YenEngine`, `ParetoFilter`) dijalankan **di main isolate** setelah `await Future.delayed(Duration.zero)`.
4. **Catatan penting temuan di kode aktif**:
   - [seramove_screen.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/screens/seramove_screen.dart#L18-L20) dan [preview_seramove.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/preview_seramove.dart#L45) saat ini **sudah mengarah ke `assets/data_v1_2_0`**, bukan `assets/data` (sementara default constructor `RouteSearchController` masih `assets/data`).
   - `lib/algorithms/road_geometries.dart` **hanya 836 baris (32,56 KB)** dan masih dipakai oleh halaman legacy [map_screen.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/screens/map_screen.dart) melalui [transit_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/widgets/transit_map_view.dart#L7). File ini **bukan** penyebab utama IDE berat atau RAM tinggi.

---

## A. Audit Struktur Folder

Total di dalam `transit_route_optimizer`: **879 file, 520,23 MB (0,508 GB)**.

| Kategori | Folder / File | Jumlah File | Ukuran (MB) | Catatan |
|---|---|---:|---:|---|
| 1. Wajib menjalankan aplikasi | `lib/` | 59 | 0,56 | Berisi source aktif **dan** 17 file `.bak`/`.backup` (lihat Bagian B) |
| 1. Wajib menjalankan aplikasi | `assets/` | 27 | 34,25 | Ketiga versi (`data`, `data_v1_1_0`, `data_v1_2_0`) terdaftar di `pubspec.yaml` |
| 1. Wajib menjalankan aplikasi | `pubspec.yaml`, `pubspec.lock` | 2 | 0,02 | Konfigurasi & lockfile dependensi |
| 2. Wajib untuk development | `test/` | 74 | 65,63 | Termasuk `test/fixtures/` sebesar 65,30 MB dan 4 file `.bak`/`.backup` |
| 2. Wajib untuk development | `analysis_options.yaml`, `.gitignore`, `.metadata`, `README.md`, `transit_route_optimizer.iml` | 5 | 0,005 | Konfigurasi linter, VCS, dan proyek |
| 2. Wajib untuk development | `android/`, `ios/`, `web/`, `windows/`, `macos/`, `linux/` | 137 | 0,54 | Target platform Flutter |
| 3. Cache / build (dapat dibuat ulang) | `build/` | 208 | 307,55 | Hasil kompilasi, cache `.dill`, `preview_v120`, `web`, salinan aset |
| 3. Cache / build (dapat dibuat ulang) | `.dart_tool/` | 312 | 110,07 | Cache compiler Dart, `hooks_runner`, `chrome-device`, `package_config.json` |
| 3. Cache / build (dapat dibuat ulang) | `.flutter-plugins-dependencies` | 1 | 0,004 | Regenerated oleh `flutter pub get` |
| 4. Backup berpotensi duplikat (di dalam proyek) | `backup_trayek_20261216-101010/` | 2 | 0,02 | Berisi salinan lama `road_geometries.dart` & `route_engine.dart` (hash **berbeda** dari versi saat ini di `lib/algorithms/`) |
| 4. Backup berpotensi duplikat (di dalam proyek) | `backups/` | 0 | 0,00 | Folder kosong |
| 4. Backup berpotensi duplikat (di dalam proyek) | 27 file `*.bak` / `*.backup-*` tersebar di root, `lib/`, `test/` | 27 | 0,28 | Backup manual tersebar (tidak di-exclude secara eksplisit di `analysis_options.yaml`, meski ekstensi non-`.dart` tidak di-parse analyzer) |
| 4. Backup sibling (di luar proyek, **dalam workspace induk**) | 6 folder `seramove_*` di `C:\Users\Heru\FlutterProjects` | 1.490 | 42,20 | Berisi **419 file `.dart`** tanpa `package_config.json` → **penyebab utama 20.852 Problems** |
| 5. Berpotensi tidak terpakai / arsip audit | `research_output/` | 26 | 0,97 | Output validasi/audit penelitian (JSON, CSV, TXT); tidak direferensikan runtime `lib/` |
| 5. Berpotensi tidak terpakai / arsip audit | 20 file audit `.txt`/`.csv`/`.bak` di root (`14G*.txt`, `production_integration_13J.txt`, `geometry_audit_13D1.txt`, `parity_error_13H.txt`, `map_integration_13I.txt`, `diagnostic_13D4.txt`, `geometry_attribute_mismatches.csv`) | 20 | 0,66 | Log audit/diagnostik historis |
| 5. Berpotensi tidak terpakai (perlu verifikasi) | `lib/preview_seramove.dart` | 1 | 0,005 | Tidak ditemukan import dari file lain di `lib/` atau `test/` — kemungkinan entrypoint manual (`flutter run -t lib/preview_seramove.dart`) |
| 6. Tidak aman dihapus tanpa keputusan | `lib/algorithms/` & `lib/screens/map_screen.dart` & `lib/widgets/` | — | — | Legacy flow **masih terhubung langsung** dari tombol `Icons.history_edu` di [app.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/app.dart#L59-L73) dan diuji oleh `test/widget_test.dart` |
| 6. Tidak aman dihapus tanpa keputusan | `assets/data/`, `assets/data_v1_1_0/`, `assets/data_v1_2_0/` | 27 | 34,25 | Ketiganya dipakai oleh suite pengujian versi masing-masing (`v1.0.0`, `v1.1.0`, `v1.2.0`) |
| 6. Tidak aman dihapus tanpa keputusan | `test/fixtures/python_reference*` | 35 | 65,30 | Diperlukan untuk uji paritas Python–Dart (`python_dart_parity*_test.dart`) |

---

## B. Audit Ukuran Proyek

### B.1. Folder Terbesar di `transit_route_optimizer`

| Folder | File | Ukuran | % dari Proyek |
|---|---:|---:|---:|
| `build/` | 208 | 307,55 MB | 59,1% |
| `.dart_tool/` | 312 | 110,07 MB | 21,2% |
| `test/` (`test/fixtures/` = 65,30 MB) | 74 | 65,63 MB | 12,6% |
| `assets/` | 27 | 34,25 MB | 6,6% |
| `research_output/` | 26 | 0,97 MB | 0,2% |
| `lib/` | 59 | 0,56 MB | 0,1% |

Rincian `build/` (307,55 MB):
- `build/preview_v120/`: **74,40 MB** (68 file) — build web terpisah untuk preview v1.2.0
- `build/web/`: **56,51 MB** (57 file)
- `build/33e6bff9ca1b4d57ca658f601197011d.cache.dill.track.dill`: **52,12 MB**
- `build/test_cache/`: **50,97 MB** (1 file `.cache.dill.track.dill`)
- `build/flutter_assets/`: **37,37 MB** (37 file)
- `build/unit_test_assets/`: **36,19 MB** (37 file)

Rincian `.dart_tool/` (110,07 MB):
- `.dart_tool/flutter_build/`: **74,85 MB** (57 file; mencakup `app.dill` **33,88 MB** dan **33,71 MB**)
- `.dart_tool/hooks_runner/`: **32,06 MB** (28 file; mencakup 3 salinan `hook.dill` identik @ **10,67 MB**)
- `.dart_tool/chrome-device/`: **3,14 MB** (222 file cache profil browser)

Rincian `assets/` (34,25 MB):
- `assets/data_v1_2_0/`: **18,14 MB** (11 file)
- `assets/data_v1_1_0/`: **13,36 MB** (8 file)
- `assets/data/`: **2,75 MB** (8 file)

Rincian folder sibling di `C:\Users\Heru\FlutterProjects`:
- `seramove_pre_v120_20261219-114455`: **24,88 MB** (526 file, 143 `.dart`)
- `seramove_pre_v110_20261219-023507`: **6,76 MB** (450 file, 122 `.dart`)
- `seramove_baseline_20261219-001007`: **5,99 MB** (398 file, 92 `.dart`)
- `seramove_pre_ui_20261219-003809`: **3,80 MB** (72 file, 30 `.dart`)
- `seramove_backup_20261218-235947`: **0,39 MB** (28 file, 10 `.dart`)
- `seramove_code_backups`: **0,38 MB** (24 file, 22 `.dart`)

### B.2. File Terbesar (Top 15 Non-Duplikat / Signifikan)

| Ukuran (MB) | Path | Jenis |
|---:|---|---|
| 52,119 | `build\33e6bff9ca1b4d57ca658f601197011d.cache.dill.track.dill` | Cache kompilasi |
| 50,970 | `build\test_cache\build\35f7207ec3804874317b37f2fa395041.cache.dill.track.dill` | Cache test |
| 39,470 | `test\fixtures\python_reference_v120\dynamic_traffic_time_results_v120.json` | Fixture uji |
| 33,884 | `.dart_tool\flutter_build\9f79a0f9e650600685132cb3421382cf\app.dill` | Cache build |
| 33,709 | `.dart_tool\flutter_build\81ad80e884d89ef7baa79da79d752d1e\app.dill` | Cache build |
| 21,476 | `test\fixtures\python_reference_v120\distance_fare_regression_results_v120.json` | Fixture uji |
| 10,670 | `.dart_tool\hooks_runner\objective_c\*\hook.dill` (×3 identik) | Cache hook |
| 8,012 | `assets\data_v1_2_0\transport_edge_geometries.json` (identik di `v1.1.0` & 4× `build/`) | Dataset aset |
| 6,947 | `build\web\canvaskit\canvaskit.wasm` (juga di `build\preview_v120\`) | Output web |
| 4,916 | `assets\data_v1_2_0\transport_graph_edges.json` (identik di `v1.1.0` & 4× `build/`) | Dataset aset |
| 2,531 | `assets\data_v1_2_0\traffic_od_index.json` | Dataset aset |
| 2,483 | `assets\data\transport_graph_edges.json` | Dataset legacy |
| 2,243 | `assets\data_v1_2_0\traffic_corridor_index.json` | Dataset aset |
| 1,930 | `test\fixtures\python_reference_v110\state_multi_od_paths.json` | Fixture uji |
| 0,379 | `assets\data_v1_1_0\transport_graph_nodes.json` / `assets\data_v1_2_0\transport_graph_nodes.json` | Dataset aset |

### B.3. File Dart Terbesar (Berdasarkan Jumlah Baris)

| Baris | Ukuran (KB) | Path |
|---:|---:|---|
| 1.674 | 52,85 | `lib\screens\map_screen.dart` (legacy) |
| 1.029 | 30,05 | `lib\widgets\transit_map_view.dart` (legacy) |
| 836 | 32,56 | `lib\algorithms\road_geometries.dart` (legacy) |
| 821 | 22,93 | `lib\transport\widgets\transport_map_view.dart` |
| 556 | 16,11 | `test\python_dart_parity_v110_test.dart` |
| 550 | 18,54 | `test\dynamic_traffic_engine_test.dart` |
| 502 | 14,55 | `lib\screens\seramove_screen.dart` |
| 485 | 13,15 | `test\state_expanded_algorithm_test.dart` |
| 472 | 12,91 | `lib\algorithms\route_engine.dart` (legacy) |
| 440 | 13,94 | `lib\widgets\calculation_table_panel.dart` (legacy) |
| 436 | 9,84 | `lib\transport\controllers\route_search_controller.dart` |
| 426 | 10,59 | `lib\transport\services\route_geometry_service.dart` |

Tidak ada file Dart yang mencapai ribuan baris ekstrem selain dua file UI legacy (`map_screen.dart` 1.674 baris dan `transit_map_view.dart` 1.029 baris).

### B.4. Duplikasi Terverifikasi dengan SHA-256

1. **Asset JSON identik (`data_v1_1_0` vs `data_v1_2_0`) — 12,93 MB duplikat**:
   - `transport_edge_geometries.json` (8,012 MB) — **IDENTIK** (`F8846674D80A...`)
   - `transport_graph_edges.json` (4,916 MB) — **IDENTIK** (`6B57B6AF25D9...`)
   - `traffic_scenarios.json` (0,004 MB) — **IDENTIK** (`641F64DFD448...`)
   - *Berbeda*: `asset_manifest.json`, `dataset_metadata.json`, `locations.json`, `transport_config.json`, `transport_graph_nodes.json`.
   - Karena `pubspec.yaml` membundel ketiga folder aset, **file identik 8,012 MB + 4,916 MB tersebut disalin ulang ke `build/flutter_assets`, `build/unit_test_assets`, `build/preview_v120`, dan `build/web`** (menggandakan ukuran build & paket web).
2. **Cache hook identik (`.dart_tool/hooks_runner/objective_c/`) — 21,34 MB duplikat berlebih**:
   - 3 file `hook.dill` masing-masing **10,67 MB** memiliki SHA-256 **identik** (`2888AD7CABD6CD3D...`).
3. **Backup internal `backup_trayek_20261216-101010/`**:
   - `road_geometries.dart` (`48736B57...`) dan `route_engine.dart` (`806CE4A9...`) memiliki hash **berbeda** dari file aktif di `lib/algorithms/` (`BFC645C5...` dan `8A2A54C4...`) — berarti merupakan snapshot historis, bukan duplikat byte-identik.

---

## C. Audit Road Geometry dan Peta

### C.1. `lib/algorithms/road_geometries.dart` (Legacy)

- Ukuran: **32,56 KB (836 baris)** — sangat kecil untuk compiler/IDE maupun RAM modern.
- Berisi **14 entri polyline** graf 9-lokasi lama: `RAU-ALN`, `RAU-RSK`, `RAU-STY`, `ALN-RSK`, `ALN-KKL`, `KKL-RSK`, `KKL-PAS`, `RSK-RSB`, `RSB-PAS`, `RSB-MCD`, `MCD-STY`, `MCD-MOS`, `STY-MOS`, `RSK-MCD`.
- Statistik koordinat:
  - Total `LatLng`: **775 titik**
  - Koordinat unik: **492 titik**
  - Koordinat dipakai ulang (overlap antar-ruas): **283 titik (36,5%)**
  - Duplikat berurutan (consecutive duplicates): **1 titik**
- Status penggunaan: **Masih direferensikan** oleh [transit_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/widgets/transit_map_view.dart#L7), yang dibuka lewat tombol `Icons.history_edu` pada AppBar di [app.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/app.dart#L59-L73).
- Evaluasi:
  - Seluruh 14 polyline bersifat `const` di dalam `static final Map`, sehingga hanya dialokasikan saat kelas `RoadGeometries` diakses (tidak dimuat jika user tidak membuka halaman legacy).
  - Tidak mendesak untuk dipisah ke JSON atau disederhanakan karena totalnya hanya 775 titik; memisahkannya tidak akan memberi dampak RAM/CPU yang signifikan.

### C.2. `assets/data_v1_2_0/transport_edge_geometries.json` & Pipeline Peta Utama

- Ukuran: **8,012 MB**, berisi **4.400 record geometri**:
  - `LineString`: **3.085** (rata-rata **11,41 titik**, maksimum **234 titik** pada `TR000634`)
  - `Point`: **1.315**
  - Distribusi tipe edge:
    - `transfer`: **3.082 (70,0%)**
    - `access`: **286**
    - `egress`: **286**
    - `boarding`: **256**
    - `alighting`: **256**
    - `ride`: **234 (5,3%)**
- Statistik koordinat:
  - Total koordinat geometri: **36.530**
  - Koordinat unik: **3.601**
  - Koordinat berulang/overlap: **32.929 (90,1%)** — wajar karena banyak edge transfer/jalan kaki berbagi simpul dan ruas jalan yang sama, namun tetap disimpan berulang sebagai array float penuh dalam JSON teks.
  - Duplikat berurutan: **28 titik**
  - Titik konektor (`source_connector` + `target_connector`): **11.544 titik**
- Temuan pemuatan & rendering:
  1. **Eager full-load di startup**: [geometry_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/geometry_repository.dart#L38-L69) memuat dan mem-parse seluruh **4.400 record** sekaligus saat `initialize()` di main isolate, lalu [graph_geometry_resolver.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/services/graph_geometry_resolver.dart#L70-L120) memvalidasi setiap edge, koordinat, dan jarak terhadap seluruh graf.
  2. **Rendering peta**: [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart#L420-L507) hanya merender polyline untuk rute aktif (UCS/Greedy), walking/connector aktif, dan segmen kemacetan aktif — **bukan** seluruh 4.400 geometri sekaligus. Jadi kepadatan polyline saat render rute tunggal relatif moderat (max 234 titik/edge).
  3. **Inefisiensi di `_buildPolylines()`**:
     - Dipanggil ulang setiap kali `setState()` terjadi (bahkan saat hanya UI lain yang berubah).
     - Deduplikasi konektor membentuk string key `'${point.latitude},${point.longitude}'` lalu `.join('|')` berulang kali pada setiap rebuild.
     - Getter `_visibleDynamicTraffic` dipanggil di beberapa tempat (`_onControllerChanged`, `_fitRoutes`, `_buildPolylines`, `_buildMarkers`) sehingga berpotensi menghitung ulang `geometry?.dynamicTrafficSegments(...)` berkali-kali dalam satu frame.
  4. **Simplifikasi geometri**: **Belum diperlukan** untuk rendering rute aktif karena rata-rata hanya 11,41 titik/LineString dan max 234 titik; simplifikasi berisiko menggeser akurasi visual terhadap jalan OSM dan merusak validasi jarak/endpoint. Jauh lebih berdampak dan tanpa risiko akurasi: **memoisasi hasil `_buildPolylines()`** dan **gzip/indexed geometry atau lazy decode pada isolate**.

---

## D. Audit Flutter, Dart, dan Penyebab 18K+ Problems

### D.1. Bukti Eksak Penyebab 18K+ Problems

Hasil pengukuran `dart analyze` per folder di dalam workspace induk `C:\Users\Heru\FlutterProjects`:

| Folder | `.dart` Files | `pubspec.yaml` | `package_config.json` | Jumlah Issues |
|---|---:|---|---|---:|
| `seramove_pre_v120_20261219-114455` | 143 | Ya | **Tidak** | **6.622** |
| `seramove_pre_v110_20261219-023507` | 122 | Ya | **Tidak** | **4.319** |
| `seramove_pre_ui_20261219-003809` | 30 | Ya | **Tidak** | **3.126** |
| `seramove_baseline_20261219-001007` | 92 | Ya | **Tidak** | **2.605** |
| `seramove_backup_20261218-235947` | 10 | Ya | **Tidak** | **2.604** |
| `seramove_code_backups` | 22 | Tidak | **Tidak** | **1.576** |
| `transit_route_optimizer` (proyek aktif) | 81 | Ya | **Ya** | **2** |
| **TOTAL WORKSPACE INDUK** | **500** | — | — | **20.854** |

- **20.852 dari 20.854 masalah (99,99%)** berasal dari 6 folder backup sibling yang tidak memiliki `.dart_tool/package_config.json`, sehingga Dart Analysis Server gagal meresolusi `package:flutter`, `package:flutter_map`, `package:latlong2`, dan melaporkan ribuan error `uri_does_not_exist` / `undefined_class` / `override_on_non_overriding_member`.
- Ini sekaligus menjelaskan **mengapa VS Code/Antigravity terasa sangat berat** (CPU dan RAM Dart Analysis Server tersedot memelihara AST & diagnostic untuk 500 file Dart alih-alih 81 file).
- Di dalam `transit_route_optimizer` sendiri hanya ada **2 warning**:
  - `unused_import: dynamic_traffic_plan.dart` di [python_dart_parity_v120_greedy_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_greedy_test.dart#L8)
  - `unused_import: dynamic_traffic_plan.dart` di [python_dart_parity_v120_ucs_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_ucs_test.dart#L8)

### D.2. Konfigurasi `pubspec.yaml` & `analysis_options.yaml`

- [analysis_options.yaml](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/analysis_options.yaml#L12-L20): sudah mengecualikan `build/**`, `android/**`, `ios/**`, `web/**`, `windows/**`, `macos/**`, `linux/**`, namun **belum mengecualikan** `backup_trayek_20261216-101010/**` (2 file `.dart` lama yang juga berpotensi di-scan saat analisis lokal).
- [pubspec.yaml](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/pubspec.yaml#L30-L41):
  - `flutter_map: ^8.4.0` — aktif dipakai.
  - `latlong2: ^0.10.1` — aktif dipakai.
  - `shared_preferences: ^2.5.6` — aktif dipakai (`app_settings.dart`, `history_store.dart`).
  - `intl: ^0.20.3` — **hanya dipakai di legacy** `lib/screens/map_screen.dart`.
  - `cupertino_icons: ^1.0.8` — **tidak ditemukan referensi** `CupertinoIcons` di seluruh `lib/` (hanya bawaan template Flutter).
- [pubspec.yaml](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/pubspec.yaml#L64-L67):
  ```yaml
  assets:
    - assets/data/
    - assets/data_v1_1_0/
    - assets/data_v1_2_0/
  ```
  Membundel ketiga dataset sekaligus menyebabkan **16,11 MB aset non-produksi** ikut terpaket di setiap build aplikasi & web (termasuk 12,93 MB duplikat byte-identik antara `v1.1.0` dan `v1.2.0`).

### D.3. Pola Kode yang Membebani RAM / CPU

- Tidak ada penggunaan `Isolate.run` / `compute()` di seluruh `lib/` — semua `jsonDecode` (total ~18,1 MB JSON untuk v1.2.0) dan seluruh pencarian rute berjalan di **main isolate**.
- **Triple rebuild** pada setiap `RouteSearchController.notifyListeners()`:
  1. [seramove_screen.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/screens/seramove_screen.dart#L56-L59) memanggil `setState(() {})` → rebuild `_settings()`, `_map()`, `_results()`.
  2. [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart#L307-L327) memanggil `setState(() {})` lagi → rebuild seluruh `FlutterMap`, `_buildPolylines()`, `_buildMarkers()`, dan `_dynamicTrafficSummary()`.
  3. [location_selection_panel.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/location_selection_panel.dart#L87-L90) memakai `ListenableBuilder(listenable: controller, ...)`.
- `TransportMapView.build()` memanggil `_buildPolylines()` dan `_buildMarkers()` setiap rebuild (termasuk saat toggle legend atau saat `SeraMoveScreen` menerima update riwayat/loading), padahal data rute belum berubah.
- `controller.locations` menyalin dan mengurutkan ulang `coveredLocations` pada setiap panggilan getter.

---

## E. Audit Performa Aplikasi (10 Area)

| Area | Kondisi Saat Ini | Risiko Bottleneck | Keterangan |
|---|---|---|---|
| 1. Startup aplikasi | `MainNavigation.initState()` memanggil `AppSettings.load()`, lalu `SeraMoveScreen.initState()` memanggil `controller.initialize()` dan `_loadHistory()` | **Tinggi** (di Web & mobile low-end) | Memicu parsing ~18,1 MB JSON + validasi graf & geometri di main isolate saat layar pertama tampil |
| 2. Loading dataset | `GraphRepository.load` (5,30 MB) → `RouteGeometryService.load` (8,01 MB) → `DynamicRouteSearchService.load` (4,77 MB) secara **berurutan** | **Tinggi** | Dijalankan serial di main isolate dengan `await` satu per satu; dapat diparalelkan (`Future.wait`) dan/atau dipindah ke `Isolate.run` (non-web) |
| 3. Pencarian lokasi | Hanya 55 lokasi terlayani (72 total) dalam dialog | **Rendah** | Ukuran data kecil; hanya perlu cache `locations` yang sudah diurutkan agar tidak sort ulang tiap rebuild |
| 4. Perhitungan UCS | Graf 1.168 node, 4.634 edge; dijalankan sinkron di main isolate | **Rendah–Sedang** | Cukup cepat (ms) untuk graf ini, namun untuk mode compare + baseline + rerouting dijalankan beberapa kali sekaligus dalam satu tap |
| 5. Perhitungan Greedy | Menggunakan `MinPriorityQueue` dan `TransportHeuristic` di main isolate | **Rendah** | Sangat cepat untuk 1.168 node; sudah optimal secara struktur data |
| 6. Perhitungan Yen | Hingga `maxYenCandidates = 300` spur shortest path secara sinkron di main isolate | **Sedang** | Berpotensi menyebabkan frame drop/jank sesaat pada perangkat lambat & web saat mencari alternatif |
| 7. Dynamic Traffic | Lookup `odReferences` & `corridors` O(1) via `Map`; `TrafficEngine.adjustEdge` membuat objek `GraphEdge` baru hanya untuk edge ride terdampak | **Rendah (runtime search) / Sedang (startup load)** | Beban utama ada pada parsing awal `traffic_od_index.json` (2,53 MB) & `traffic_corridor_index.json` (2,24 MB), bukan saat pencarian |
| 8. Rendering peta | `FlutterMap` merender tile OSM + polyline rute aktif + marker | **Sedang** | Rebuild berlapis menyebabkan `_buildPolylines()` & `_buildMarkers()` dan pembuatan string key konektor berulang kali; tidak ada cache polyline |
| 9. Simulasi kemacetan | Mengganti skenario (`setScenario`) membersihkan hasil dan memerlukan pencarian ulang; overlay `_visibleDynamicTraffic` dihitung ulang berkali-kali | **Sedang** | Memoisasi `_visibleDynamicTraffic` per instance `DynamicTrafficPlan` akan memangkas kerja berulang |
| 10. Perpindahan halaman | Hanya mendorong `MapScreen` legacy saat tombol `Icons.history_edu` ditekan | **Rendah** | Legacy `MapScreen` menggunakan `RoadGeometries` `const` (32 KB) — tidak berat saat dibuka, namun `map_screen.dart` sendiri sangat besar (1.674 baris) dan banyak `setState` saat animasi |

---

## F. Rencana Optimasi

### F.1. Tabel Temuan & Rekomendasi

| # | Masalah | Bukti yang Ditemukan | File / Folder Terkait | Dampak Performa | Rekomendasi Perbaikan | Risiko | Prioritas |
|---|---|---|---|---|---|---|---|
| 1 | 6 folder backup sibling terindeks Dart Analysis Server | Total **20.852 / 20.854 issues (99,99%)** berasal dari 6 folder `seramove_*` tanpa `package_config.json` | `C:\Users\Heru\FlutterProjects\seramove_*` | **Sangat Tinggi** (IDE lambat, RAM & CPU tinggi, 18K+ Problems) | Buka **`C:\Users\Heru\FlutterProjects\transit_route_optimizer`** langsung sebagai workspace root (bukan folder induknya), atau pindahkan backup keluar dari workspace yang dibuka / tambahkan `files.exclude` & `dart.analysisExcludedFolders` | **Aman** | **P0** |
| 2 | Cache & output build menumpuk (417,62 MB) | `build/` 307,55 MB (`preview_v120` 74,40 MB, `web` 56,51 MB, `.dill` 103,09 MB); `.dart_tool/` 110,07 MB (3× `hook.dill` identik 32,06 MB) | `build/`, `.dart_tool/` | **Tinggi** (disk & indexing/watcher berat) | Jalankan `flutter clean` secara berkala & rebuild hanya target yang diperlukan; hapus `build/preview_v120` bila sudah tidak dipakai | **Aman** | **P1** |
| 3 | `backup_trayek_20261216-101010/` tidak di-exclude di analyzer | 2 file `.dart` lama berada di dalam folder proyek, tidak tercantum di `analysis_options.yaml` | `analysis_options.yaml`, `backup_trayek_20261216-101010/` | Rendah–Sedang | Tambahkan `backup_trayek_20261216-101010/**` ke `analyzer.exclude` (dan arsipkan ke luar folder proyek jika tidak perlu) | **Aman** | **P1** |
| 4 | 2 warning `unused_import` di test parity v1.2.0 | `flutter analyze` melaporkan 2 warning di `python_dart_parity_v120_greedy_test.dart:8` & `python_dart_parity_v120_ucs_test.dart:8` | Kedua file parity test | Rendah | Bersihkan unused import (dan verifikasi filter `'UCS'` vs `'Greedy'` pada file parity greedy dalam tahap terpisah) | **Aman** | **P2** |
| 5 | 27 file `*.bak` & 20 file audit `.txt`/`.csv` tersebar di repo | 0,95 MB total tersebar di root, `lib/`, `test/` | Root, `lib/`, `test/` | Rendah (mengotori pencarian & navigasi IDE) | Arsipkan keluar repo ke folder backup khusus setelah verifikasi git/histori | **Aman** (setelah verifikasi) | **P2** |
| 6 | Duplikasi dataset 12,93 MB & bundling 3 versi aset di `pubspec.yaml` | `v1.1.0` & `v1.2.0` berbagi SHA-256 identik untuk `transport_edge_geometries.json` (8,01 MB) dan `transport_graph_edges.json` (4,92 MB); ketiganya disalin ke 4 folder `build/` | `pubspec.yaml`, `assets/data_v1_1_0/`, `assets/data_v1_2_0/` | **Tinggi** (ukuran bundle web/APK membengkak ~16 MB+ aset tak terpakai saat runtime) | Untuk build produksi, pisahkan aset dev/test atau gunakan hanya versi aktif; hindari duplikasi file identik (setelah menyesuaikan path loader & test) | **Perlu pengujian** | **P1** |
| 7 | Triple rebuild pada setiap `notifyListeners()` & tidak ada cache polyline | `SeraMoveScreen`, `TransportMapView`, dan `LocationSelectionPanel` semuanya rebuild bersamaan; `_buildPolylines()` & `_visibleDynamicTraffic` dihitung ulang terus | `seramove_screen.dart`, `transport_map_view.dart`, `route_search_controller.dart` | **Sedang–Tinggi** (jank UI & CPU berlebih saat interaksi peta/search) | Gunakan `ListenableBuilder` terlokalisasi pada `SeraMoveScreen` alih-alih `setState(() {})` global; cache `_visibleDynamicTraffic`, `Polyline`, dan `controller.locations` | **Perlu pengujian** | **P1** |
| 8 | Parsing ~18,1 MB JSON berurutan di main isolate saat startup | `GraphRepository.load` + `GeometryRepository.load` + `DynamicTrafficRepository.load` memakai `loadString` + `jsonDecode` sinkron & serial | `graph_repository.dart`, `geometry_repository.dart`, `dynamic_traffic_repository.dart`, `route_search_controller.dart` | **Tinggi** (freeze/loading lama saat startup) | Paralelkan pembacaan asset (`Future.wait`) dan pertimbangkan `Isolate.run` untuk `jsonDecode` (dengan fallback main isolate di web) | **Perlu pengujian** | **P1** |
| 9 | Pencarian rute (`Yen` hingga 300 kandidat) berjalan sinkron di UI isolate | `DynamicRouteSearchService.search()` dipanggil langsung di UI thread | `dynamic_route_search_service.dart`, `route_search_controller.dart` | **Sedang** (potensi frame drop saat pencarian kompleks/skenario macet) | Jalankan batch pencarian berat di `Isolate.run` (mobile/desktop) atau tunda di frame terpisah dengan indikator loading | **Perlu pengujian** | **P2** |
| 10 | Dependensi tidak terpakai (`cupertino_icons`) & `intl` hanya untuk legacy | 0 referensi `CupertinoIcons` di `lib/`; `intl` hanya dipakai di `map_screen.dart` | `pubspec.yaml` | Rendah | Evaluasi penghapusan `cupertino_icons` setelah memastikan tidak dibutuhkan oleh asset/font platform | **Perlu pengujian** | **P3** |
| 11 | Optimasi struktur / lazy loading `transport_edge_geometries.json` (8,01 MB) | 70% record adalah `transfer` (3.082 dari 4.400) dan 90,1% koordinat berulang (36.530 total vs 3.601 unik) | `assets/data_v1_2_0/transport_edge_geometries.json`, `geometry_repository.dart`, `graph_geometry_resolver.dart` | **Tinggi** (RAM & waktu load awal bila aplikasi tumbuh lebih besar) | Pisahkan geometri `ride` vs `walking`/`transfer` atau gunakan indeks koordinat/compact format / lazy load per rute aktif | **Berisiko tinggi** (mengubah skema dataset & validasi resolver/test paritas) | **P2** |
| 12 | Pemisahan/penghapusan legacy `map_screen.dart`, `transit_map_view.dart`, `road_geometries.dart` | Masih aktif dipakai lewat `app.dart` dan `test/widget_test.dart` | `lib/algorithms/`, `lib/screens/map_screen.dart`, `lib/widgets/` | Rendah (hanya menyumbang ~120 KB source) | Jangan hapus sampai ada keputusan produk untuk memensiunkan mode legacy | **Berisiko tinggi** | **P3** |
| 13 | Simplifikasi polyline geometri | Rata-rata hanya 11,41 titik/LineString (max 234 titik) | `transport_edge_geometries.json`, `road_geometries.dart` | Sangat rendah (tidak sebanding dengan risiko deviasi visual) | **Tidak disarankan** untuk saat ini | **Berisiko tinggi** | **P3** |

### F.2. Pengelompokan Berdasarkan Tingkat Risiko

1. **Aman dilakukan (tanpa mengubah perilaku aplikasi/dataset)**:
   - Buka folder `C:\Users\Heru\FlutterProjects\transit_route_optimizer` langsung sebagai root workspace IDE (atau exclude 6 folder `seramove_*` dari analysis server).
   - Bersihkan cache build (`flutter clean`) dan hapus output preview web lama jika sudah tidak dipakai.
   - Tambahkan `backup_trayek_20261216-101010/**` ke `analyzer.exclude` di `analysis_options.yaml`.
   - Rapikan 2 `unused_import` pada file test parity v1.2.0.
   - Arsipkan file `*.bak` dan log `.txt`/`.csv` historis ke luar folder proyek setelah memastikan tidak diperlukan.
2. **Perlu pengujian**:
   - Mengurangi triple rebuild pada `SeraMoveScreen` + menambahkan memoization pada `TransportMapView` (`_visibleDynamicTraffic`, polyline cache, string key konektor) dan `RouteSearchController.locations`.
   - Memparalelkan pemuatan JSON startup dan/atau memindahkan `jsonDecode` ke background isolate.
   - Memisahkan bundling aset versi lama dari build produksi di `pubspec.yaml` (sambil memastikan seluruh test tetap menemukan fixture/dataset-nya).
   - Menjalankan pencarian `Yen`/dynamic batch di isolate (non-web).
   - Mengevaluasi penghapusan `cupertino_icons`.
3. **Berisiko tinggi**:
   - Mengubah skema/kompresi `transport_edge_geometries.json` (berpotensi memutus validasi `GraphGeometryResolver` dan test paritas Python–Dart).
   - Menghapus flow legacy (`lib/algorithms/`, `lib/screens/map_screen.dart`, `lib/widgets/`).
   - Melakukan simplifikasi polyline geometri.

---

## Urutan Tindakan Paling Aman dan Berdampak Besar

1. **Tutup workspace induk `C:\Users\Heru\FlutterProjects` dan buka hanya `C:\Users\Heru\FlutterProjects\transit_route_optimizer` di VS Code / Antigravity.**
   - *Dampak instan*: Problems turun dari **20.854** menjadi **2**; penggunaan RAM/CPU Dart Analysis Server turun drastis tanpa menyentuh satu baris kode pun.
2. **Jalankan `flutter clean` (dan pertimbangkan menghapus `build/preview_v120` bila sudah tidak dipakai).**
   - *Dampak instan*: membebaskan hingga **~417 MB** cache/build sementara dan mempercepat watcher IDE.
3. **Tambahkan `backup_trayek_20261216-101010/**` ke `analyzer.exclude` di `analysis_options.yaml`** dan pindahkan/arsipkan file `*.bak` serta log `.txt` historis keluar dari direktori kerja setelah konfirmasi.
4. **Optimasi UI & state rebuild** (`SeraMoveScreen`, `TransportMapView`, memoization `_visibleDynamicTraffic` dan polyline cache, serta cache `controller.locations`) lalu verifikasi dengan `flutter test`.
5. **Optimasi loading startup** (`Future.wait` + `Isolate.run` untuk `jsonDecode` non-web) lalu ukur waktu startup aktual dengan DevTools sebelum dan sesudah.
6. **Pisahkan aset build produksi** agar `assets/data_v1_1_0` (13,36 MB) tidak ikut terbundel pada rilis yang hanya memakai `v1.2.0` (tanpa menghapus dataset yang dibutuhkan pengujian).
7. **Baru pertimbangkan perubahan format/skema geometri** (`transport_edge_geometries.json`) hanya jika pengukuran DevTools membuktikan waktu load/RAM masih di atas target setelah langkah 4–6.
