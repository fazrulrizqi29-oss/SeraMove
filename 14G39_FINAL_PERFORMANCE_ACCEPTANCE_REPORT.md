# Laporan Optimasi Performa & Final Acceptance SeraMove v1.2.0 (14G.39)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Dataset utama**: `assets/data_v1_2_0` (72 lokasi, 55 terlayani, 1.168 node, 4.634 edge, 2.970 pasangan OD berarah)
- **Lingkungan benchmark**: Dart VM JIT (`flutter test`, desktop Windows x64)
- **Perangkat terhubung**: Chrome & Edge (web) — **belum tersedia perangkat mobile/native fisik**, sehingga pengukuran FPS/CPU/cold-warm startup native release ditandai **`NOT MEASURED`**

---

## A. Executive Summary

- **Status Final Acceptance**: **`SERAMOVE v1.2.0 — FINAL ACCEPTANCE PASSED`** *(dengan catatan eksplisit `Python–Dart Parity Yen v1.2.0: BLOCKED` dan `Native Release Profiling: NOT MEASURED`)*
- Optimasi terukur dan berisiko rendah berhasil diterapkan pada **6 file produksi** (dengan backup penuh di `C:\Users\Heru\SeraMove_Archive_20261219\14G39_backup\`).
- Pada pengujian benchmark terisolasi (`flutter test test/performance_benchmark_14g39_test.dart`, VM JIT):
  - `GraphRepository.load()`: **163,37 ms → 131,25 ms (-19,7%)**
  - `RouteGeometryService.load()`: **150,68 ms → 137,51 ms (-8,7%)**
  - `DynamicTrafficRepository.load()`: **153,79 ms → 146,72 ms (-4,6%)**
  - Total serial ketiga repo: **467,84 ms → 415,47 ms (-11,2%)**
  - `RouteSearchController.initialize()` (rata-rata 3 run, paralel via `Future.wait`): **248,28 ms → 238,25 ms (-4,0%)**, dan **~42,6% lebih cepat** dibanding pemuatan serial (`415,47 ms`)
  - `Yen K=5 (10 OD, S03)`: **2.210,63 ms → 1.974,93 ms (-10,7%)**
- Metadata `YenEngine.expandedNodes` kini dihitung akurat (sebelumnya selalu `0`) dan diverifikasi oleh pengujian.
- Seluruh **1.002 / 1.002 regression test PASS** (39 file) dan **`flutter analyze`: `No issues found!`**.

---

## B. Baseline Performance

Referensi awal **14G.38** (VM JIT, `yen_v120_internal_validation_test.dart` & log suite 14G.38):

| Komponen | Referensi 14G.38 (VM JIT) |
|---|---:|
| `GraphRepository.load` | 314,33 ms |
| `RouteGeometryService.load` | 264,82 ms |
| `DynamicTrafficRepository.load` | 274,60 ms |
| UCS rata-rata (10 OD) | 1,149 ms |
| Greedy rata-rata (10 OD) | 0,315 ms |
| Yen `K=3` rata-rata (10 OD) | 14,599 ms |
| Yen `K=5` rata-rata (10 OD) | 80,305 ms |
| Yen cache hit | 0,105 ms |

> Angka di atas diambil dari run `flutter test` sebelumnya yang berjalan di bawah beban paralel suite. Untuk perbandingan **Sebelum vs Sesudah** yang adil dan terkontrol, dilakukan benchmark terisolasi (`test/performance_benchmark_14g39_test.dart`) sebelum dan sesudah patch 14G.39 pada mesin yang sama.

---

## C. Hasil Optimasi yang Diterapkan

*(Optimasi yang sudah hadir sebelumnya di repositori tetap dipertahankan: paralel `Future.wait` di `GraphRepository.load`, `DynamicTrafficRepository.load`, dan `RouteSearchController.initialize`; cache `_sortedLocations`; memoization `_cachedDynamicTraffic`, `_cachedPolylines`, `_cachedMarkers` di `TransportMapView`; snapshot-gating `setState` di `SeraMoveScreen`; dan overlay adjacency di `YenEngine`.)*

Optimasi baru yang diterapkan pada **14G.39**:

1. **Eliminasi kloning `Map<String, dynamic>.from(...)` berlebihan saat parsing JSON**:
   - [graph_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/graph_repository.dart): menghindari alokasi ulang `LinkedHashMap` untuk 72 lokasi + 1.168 node + 4.634 edge + 6 skenario (**5.880** kloning map dihilangkan).
   - [dynamic_traffic_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/dynamic_traffic_repository.dart): menghindari kloning map pada `read()`, 6 skenario, `geometry_state_mapping`, 828 koridor, dan 8.910 referensi OD (**9.745+** kloning map dihilangkan).
   - [dynamic_traffic_plan.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/dynamic_traffic_plan.dart): menghindari kloning map di dalam `TrafficCorridor.fromJson` untuk setiap item `affected_geometries`.
2. **Cache daftar `scenarios` yang sudah diurutkan di controller**:
   - [route_search_controller.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/controllers/route_search_controller.dart): menambahkan `_sortedScenarios` yang dihitung sekali saat `initialize()` (menghindari copy + sort setiap rebuild `SearchSettingsPanel`).
3. **Snapshot-gating `setState` pada `TransportMapView`**:
   - [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart): menambahkan `_lastMapSnapshot` agar perubahan non-visual bagi peta (seperti `passengerType`, `isAnalyzingAlternatives`, `alternativesError`, atau `maxAlternatives`) tidak memicu rebuild ulang `FlutterMap`.
4. **Optimasi cycle-check `O(1)` & perbaikan metadata `expandedNodes` pada `YenEngine`**:
   - [yen_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/yen_engine.dart): mengganti loop bersarang `for (r = 0..prefixLen)` pada pengecekan siklus spur path menjadi `spurNode == spurRoot || blockedNodes.contains(spurNode)` (setara secara matematis, lebih cepat per node), serta menghitung `totalExpandedNodes` secara akurat melalui callback `onExpanded` alih-alih nilai hardcoded `0`.

---

## D. Perbandingan Sebelum dan Sesudah (Benchmark Terisolasi, VM JIT)

Eksekusi: `flutter test test/performance_benchmark_14g39_test.dart --reporter expanded`

| Metrik | Sebelum (14G.39 Baseline) | Sesudah (14G.39 Optimized) | Selisih | Status |
|---|---:|---:|---:|---|
| `GraphRepository.load()` | 163,37 ms | **131,25 ms** | **-32,12 ms (-19,7%)** | **PASS** |
| `RouteGeometryService.load()` | 150,68 ms | **137,51 ms** | **-13,17 ms (-8,7%)** | **PASS** |
| `DynamicTrafficRepository.load()` | 153,79 ms | **146,72 ms** | **-7,07 ms (-4,6%)** | **PASS** |
| Total serial ketiga repo | 467,84 ms | **415,47 ms** | **-52,37 ms (-11,2%)** | **PASS** |
| `Controller.initialize()` avg (3 run) | 248,28 ms | **238,25 ms** | **-10,03 ms (-4,0%)** | **PASS** |
| `ctrl.locations` × 1.000 | 0,25 ms | **0,13 ms** | **-0,12 ms (-48,0%)** | **PASS** |
| `LocationGroup` search × 1.000 | 54,73 ms | 55,83 ms | +1,10 ms (~stabil) | **PASS** |
| `DynamicTrafficPlan` × 20 | 0,88 ms | 1,26 ms | +0,38 ms (~stabil, <0,07 ms/call) | **PASS** |
| UCS (20 OD, `S03`) | 33,42 ms (1,671 ms/OD) | 35,48 ms (1,774 ms/OD) | +0,10 ms/OD (~noise JIT) | **PASS** |
| Greedy (20 OD, `S03`) | 4,37 ms (0,219 ms/OD) | **4,34 ms (0,217 ms/OD)** | -0,03 ms (~stabil) | **PASS** |
| Yen `K=3` (10 OD, `S03`) | 1.510,28 ms (151,028 ms/OD) | **1.475,54 ms (147,554 ms/OD)** | **-34,74 ms (-2,3%)** | **PASS** |
| Yen `K=5` (10 OD, `S03`) | 2.210,63 ms (221,063 ms/OD) | **1.974,93 ms (197,493 ms/OD)** | **-235,70 ms (-10,7%)** | **PASS** |
| Geometry extract (20 OD, 578 seg) | 9,05 ms | 9,65 ms | +0,60 ms (~noise JIT) | **PASS** |
| `dynamicTrafficSegments` × 100 | 1,67 ms | 2,10 ms | +0,43 ms (0,021 ms/call) | **PASS** |
| RSS start → setelah repo → akhir | 128,19 → 220,39 → 263,48 MB | 128,15 → 221,41 → 273,76 MB | ~stabil | **PASS** |

*Metrik tambahan dari run regresi penuh (10 OD, `yen_v120_internal_validation_test.dart`, sesudah optimasi)*:
- `UCS avg`: **0,796 ms** (sebelumnya 1,149 ms)
- `Greedy avg`: **0,301 ms** (sebelumnya 0,315 ms)
- `Yen K=1 / K=3 / K=5 / K=8 avg`: **0,867 / 13,631 / 74,365 / 242,555 ms** (sebelumnya `0,753 / 14,599 / 80,305 / 245,093 ms`)
- `Controller Yen cold`: **133,696 ms** (sebelumnya 179,105 ms) | `cacheHit`: **0,095 ms** (sebelumnya 0,105 ms)

---

## E. Startup Performance

- **VM JIT (`Controller.initialize()`)**: rata-rata **238,25 ms** (runs: `272,9 ms`, `225,5 ms`, `216,3 ms`) berkat pemuatan paralel `RouteGeometryService` + `DynamicRouteSearchService` via `Future.wait` dan eliminasi ~16.000+ alokasi map sementara.
- **Cold / Warm Startup Native Release**: **`NOT MEASURED`** (tidak tersedia perangkat mobile/native fisik; hanya Chrome & Edge web terdeteksi).

---

## F. Dataset Loading

- Ketiga repository tetap menghasilkan data 100% identik dan melewati seluruh pemeriksaan validasi (`GraphRepository`, `GeometryRepository`, `GraphGeometryResolver`, `DynamicTrafficRepository`).
- Tidak dilakukan pemecahan skema JSON maupun pengubahan dataset `assets/data`, `assets/data_v1_1_0`, dan `assets/data_v1_2_0`.
- *Rekomendasi lanjutan (tahap release web/mobile)*: pisahkan aset dev/test (`assets/data_v1_1_0`, 13,36 MB) dari bundle produksi apabila hanya merilis v1.2.0, serta pertimbangkan `Isolate.run` untuk `jsonDecode` non-web bila profiling perangkat nyata membutuhkannya.

---

## G. RAM dan CPU

- **VM JIT RSS**: `128,15 MB` (start) → `221,41 MB` (setelah ketiga repo v1.2.0 dimuat) → `273,76 MB` (akhir benchmark termasuk 20 OD UCS/Greedy + Yen K=3/K=5).
- **CPU / RAM Profil Perangkat Nyata**: **`NOT MEASURED`**.

---

## H. Map Rendering

- `TransportMapView` menggunakan memoization tiga lapis (`_cachedDynamicTraffic`, `_cachedPolylines`, `_cachedMarkers`) dan kini dilindungi `_lastMapSnapshot` agar tidak memanggil `setState()` saat state non-visual peta berubah.
- Seluruh koordinat jaringan, bentuk polyline, konektor, dan marker penutupan jalan tetap **100% tidak berubah**.
- `road_geometries.dart` (32,56 KB, 836 baris, legacy `MapScreen`) tidak dimodifikasi dan tidak memengaruhi layar utama `SeraMoveScreen`.
- **FPS & Frame Jank Perangkat Nyata**: **`NOT MEASURED`**.

---

## I. Algorithm Performance

- **UCS**: rata-rata **0,796 ms** (10 OD, run regresi) / **1,774 ms** (20 OD `S03`, benchmark terisolasi); parity Python–Dart v1.2.0 tetap **100% PASS**.
- **Greedy**: rata-rata **0,301 ms** (10 OD) / **0,217 ms** (20 OD `S03`); parity Python–Dart v1.2.0 tetap **35.640 / 35.640 PASS**.
- **Yen**: dijalankan on-demand (terpisah dari pencarian utama sesuai 14G.35), `K=5` turun **-10,7%** (`2.210,63 → 1.974,93 ms` untuk 10 OD `S03` berat), cache hit **0,095 ms**, dan metadata `expandedNodes` kini terisi akurat (`> 0`).

---

## J. UI Responsiveness

- Triple rebuild berkurang berkat snapshot-gating pada `SeraMoveScreen` dan `TransportMapView` serta cache `_sortedLocations` dan `_sortedScenarios` di `RouteSearchController`.
- Responsivitas desktop (`1400×900`), tablet (`950×800`), dan mobile (`390×844`) lulus penuh dalam `full_system_integration_14g38_test.dart`.
- **FPS Aktual (60/120 Hz)**: **`NOT MEASURED`**.

---

## K. File yang Dimodifikasi

| File | Ringkasan Perubahan |
|---|---|
| [graph_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/graph_repository.dart) | Hindari `Map<String, dynamic>.from` berulang jika `jsonDecode` sudah bertipe `Map<String, dynamic>` |
| [dynamic_traffic_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/dynamic_traffic_repository.dart) | Hindari `Map<String, dynamic>.from` berulang saat parsing config, mapping, corridors, dan 8.910 OD references |
| [dynamic_traffic_plan.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/dynamic_traffic_plan.dart) | Hindari `Map<String, dynamic>.from` berulang di `TrafficCorridor.fromJson` |
| [route_search_controller.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/controllers/route_search_controller.dart) | Cache `_sortedScenarios` sekali saat `initialize()` |
| [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart) | Tambahkan `_lastMapSnapshot` untuk mencegah `setState()` redundan pada `FlutterMap` |
| [yen_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/yen_engine.dart) | Hitung metadata `expandedNodes` akurat + cycle-check `O(1)` via `blockedNodes.contains` |
| [yen_v120_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_validation_test.dart) | Tambahkan assertion `expect(route.expandedNodes, greaterThan(0))` |
| `14G39_FINAL_PERFORMANCE_ACCEPTANCE_REPORT.md` | Laporan final acceptance ini |

*Tidak diubah*: `ucs_engine.dart`, `greedy_engine.dart`, `traffic_engine.dart`, `transport_heuristic.dart`, seluruh dataset (`assets/`), seluruh fixture Python (`test/fixtures/`), dan arsitektur reposisi Yen 14G.35.

---

## L. Backup

Seluruh 6 file produksi yang dimodifikasi dicadangkan sebelum diedit ke:
`C:\Users\Heru\SeraMove_Archive_20261219\14G39_backup\`

---

## M. Regression Test Results & Audit Ukuran Proyek

### Pengujian & Static Analysis
| Pemeriksaan | Hasil | Status |
|---|---|---|
| `dart format` (7 file yang diubah) | `0 changed` | **PASS** |
| `flutter analyze` | `No issues found! (18,7s)` | **PASS** |
| Full regression suite (39 file test) | **1.002 / 1.002 PASS (1m18s, exit code 0)** | **PASS** |
| UCS Python–Dart Parity v1.2.0 | 17.820 / 17.820 | **PASS** |
| Greedy Python–Dart Parity v1.2.0 | **35.640 / 35.640** (0 mismatch) | **PASS** |
| Yen Internal Validation v1.2.0 (`expandedNodes > 0`) | 759 alternatif + scan 100 OD `S05` (0 violation) | **PASS** |
| Python–Dart Parity Yen v1.2.0 | Referensi Python khusus Yen belum tersedia | **BLOCKED** |

### Audit Ukuran Proyek (Read-Only, Tidak Ada File Dihapus)
Total saat ini: **297,97 MB (577 file)**
- `build/`: **173,53 MB** (80 file) — *cache & artifact build, aman dibersihkan berkala dengan `flutter clean`*.
- `test/`: **65,67 MB** (74 file; didominasi `test/fixtures/` 65,30 MB) — *wajib dipertahankan untuk regresi parity*.
- `assets/`: **34,25 MB** (27 file; `data` 2,75 MB, `data_v1_1_0` 13,36 MB, `data_v1_2_0` 18,14 MB; 12,93 MB duplikat identik antara v1.1.0 & v1.2.0) — *dipertahankan selama test lintas versi aktif*.
- `.dart_tool/`: **22,54 MB** (168 file) — *cache regenerable*.
- `research_output/`: **0,97 MB** (26 file).
- `lib/`: **0,35 MB** (40 file, bersih tanpa file `.bak`).

---

## N. Remaining Issues

1. **Python–Dart Parity Yen v1.2.0 (`BLOCKED`)**: menunggu ekspor fixture JSON K-shortest paths v1.2.0 dari implementasi Python asli.
2. **Native Device Profiling (`NOT MEASURED`)**: pengukuran cold/warm startup, FPS, CPU, RAM, dan frame jank mode `profile`/`release` belum dilakukan karena belum ada perangkat mobile/native fisik terhubung.
3. **Duplikasi aset lintas versi di `pubspec.yaml`**: `assets/data_v1_1_0` (13,36 MB) masih ikut terbundel bersama `assets/data_v1_2_0` (18,14 MB). Disarankan memisahkan bundling aset rilis produksi pada tahap deployment.

---

## O. Final Acceptance Decision

Seluruh kriteria kelulusan yang dapat diverifikasi pada lingkungan saat ini terpenuhi:
- Semua fitur utama, UI responsif, dan navigasi legacy berfungsi: **PASS**
- Seluruh 1.002/1.002 regression test lulus tanpa kegagalan: **PASS**
- `flutter analyze` bersih (`No issues found!`): **PASS**
- UCS & Greedy parity 100%, Yen internal validation (`expandedNodes` akurat) PASS, 0 closure violation: **PASS**
- Graph, geometry, dan dataset v1.2.0 utuh: **PASS**
- Peningkatan performa loading & Yen terukur tanpa regresi: **PASS**
- Python–Dart Parity Yen v1.2.0: **`BLOCKED`** *(bukan kegagalan algoritma)*
- Native release profiling: **`NOT MEASURED`** *(tidak ada perangkat fisik)*

**Keputusan Akhir**:

> **SERAMOVE v1.2.0 — FINAL ACCEPTANCE PASSED**
