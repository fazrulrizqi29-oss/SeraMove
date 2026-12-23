# Laporan Validasi Algoritma Yen & Verifikasi Alternatif Rute (14G.37)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Dataset utama**: `assets/data_v1_2_0` (1.168 node, 4.634 edge, 72 lokasi, 55 terlayani, 2.970 pasangan OD berarah)
- **Dataset regresi**: `assets/data` (v1.0.0) & `assets/data_v1_1_0` (v1.1.0)
- **File pengujian baru**: [yen_v120_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_validation_test.dart)

---

## Ringkasan Status (Dipisahkan Secara Tegas)

| Kategori Validasi | Status | Keterangan |
|---|---|---|
| **Internal Algorithm Validation (v1.2.0)** | **PASS** | 300 kombinasi OD × skenario × objective (`K=3`, total **759 alternatif rute**), edge case, ranking, keunikan signature, validitas state-expanded, closure avoidance, dan imutabilitas graf lulus 100% tanpa bug |
| **Python–Dart Parity (v1.2.0)** | **BLOCKED** | Fixture `test/fixtures/python_reference_v120/` **tidak memiliki referensi khusus Yen v1.2.0** (hanya UCS & Greedy). Tidak digunakan referensi UCS/Greedy sebagai pengganti dan tidak diklaim PASS |
| **Python–Dart Parity (v1.0.0 & v1.1.0, historis)** | **PASS** | `alternative_engine_test.dart` (v1.0.0) dan `alternative_engine_v110_test.dart` (v1.1.0, `N065->N043`, `S00/S03/S04/S05`) lulus 100% terhadap referensi Colab |
| **Integration Validation (Pasca-14G.35)** | **PASS** | Reposisi on-demand Yen, isolasi dari UCS/Greedy, caching, pembatalan stale analysis, tabel `AlternativeRoutesPanel`, pratinjau peta, dan `flutter analyze` lulus 100% |

---

## 1. Audit Implementasi

File yang diaudit langsung:

- [yen_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/yen_engine.dart) (376 baris):
  - `_buildAdjacency(...)` membangun overlay graf hanya untuk edge yang dimodifikasi atau ditutup oleh `DynamicTrafficPlan` / `TrafficScenario`, tanpa memutasi `repository.adjacency`. `DynamicTrafficPlan` diprioritaskan penuh atas `TrafficScenario`.
  - `_shortestPath(...)` menjalankan Dijkstra dengan `MinPriorityQueue<String>` dan menghormati `blockedNodes` serta `blockedEdges`.
  - Deduplikasi jalur dilakukan pada dua tingkat:
    - `knownPaths` berbasis urutan node (`nodes.join('|')`) untuk antrean kandidat internal.
    - `signatures` berbasis `YenEngine.routeSignature(edges)` = urutan `'${routeId}:${direction}'` pada edge `boarding`, sehingga dua lintasan yang berbeda edge internal tetapi memiliki rangkaian trayek & arah identik **tidak** dihitung sebagai dua alternatif berbeda.
  - Pemeriksaan siklus (`hasCycle`) memastikan setiap kandidat adalah simple path (`path.toSet().length == path.length`).
  - Validitas perjalanan diverifikasi dengan `YenEngine.validJourney(edges)` (harus `boarding -> ride+ -> alighting`, tidak boleh ride di luar status boarding, dan tidak boleh berakhir dalam status onboard).
  - **Catatan minor metadata**: baris 284 menetapkan `expandedNodes: 0` pada `RouteResult` keluaran Yen. Ini tidak memengaruhi kebenaran rute/biaya/ranking namun perlu diketahui jika suatu saat metrik `expandedNodes` Yen ingin ditampilkan.
- [ucs_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/ucs_engine.dart), [greedy_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/greedy_engine.dart), [route_result.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/route_result.dart), [graph_edge.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/graph_edge.dart), [graph_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/graph_repository.dart), [dynamic_route_search_service.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/services/dynamic_route_search_service.dart), [route_search_controller.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/controllers/route_search_controller.dart), [alternative_routes_panel.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/alternative_routes_panel.dart), dan [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart): tidak ditemukan bug yang memengaruhi kebenaran hasil Yen maupun pemisahan arsitektur 14G.35.

---

## 2. Ketersediaan Referensi Python Yen

Inventaris seluruh folder `test/fixtures/`:

