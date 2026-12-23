# Laporan Integrasi & Regresi Sistem Penuh SeraMove (14G.38)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Dataset utama**: `assets/data_v1_2_0` (72 lokasi, 55 terlayani, 17 belum terlayani, 1.168 node, 4.634 edge, 11 trayek, 2.970 pasangan OD berarah)
- **Dataset regresi dipertahankan**: `assets/data` (v1.0.0) & `assets/data_v1_1_0` (v1.1.0)
- **Suite integrasi end-to-end**: [full_system_integration_14g38_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/full_system_integration_14g38_test.dart) *(sudah tersedia di proyek dan dijalankan dalam full regression suite)*

---

## 1. Ringkasan Integrasi & Status Akhir

| Aspek | Status | Bukti Aktual |
|---|---|---|
| **Full Regression Suite (39 file test)** | **PASS** | **1.002 / 1.002 PASS**, 0 FAIL (1m19s, exit code `0`) |
| **`flutter analyze`** | **PASS** | **No issues found!** (21,3s) |
| **UCS Python–Dart Parity v1.2.0** | **PASS** | `python_dart_parity_v120_ucs_test.dart` lulus 100% (17.820 record) |
| **Greedy Python–Dart Parity v1.2.0** | **PASS** | **35.640 / 35.640 record cocok** (17.820 `time` + 17.820 `distance`/`fare`, 0 mismatch) |
| **Yen Internal Algorithm Validation v1.2.0** | **PASS** | 300 kasus multi-OD (`759` alternatif) + scan 100 OD `S05` (49 reachable, `147` alternatif), 0 duplikasi, 0 closure violation, 0 rank-1 mismatch |
| **Python–Dart Parity Yen v1.2.0** | **BLOCKED** | Fixture `test/fixtures/python_reference_v120/` belum menyediakan referensi khusus hasil Yen (hanya UCS & Greedy). Tidak diklaim PASS |
| **UI, Responsivitas & Legacy Nav** | **PASS** | Desktop (`1400×900`), tablet (`950×800`), mobile (`390×844`), `SearchSettingsPanel`, `LocationSelectionPanel`, `AlternativeRoutesPanel`, dan navigasi `MapScreen` legacy lulus tanpa exception |

---

## 2. Audit Arsitektur & Pemisahan Alur

### A. Primary Route Search
`LocationSelectionPanel` → `RouteSearchController.search(includeAlternatives: false)` → `DynamicRouteSearchService.search(...)` → `DynamicTrafficRepository.createPlan(...)` → `UcsEngine` & `GreedyEngine` (+ `TrafficEngine.adjustEdge(...)` / `ReroutingEvaluation`) → `RouteResult` → `SeraMoveScreen` & `TransportMapView`.
- **Yen tidak otomatis berjalan** saat pencarian rute utama (`yenAnalysisRunCount == 0`, `alternatives.isEmpty`).

### B. Alternative Route Analysis (On-Demand)
`AlternativeRoutesPanel` → `RouteSearchController.analyzeAlternatives(...)` → `DynamicRouteSearchService.searchAlternatives(...)` → `YenEngine` (menggunakan `DynamicTrafficPlan` aktif & `GraphRepository` yang sama) → deduplikasi `routeSignature` (`routeId:direction`) & validasi `YenEngine.validJourney` → ranking non-decreasing berdasarkan objective → `DataTable` & pratinjau polyline ungu putus-putus pada `TransportMapView` tanpa mengganti hasil UCS/Greedy.

---

## 3. Hasil Pengujian Fitur End-to-End

Diverifikasi melalui [full_system_integration_14g38_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/full_system_integration_14g38_test.dart), [route_search_controller_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/route_search_controller_test.dart), dan [yen_repositioning_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_repositioning_test.dart):