| Folder Fixture | Ketersediaan Referensi Yen | Isi Utama |
|---|---|---|
| `test/fixtures/python_reference/` | Ada (v1.0.0) | Referensi multi-test v1.0.0 (statis; dipakai `alternative_engine_test.dart`) |
| `test/fixtures/python_reference_v110/` | Ada (v1.1.0) | `state_alternative_results_v110.json`, `state_alternative_filtered_v110.json`, `state_alternative_paths.json` (statis; dipakai `alternative_engine_v110_test.dart`) |
| `test/fixtures/python_reference_v120/` | **TIDAK ADA** | Hanya berisi `dynamic_traffic_time_results_v120.json` (UCS & Greedy), `distance_fare_regression_results_v120.json` (UCS & Greedy), `traffic_acceptance_checklist_v120.json`, dan `traffic_segment_coverage_v120.json` |

Pemeriksaan teks pada `traffic_acceptance_checklist_v120.json` dan `traffic_segment_coverage_v120.json` memastikan **0 referensi** ke `yen`, `alternative`, maupun `k_shortest`.

### Kebutuhan untuk Membuka Blokir Python–Dart Parity Yen v1.2.0
Untuk memvalidasi parity penuh Yen v1.2.0 terhadap Python, diperlukan ekspor fixture JSON baru dari implementasi Python asli (Google Colab) dengan kolom minimal:
- `origin_id`, `destination_id`, `objective` (`time`/`distance`/`fare`), `scenario` (`NORMAL`–`CLOSURE`)
- `max_alternatives`, `max_candidates`
- `rank`, `route_signature`, `route_ids`, `edge_ids`
- `distance_km`, `time_minutes`, `fare_general`, `fare_student`, `transfers`, `total_cost`, `valid_journey`, `closure_violation`

---

## 3. Metode Pengujian Internal & Hasil Validasi v1.2.0

Pengujian baru pada [yen_v120_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_validation_test.dart) dijalankan pada **25 pasangan OD terlayani representatif** (termasuk `N065->N043`, `N043->N065`, `N002->N003`, `N003->N002`, `N002->N021`, `N004->N007`, ditambah 19 pasangan tersebar di seluruh graf):

### A. Objective `time` × 6 Skenario Dynamic Traffic (`K=3`)

- Total kasus: **150** (25 OD × 6 skenario)
- Reachable: **135** | Unreachable: **15** (seluruhnya pada `S05` CLOSURE)
- Total alternatif dihasilkan: **405** (`exactThree = 135`)
- Pasangan alternatif dengan edge sebagian tumpang tindih (`overlapPairs`): **83**
- Pasangan alternatif dengan bobot seri (`tiedCostPairs`): **30**

| Skenario | ID | Reachable | Unreachable | Alternatif Dihasilkan | Closure Violation |
|---|---|---:|---:|---:|---:|
| `NORMAL` | `S00` | 25 | 0 | 75 | 0 |
| `LIGHT` | `S01` | 25 | 0 | 75 | 0 |
| `MEDIUM` | `S02` | 25 | 0 | 75 | 0 |
| `HEAVY` | `S03` | 25 | 0 | 75 | 0 |
| `SEVERE` | `S04` | 25 | 0 | 75 | 0 |
| `CLOSURE` | `S05` | 10 | 15 | 30 | 0 |

### B. Objectives `distance` & `fare` × `S00`, `S03`, `S05` (`K=3`)

- Total kasus: **150** | Reachable: **118** | Total alternatif: **354**

| Objective | Skenario | Alternatif Dihasilkan |
|---|---|---:|
| `distance` | `S00` (NORMAL) | 75 |
| `distance` | `S03` (HEAVY) | 75 |
| `distance` | `S05` (CLOSURE) | 24 |
| `fare` | `S00` (NORMAL) | 75 |
| `fare` | `S03` (HEAVY) | 75 |
| `fare` | `S05` (CLOSURE) | 30 |

### C. Hasil Validasi Ranking, Keunikan, Validitas, Closure & Edge Case