| # | Fitur / Skenario | Hasil |
|---|---|---|
| 1 | Memilih lokasi asal (`N065`) | **PASS** |
| 2 | Memilih lokasi tujuan (`N043`) | **PASS** |
| 3 | Menukar asal dan tujuan (`swapLocations`) | **PASS** |
| 4 | Pencarian mode UCS (`SearchMode.ucs`) tanpa memicu Yen | **PASS** |
| 5 | Pencarian mode Greedy (`SearchMode.greedy`) tanpa memicu Yen | **PASS** |
| 6 | Perbandingan UCS dan Greedy (`SearchMode.compare`) tanpa memicu Yen | **PASS** |
| 7 | Permintaan analisis alternatif Yen (`analyzeAlternatives`) | **PASS** |
| 8 | Tabel alternatif Yen (`DataTable`, detail, validitas, status closure) | **PASS** |
| 9 | Memilih alternatif untuk pratinjau peta tanpa mengubah UCS/Greedy | **PASS** |
| 10 | Mengubah objective (`time`, `distance`, `fare`) & membersihkan hasil lama | **PASS** |
| 11 | Mengubah skenario Dynamic Traffic (`S00`–`S05`) & membersihkan hasil lama | **PASS** |
| 12 | Mengubah asal/tujuan setelah pencarian & membatalkan analisis asinkron lama | **PASS** |
| 13 | Reset pencarian (`reset()`) | **PASS** |
| 14 | Penanganan `ROUTE_NOT_FOUND` (termasuk `N065->N043` pada `S05` closure) | **PASS** |
| 15 | Penanganan `INVALID_SEARCH_INPUT` (input kosong / asal = tujuan) | **PASS** |

---

## 4. Hasil Pengujian Algoritma & Dynamic Traffic

- **UCS v1.2.0 Parity**: **PASS** (`python_dart_parity_v120_ucs_test.dart` lulus 100%).
- **Greedy v1.2.0 Parity**: **PASS**
  - `dynamic_traffic_time_results_v120.json`: **17.820 / 17.820 match** (`NORMAL`, `LIGHT`, `MEDIUM`, `HEAVY`, `SEVERE`, `CLOSURE` × 2.970 OD)
  - `distance_fare_regression_results_v120.json`: **17.820 / 17.820 match** (`distance` & `fare` × `NORMAL`, `HEAVY`, `CLOSURE` × 2.970 OD)
- **Yen v1.2.0 Internal Validation**: **PASS**
  - [yen_v120_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_validation_test.dart): `time` (25 OD × 6 skenario = 150 kasus, 135 reachable, **405 alternatif**), `distance`/`fare` (150 kasus, 118 reachable, **354 alternatif**), `K=50/maxCandidates=40` → 5 rute unik valid.
  - [yen_v120_internal_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_internal_validation_test.dart): scan 100 OD `S05` CLOSURE (`reachable=49`, `unreachable=51`, `totalAlts=147`, `violations=0`, `invalid=0`, `rank1Mismatch=0`).
- **Dynamic Traffic (`S00`–`S05`)**: **PASS**
  - `S00` NORMAL tidak memodifikasi edge dan tidak menghasilkan rerouting palsu.
  - `S01`–`S04` meningkatkan waktu tempuh sesuai formula overlap proporsional; rerouting `ROUTE_CHANGED` terverifikasi terjadi di `S04`.
  - `S05` CLOSURE tidak pernah dilanggar oleh UCS, Greedy, maupun Yen; `ROUTE_NOT_FOUND` ditangani tepat dengan menyimpan `DynamicSearchOutcome` untuk overlay jalan tertutup.
  - Penggantian parameter menghapus hasil/plan lama agar tidak ada stale result.
- **Python–Dart Parity Yen v1.2.0**: **BLOCKED** *(menunggu ekspor fixture referensi Yen v1.2.0 dari Python asli)*.

---

## 5. Validasi Graph & Geometry (Dataset v1.2.0)

- **Baseline dipertahankan**:
  - `72` lokasi (`55` terlayani, `17` belum terlayani)
  - `1.168` node (`0` node non-origin/destination terputus)
  - `4.634` edge berarah (tanpa duplikasi pasangan `source|target`, seluruh bobot finite dan non-negatif)
  - `11` trayek, `6` skenario dinamis, `8.910` referensi OD×objective (`55 × 54 × 3`)