- **Ranking**: **PASS** — seluruh 759 alternatif terurut non-decreasing berdasarkan `totalCost`, dan **rank-1 selalu sama dengan biaya optimal `UcsEngine`** (toleransi `1e-6`).
- **Keunikan**: **PASS** — 0 duplikasi `routeSignature` (`routeId:direction`) dan 0 duplikasi urutan edge ID di seluruh kasus.
- **Validitas perjalanan state-expanded**: **PASS** — seluruh 759 alternatif memenuhi node asal/tujuan tepat, konektivitas edge kontinu, tanpa siklus, transisi `BOARD_NEW -> FIRST_RIDE -> CONTINUE_RIDE* -> ALIGHT_AFTER_RIDE` valid, serta konsistensi jarak/waktu/tarif/transfer.
- **Closure validation**: **PASS** — **0 closure violation** pada `S05`; 15 OD tak terjangkau di `S05` (termasuk referensi `N065->N043`) secara tepat mengembalikan daftar kosong (selaras dengan `UcsEngine.found == false`).
- **Edge cases**: **PASS** — origin/destination tidak dikenal, `origin == destination`, lokasi tidak terlayani, `maxAlternatives <= 0`, `maxCandidates <= 0`, serta `S05` unreachable semuanya mengembalikan `[]`. Pengujian `K=50` dengan `maxCandidates=40` pada `N065->N043` mengembalikan **5** rute unik valid tanpa padding atau duplikasi.
- **Imutabilitas graf dasar**: **PASS** — `costTime`, `costDistance`, `costFare`, dan `congestionFactor` pada seluruh 4.634 edge tidak berubah setelah eksekusi Yen berulang.

---

## 4. Benchmark Performa (`K=3` vs `K=5`)

Pengukuran dilakukan pada 25 OD × 6 skenario (`S00`–`S05`) = **150 eksekusi** untuk masing-masing nilai `K` (`maxYenCandidates = 300`, objective `time`):

| Konfigurasi | Runs | Total Alternatif | Rata-rata (ms) | Median (ms) | P95 (ms) | Maks (ms) | Total Waktu (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`K = 3`** | 150 | 405 | **25,924** | 10,103 | 95,512 | 158,916 | 3.888,7 |
| **`K = 5`** | 150 | 675 | **91,775** | 52,853 | 354,109 | 660,569 | 13.766,3 |

- **Memori proses (RSS)**: `197,4 MB` → `211,3 MB` (`+13,9 MB` setelah 300 eksekusi benchmark).
- **Performa caching `RouteSearchController`** (`N065->N043`, `S03`, `K=5`):
  - Panggilan pertama (compute Yen): **`249,259 ms`**
  - Panggilan ulang dengan parameter sama (cache hit): **`0,183 ms`** (`yenAnalysisRunCount` tetap `1`, ~1.362× lebih cepat).
- **Implikasi arsitektur**: `K=5` rata-rata ~3,5× lebih lambat dari `K=3` (maks ~661 ms), sehingga keputusan **14G.35** untuk memisahkan Yen dari pencarian utama terbukti tepat secara empiris.

---

## 5. Mismatch & File yang Diubah

- **Mismatch ditemukan**: **0** pada seluruh pengujian internal, Dynamic Traffic, integrasi, dan regresi.
- **Perubahan kode produksi**: **TIDAK ADA** (`lib/` tidak diubah; UCS, Greedy, Yen, Dynamic Traffic, dataset, dan fixture Python utuh).
- **File ditambahkan**:
  - [yen_v120_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_validation_test.dart)
  - `14G37_YEN_VALIDATION_REPORT.md` (laporan ini)

---

## 6. Hasil Regression Test & Static Analysis

| Pengujian | Hasil |
|---|---|
| `test/yen_v120_validation_test.dart` (validasi baru + benchmark) | **PASS — 5/5 (24s)** |
| Suite gabungan 12 file (`alternative_engine_test`, `alternative_engine_v110_test`, `yen_repositioning_test`, `multi_algorithm_geometry_test`, `dynamic_traffic_engine_test`, `dynamic_traffic_geometry_test`, `route_geometry_service_test`, `route_geometry_service_v110_test`, `graph_repository_test`, `graph_repository_v110_test`, `python_dart_parity_v120_ucs_test`, `python_dart_parity_v120_greedy_test`) | **PASS — 218/218 (48s, exit code 0)** |
| Total keseluruhan pengujian 14G.37 | **223 / 223 PASS** |
| `flutter analyze` | **PASS — No issues found! (17,1s)** |

---

## 7. Status Akhir

- **Internal Algorithm Validation**: **`PASS`**
- **Python–Dart Parity (v1.2.0)**: **`BLOCKED`** *(menunggu ekspor fixture referensi Yen v1.2.0 dari Python asli)*
- **Integration Validation**: **`PASS`**