- **Geometry resolver & polyline**: seluruh test `geometry_repository_test.dart`, `graph_geometry_resolver_test.dart`, `route_geometry_service_test.dart`, `route_geometry_service_v110_test.dart`, `dynamic_traffic_geometry_test.dart`, `multi_algorithm_geometry_test.dart`, dan `final_geometry_acceptance_test.dart` lulus 100%.

---

## 6. UI/UX & Responsivitas

- **`1400×900` (desktop)**, **`950×800` (tablet)**, dan **`390×844` (mobile)**: `TransitRouteOptimizer` & `SeraMoveScreen` render tanpa exception (`tester.takeException() == null`).
- **`SearchSettingsPanel`**: menampilkan jumlah `Segmen terdampak` dinamis sesuai `controller.affectedTrafficEdgeCount` aktual (bukan hitungan statis 4).
- **`LocationSelectionPanel` & `AlternativeRoutesPanel`**: menampilkan error `INVALID_SEARCH_INPUT`, loading state, tabel alternatif Yen setelah tombol ditekan, dan detail/pratinjau peta tanpa duplikasi error.
- **Navigasi legacy**: tombol `Icons.history_edu` membuka `MapScreen` (`Legacy - Dataset Lama`) dan kembali ke `SERAMOVE` dengan bersih.

---

## 7. Cuplikan Metrik Performa dari Eksekusi Suite

Dari eksekusi penuh `flutter test --reporter compact` (mode VM JIT):
- **Loading dataset v1.2.0** (`14G.39`):
  - `GraphRepository.load()`: `314,33 ms`
  - `RouteGeometryService.load()`: `264,82 ms`
  - `DynamicTrafficRepository.load()`: `274,60 ms`
- **Algoritma (10 OD, `yen_v120_internal_validation_test.dart`)**:
  - `UCS` avg: `1,149 ms` | `Greedy` avg: `0,315 ms`
  - `Yen` avg: `K=1: 0,753 ms`, `K=3: 14,599 ms`, `K=5: 80,305 ms`, `K=8: 245,093 ms`
  - Controller Yen cold: `179,105 ms` → cache hit: `0,105 ms`
- **Yen 150 runs (25 OD × 6 skenario, `yen_v120_validation_test.dart`)**:
  - `K=3`: avg `35,534 ms`, median `14,449 ms`, p95 `128,0 ms`, max `287,996 ms`
  - `K=5`: avg `120,866 ms`, median `72,025 ms`, p95 `478,356 ms`, max `678,415 ms`
  - RSS: `201,9 MB` → `218,3 MB` | Controller first: `231,110 ms` → cached: `0,093 ms`

---

## 8. Bug Ditemukan, File Diubah & Hasil Akhir

- **Bug ditemukan pada eksekusi 14G.38**: **0 bug** (seluruh 39 file / **1.002 test PASS**, `flutter analyze` bersih).
- **Perubahan source code**: **TIDAK ADA** (`lib/`, dataset, fixture Python, dan test lama tidak diubah).
- **File ditambahkan**: `14G38_FULL_INTEGRATION_REPORT.md` (laporan ini).
- **Total test**: **1.002 PASS, 0 FAIL** (39 file test).
- **Flutter Analyze**: **`No issues found!`**

---

## 9. Masalah Tersisa & Rekomendasi Tahap Selanjutnya

1. **Python–Dart Parity Yen v1.2.0 (`BLOCKED`)**: ekspor fixture JSON referensi K-shortest paths v1.2.0 dari implementasi Python asli agar parity penuh Yen dapat divalidasi.
2. **Catatan minor `YenEngine`**: `expandedNodes` pada `RouteResult` keluaran Yen bernilai `0` (`yen_engine.dart:284`). Tidak memengaruhi akurasi rute/biaya.
3. **Tahap selanjutnya**: Optimasi performa startup & UI (memparalelkan `load()` dengan `Future.wait`, `Isolate.run` non-web untuk `jsonDecode`, dan mengurangi rebuild berlapis di `SeraMoveScreen` / `TransportMapView`) serta final acceptance build produksi.
