# Laporan Validasi Parity Python–Dart Yen's K-Shortest Paths v1.2.0 (14G.37)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Dataset**: `assets/data_v1_2_0` (72 lokasi, 55 terlayani, 1.168 node, 4.634 edge, 2.970 pasangan OD berarah)
- **Direktori referensi Python v1.2.0**: `test/fixtures/python_reference_v120/`
- **Perubahan kode produksi**: **Tidak ada** (tidak ada patch pada `lib/`, dataset, fixture Python, maupun test lama)
- **Status akhir (Python–Dart Parity v1.2.0)**: **`BLOCKED`** — fixture referensi Python khusus **Yen v1.2.0** belum tersedia.

> **Ringkasan Eksekutif Status**
> - **Python–Dart Parity Yen v1.2.0**: **`BLOCKED`** (tidak ada baris/file referensi Yen di `test/fixtures/python_reference_v120/`). Laporan ini **tidak** mengklaim parity Python–Dart v1.2.0 untuk Yen.
> - **Validasi Internal Matematis, Ranking, Keunikan, Dynamic Traffic & Closure v1.2.0**: **`PASS`** (`7/7` test pada `test/yen_v120_internal_validation_test.dart`, termasuk 216 kasus berstrata + scan 100 OD `S05 CLOSURE`).
> - **Regresi Yen v1.1.0 (static traffic), graph, geometry, dynamic traffic & UCS v1.2.0**: **`PASS`** (`331/331` test lulus pada 11 file test).

---

## 1. Audit Implementasi Yen & Komponen Terkait

File yang diaudit:
- [yen_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/yen_engine.dart)
- [ucs_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/ucs_engine.dart)
- [greedy_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/greedy_engine.dart)
- [route_result.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/route_result.dart)
- [graph_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/graph_repository.dart)
- [dynamic_traffic_repository.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/repositories/dynamic_traffic_repository.dart)
- [dynamic_route_search_service.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/services/dynamic_route_search_service.dart)
- [route_search_controller.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/controllers/route_search_controller.dart)
- [alternative_routes_panel.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/alternative_routes_panel.dart)
- [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart)
- [traffic_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/traffic_engine.dart)
- [pareto_filter.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/pareto_filter.dart)
- [seramove_screen.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/screens/seramove_screen.dart)

### Ringkasan Cara Kerja `YenEngine`
- **Signature**: `YenEngine.search({originId, destinationId, objective = OptimizationObjective.time, scenario, trafficPlan, maxAlternatives = 3, maxCandidates = 300})`
- **Konfigurasi dataset v1.2.0** (`assets/data_v1_2_0/transport_config.json`): `max_alternatives = 3`, `max_yen_candidates = 300`.
- **Pencarian jalur dasar & spur (`_shortestPath`)**: Dijkstra dengan `MinPriorityQueue<String>` melalui `TrafficEngine(repository).outgoingEdges(current, scenario: scenario, trafficPlan: trafficPlan)`. Edge yang ditutup pada `trafficPlan` atau `scenario` langsung dilewati (`adjustEdge` mengembalikan `null`).
- **Pembentukan kandidat**:
  - Jalur pertama `first` dicari tanpa `blockedNodes`/`blockedEdges`.
  - Iterasi hingga `checked < maxCandidates`: kandidat `current` dimasukkan ke `accepted`, dan untuk setiap indeks spur `i` sepanjang `current.nodes`, dibentuk `rootNodes`, `rootEdges`, `blockedNodes = rootNodes.take(i).toSet()`, serta `blockedEdges` berisi edge ke-`i` dari seluruh jalur di `accepted` yang memiliki prefix node identik (`_samePrefix`).
  - Spur dicari ulang dari `rootNodes.last` ke `goal`; gabungan `combinedNodes` wajib merupakan lintasan sederhana (`combinedNodes.toSet().length == combinedNodes.length`).
  - Biaya kandidat dihitung ulang dengan `_cost(combinedEdges, objective)` memakai instance `GraphEdge` yang sudah disesuaikan bobot lalu lintasnya.
- **Deduplikasi dua lapis**:
  1. **Deduplikasi lintasan node**: `knownPaths` berbasis `nodes.join('|')` sebelum dimasukkan ke `candidateQueue`.
  2. **Deduplikasi signature trayek**: `signatures` berbasis `YenEngine.routeSignature(edges)` = sequence `'${edge.routeId}:${edge.direction}'` pada edge `isBoarding`.
- **Validitas perjalanan (`YenEngine.validJourney`)**: memastikan FSM state-expanded ketat (`boarding` -> minimal 1 `ride` -> `alighting`, tidak ada `boarding` bersarang, tidak berada dalam keadaan `riding` saat `access`/`egress`/`transfer`, dan berakhir dalam keadaan `!riding` dengan `totalRideCount > 0`).
- **Metrik `RouteResult`**:
  - `distanceKm`: jumlah `edge.distanceKm`
  - `timeMinutes`: jumlah `edge.costTime` (termasuk faktor kemacetan `DynamicTrafficPlan`)
  - `fareGeneralIdr`: jumlah `edge.fareGeneralIdr`
  - `fareStudentIdr`: jumlah `edge.fareStudentIdr`
  - `boardingCount`: jumlah `edge.boardingCount`
  - `transferCount`: `boardingCount > 0 ? boardingCount - 1 : 0`
  - `routeIds`: daftar `edge.routeId` pada setiap edge `isBoarding` (tanpa arah `direction`)

### Temuan Audit Kode (Non-Blocking)
1. **`expandedNodes` selalu `0`**: baris `yen_engine.dart:228` mengisi `expandedNodes: 0` sehingga metrik node ekspansi Yen belum tercatat.
2. **Alokasi `TrafficEngine(repository)` berulang**: baris `yen_engine.dart:42` membuat instance `TrafficEngine` baru di setiap pemanggilan `_shortestPath` (hingga puluhan/ratusan kali per panggilan `YenEngine.search`).
3. **`executionTimeMs` bersifat kumulatif**: baris `yen_engine.dart:229` merekam `stopwatch.elapsedMicroseconds / 1000` saat masing-masing rank diterima (bukan durasi inkremental per alternatif).
4. **Potensi label ganda di UI (`AlternativeRoutesPanel`)**: `YenEngine.routeSignature` membedakan `(routeId, direction)`, tetapi tabel UI menampilkan `alternatives[i].routeIds.join(' -> ')` tanpa arah. Pada pengujian internal v1.2.0 ditemukan **52 dari 198** kasus reachable memiliki dua alternatif berbeda signature tetapi label tampilan identik (mis. `01 -> 04`).
5. **Default `includeAlternatives` berbeda antar layer**:
   - `RouteSearchController.search({bool includeAlternatives = false})` **tidak** otomatis menjalankan Yen (sesuai arsitektur target).
   - `DynamicRouteSearchService.search({bool includeAlternatives = true})` masih memiliki default `true` untuk pemanggil langsung di luar controller.
6. **Ketidaksinkronan minor `maxAlternatives` di jalur opsional `controller.search(includeAlternatives: true)`**: pada v1.2.0, `RouteSearchController.search()` tidak meneruskan `_selectedMaxAlternatives` ke `DynamicRouteSearchService.search(...)` sehingga fallback ke `config.maxAlternatives` (`3`), sementara jalur utama terpisah `analyzeAlternatives()` sudah meneruskan `_selectedMaxAlternatives` dengan benar.
7. **Nama skenario `S04` pada dataset v1.2.0**: dataset mendefinisikan `S04` sebagai **`SEVERE`** (`factor = 3.0`), bukan `EXTREME`.
8. **Catatan `test/yen_repositioning_test.dart` test 05**: menggunakan pasangan `N002 -> N003` pada `S05/time` yang ternyata **unreachable** di v1.2.0 (0 rute dikembalikan sehingga loop asersi berjalan 0 kali). Validasi penutupan reachable kini sudah tercakup penuh di `test/yen_v120_internal_validation_test.dart` test 05 (49 kasus reachable, 147 alternatif, 0 pelanggaran).

---

## 2. Ketersediaan Referensi Python v1.2.0

Pemeriksaan langsung isi `test/fixtures/python_reference_v120/` (ukuran file dan penghitungan field `"algorithm"` dengan `Select-String`):

| File | Ukuran (bytes) | Jumlah Baris | Isi `"algorithm"` | Referensi Yen? |
|---|---:|---:|---|---|
| `dynamic_traffic_time_results_v120.json` | 41.386.906 | 35.640 | `UCS`: 17.820, `Greedy`: 17.820 | **Tidak** |
| `distance_fare_regression_results_v120.json` | 22.519.152 | 35.640 | `UCS`: 17.820, `Greedy`: 17.820 | **Tidak** |
| `traffic_segment_coverage_v120.json` | 42.509 | 234 | *(metadata cakupan segmen)* | **Tidak** |
| `traffic_acceptance_checklist_v120.json` | 1.002 | 11 | *(checklist penerimaan)* | **Tidak** |

Pencarian file fixture lain yang memuat kata `yen`, `alt`, atau `k_short` di seluruh `test/fixtures/` hanya menemukan referensi **v1.1.0** di `test/fixtures/python_reference_v110/` (`state_alternative_results_v110.json`, dsb.) yang bersifat **static traffic v1.1.0**, bukan Dynamic Traffic v1.2.0.

Selain itu, `assets/data_v1_2_0/dataset_metadata.json` mengonfirmasi bahwa ekspor Python v1.2.0 hanya mencatat `time_objective_tests: 35640`, `distance_fare_regression_tests: 35640`, `total_algorithm_tests: 71280` (semuanya UCS & Greedy), dan `transport_config.json` mencantumkan `"algorithms": ["UCS", "Greedy Best-First Search"]`.

### Kebutuhan Data Referensi Python Yen v1.2.0 (Agar Status Bisa Dibuka dari `BLOCKED`)
Disarankan menambahkan file baru (tanpa mengubah fixture lama), misalnya `test/fixtures/python_reference_v120/yen_alternatives_results_v120.json`, yang memadukan skema `state_alternative_results_v110.json` dengan konteks Dynamic Traffic v1.2.0:

| Field | Tipe | Keterangan |
|---|---|---|
| `alternative_id` | string | ID unik baris referensi |
| `dataset_version` | string | `"1.2.0"` |
| `origin_id`, `destination_id` | string | Pasangan OD (minimal subset berstrata yang mencakup reachable, unreachable, direct, multi-transfer, serta `S05` closure reachable & unreachable) |
| `objective` | string | `"time"`, `"distance"`, `"fare"` |
| `scenario_id`, `scenario` | string | `S00/NORMAL`, `S01/LIGHT`, `S02/MEDIUM`, `S03/HEAVY`, `S04/SEVERE`, `S05/CLOSURE` |
| `selected_geometries`, `affected_geometries`, `affected_state_edges` | list / int | Konsistensi `DynamicTrafficPlan` |
| `max_alternatives`, `max_yen_candidates` | int | Mis. `K = 3` dan `K = 5`, `max_yen_candidates = 300` |
| `found`, `alternative_rank` | bool / int | Status ditemukan dan peringkat `1..K` |
| `route_signature`, `route` | string | Format `routeId:direction` dipisah `|` dan label `routeIds` |
| `edge_ids` / `path_node_count` / `path_edge_count` | list / int | Opsional untuk verifikasi topologi identik |
| `total_cost`, `distance_km`, `time_minutes` | float | Presisi minimal 6 desimal |
| `fare_general_idr`, `fare_student_idr` | int | Tarif umum dan pelajar |
| `boarding_count`, `transfer_count`, `ride_edge_count` | int | Metrik perjalanan |
| `valid_journey`, `closed_edge_violations` | bool / int | Harus `true` dan `0` |
| `deduplication_rule` | string | `"node_path + route_direction_signature"` |

---

## 3. Metode Pengujian Internal v1.2.0

Karena referensi Python v1.2.0 khusus Yen belum tersedia, dibuat suite pengujian mandiri baru tanpa memodifikasi kode produksi:
- [yen_v120_internal_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_internal_validation_test.dart) (`7/7 PASS`, 46 detik)

Cakupan uji:
1. **Verifikasi konfigurasi & nama skenario v1.2.0** (`S00`–`S05`, `1.168` node, `4.634` edge, `maxAlternatives=3`, `maxYenCandidates=300`).
2. **Validasi berstrata 12 OD × 3 objective × 6 skenario = 216 kasus (`K = 5`)**:
   - Kesesuaian status `found` dan biaya Rank-1 terhadap `UcsEngine` (toleransi `1e-6`).
   - Keunikan lintasan node (`path`) dan keunikan `routeSignature`.
   - Urutan ranking biaya non-decreasing (`cost[i] >= cost[i-1] - 1e-9`).
   - Rekomputasi independen dari edge dasar + `TrafficEngine.adjustEdge`: `distanceKm`, `timeMinutes`, `fareGeneralIdr`, `fareStudentIdr`, `boardingCount`, `transferCount`, dan `totalCost` (toleransi `1e-6`).
   - FSM state-expanded penuh (continuity, eksistensi edge, `FIRST_RIDE`/`CONTINUE_RIDE`/`BOARD_NEW`/`ALIGHT_AFTER_RIDE`, tanpa cycle).
   - Verifikasi nol pelanggaran closure pada `S05`.
   - Deteksi ambiguitas label UI (`routeIds.join(' -> ')` tanpa `direction`).
3. **Konsistensi prefix `K` & `K > rute tersedia`**: uji `K = 1, 2, 3, 5, 8` terhadap `K = 20` pada 4 kombinasi OD/objective/skenario.
4. **Edge cases**: origin/destination tidak valid, lokasi tidak terlayani, origin == destination, `maxAlternatives <= 0`, `maxCandidates <= 0`, dan OD unreachable di `S05`.
5. **Scan `S05 CLOSURE` 100 pasangan OD (`objective = time`, `K = 3`)**.
6. **Benchmark performa & memori** (`UCS`, `Greedy`, `Yen K=1,3,5,8`, RSS delta, serta timing cache hit vs cold call pada `RouteSearchController`).
7. **Imutabilitas bobot `GraphRepository`** sebelum dan sesudah seluruh skenario Yen dijalankan.

---

## 4. Hasil Validasi Internal & Dynamic Traffic v1.2.0

### A. Validasi Berstrata (`K = 5`, 216 kasus)
- **Total kasus**: `216` (`12 OD × 3 objective × 6 skenario`)
- **Reachable**: `198` kasus -> **`990` alternatif dihasilkan** (`histogram = {5: 198, 0: 18}`)
- **Unreachable**: `18` kasus -> `0` alternatif (100% cocok dengan `UcsEngine`)
- **Kasus < K pada OD reachable**: `0`
- **Duplikasi lintasan node**: `0`
- **Duplikasi `routeSignature`**: `0`
- **Pelanggaran urutan ranking**: `0`
- **Mismatch jarak / waktu / tarif umum / tarif pelajar / transfer / `totalCost`**: `0`
- **Perjalanan tidak valid (FSM / continuity / cycle)**: `0`
- **Mismatch Rank-1 vs UCS optimum**: `0`
- **Pelanggaran closure (`S05`)**: `0`
- **Ambiguitas label tampilan `routeIds.join(' -> ')`**: **`52` kasus** (dua alternatif sah dengan `routeSignature` berbeda arah, tetapi label tanpa arah sama; contoh: `N002->N021 [S00/fare]` dengan `label="01 -> 04"` / `sig="01:outbound|04:outbound"` dan `label="02 -> 04"` / `sig="02:outbound|04:outbound"`).

### B. Konsistensi Prefix `K` & `K > Rute Tersedia` (`K = 20`, `maxCandidates = 300`)
- `N065 -> N043 [S00/time]`: mengembalikan **`18`** rute (< 20, berhenti bersih tanpa duplikasi).
- `N065 -> N043 [S03/time]`: mengembalikan **`15`** rute (< 20).
- `N002 -> N003 [S00/distance]`: mengembalikan **`20`** rute.
- `N002 -> N003 [S05/time]`: mengembalikan **`0`** rute (unreachable).
- Seluruh `K ∈ {1, 2, 3, 5, 8}` merupakan **prefix eksak** (lintasan node & `totalCost`) dari hasil `K = 20`.

### C. Scan `S05 CLOSURE` (100 pasangan OD, `time`, `K = 3`)
- **Dipindai**: `100` pasangan OD
- **Reachable**: `49` -> **`147` alternatif**
- **Unreachable**: `51` -> `0` alternatif
- **Pelanggaran closure**: **`0`**
- **Perjalanan tidak valid**: **`0`**
- **Mismatch Rank-1 vs UCS**: **`0`**

### D. Validasi Edge Case
Seluruh kasus berikut mengembalikan daftar kosong tanpa exception:
- Origin tidak valid (`INVALID`), destination tidak valid (`INVALID`)
- Origin == destination (`N065 -> N065`)
- Origin atau destination `uncovered`
- `maxAlternatives = 0`, `maxAlternatives = -3`, `maxCandidates = 0`
- `N065 -> N043` pada `S05 CLOSURE` (unreachable sesuai UCS)

---

## 5. Validasi Integrasi Aplikasi

Diverifikasi melalui audit kode dan suite `test/yen_repositioning_test.dart` (`8/8 PASS`):
1. **Yen tidak berjalan otomatis saat pencarian utama**: `RouteSearchController.search()` default `includeAlternatives = false`; `yenAnalysisRunCount == 0` setelah `search()`.
2. **Yen dapat dipanggil terpisah**: `RouteSearchController.analyzeAlternatives(...)` memanggil `DynamicRouteSearchService.searchAlternatives(...)` pada v1.2.0 (atau `YenEngine` langsung pada legacy).
3. **Ditampilkan di Analisis Alternatif Rute**: `AlternativeRoutesPanel` menampilkan tabel (`No.`, `Alternatif Rute`, `Jarak`, `Waktu`, `Tarif`, `Transfer`, `Total Cost`, `Aksi`) serta kartu detail saat baris dipilih.
4. **Tidak menggantikan hasil UCS**: `identical(controller.ucsResult, ucsBefore)` dan `identical(controller.greedyResult, greedyBefore)` tetap `true` setelah `analyzeAlternatives()` maupun `selectAlternativeForPreview()`.
5. **Pembatalan hasil lama saat parameter berubah**: perubahan `origin`, `destination`, `swap`, `objective`, `scenario`, `mode`, `maxAlternatives`, atau `reset` menaikkan `_analysisRequestId` dan membersihkan `_alternatives`, `_paretoResult`, `_previewedAlternative`, dan `_lastAlternativesCacheKey`.
6. **Pratinjau peta**: `TransportMapView` menggambar polyline ungu putus-putus dan chip penutup pratinjau untuk `previewedAlternative` tanpa mengubah layer UCS/Greedy.
7. **Tidak ada duplikasi rute**: `YenEngine` menduplikasi `knownPaths` (node sequence) dan `routeSignature` (`routeId:direction`), dengan rekomendasi minor untuk menampilkan arah `direction` di UI agar tidak terjadi label ambigu.

---

## 6. Performa Algoritma

Pengukuran pada 10 pasangan OD representatif di dataset v1.2.0 (`1.168` node, `4.634` edge, `maxCandidates = 300`):

| Algoritma / Konfigurasi | Avg (ms) | Min (ms) | Max (ms) | Avg Alternatif |
|---|---:|---:|---:|---:|
| `UCS` | 0,783 | — | — | 1,0 |
| `Greedy` | 0,319 | — | — | 1,0 |
| `Yen (K = 1)` | 0,801 | 0,159 | 1,549 | 1,0 |
| `Yen (K = 3)` | 15,961 | 3,396 | 66,640 | 3,0 |
| `Yen (K = 5)` | 78,996 | 11,417 | 292,117 | 5,0 |
| `Yen (K = 8)` | 269,910 | 32,512 | 988,603 | 8,0 |

- **Memori (RSS)**: `before = 214,00 MB`, `after = 211,26 MB` (`delta = -2,74 MB`; tidak ada kebocoran memori persisten).
- **Efektivitas cache `RouteSearchController.analyzeAlternatives(K=5)`**:
  - Cold run: **`175,460 ms`** (`yenAnalysisRunCount = 1`)
  - Cache hit (parameter identik): **`0,101 ms`** (`yenAnalysisRunCount` tetap `1`, **>1.700× lebih cepat**).
- **Karakteristik skalabilitas**: waktu tumbuh tajam terhadap `K` (K=1 -> 0,8 ms, K=3 -> 16 ms, K=5 -> 79 ms, K=8 -> 270 ms, max ~989 ms) karena setiap kandidat memicu Dijkstra penuh untuk setiap indeks spur dan pemindaian linear `accepted` di dalam graph `1.168` node / `4.634` edge. Hal ini menegaskan pentingnya memisahkan Yen dari pencarian utama serta mempertahankan caching.

---

## 7. File yang Diubah & Ditambahkan

- **Ditambahkan**:
  - [yen_v120_internal_validation_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_v120_internal_validation_test.dart) — test validasi internal matematis, ranking, keunikan, edge cases, scan 100 OD `S05`, dan benchmark performa.
  - [14G37_YEN_PARITY_REPORT.md](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/14G37_YEN_PARITY_REPORT.md) — laporan ini.
- **Tidak diubah**: seluruh kode produksi (`lib/`), `ucs_engine.dart`, `greedy_engine.dart`, `yen_engine.dart`, `traffic_engine.dart`, `graph_repository.dart`, `dynamic_traffic_repository.dart`, `dynamic_route_search_service.dart`, seluruh dataset (`assets/data_v1_2_0`), seluruh fixture Python (`test/fixtures/`), serta seluruh file test lama.
- **Catatan backup**: karena tidak ada file lama yang dipatch, tidak diperlukan file backup modifikasi baru.

---

## 8. Hasil Regression Test & Static Analysis

| Pemeriksaan / Test Suite | Hasil |
|---|---|
| `dart format test/yen_v120_internal_validation_test.dart` | **PASS** (1 file formatted) |
| `flutter analyze test/yen_v120_internal_validation_test.dart` | **PASS — No issues found!** |
| `test/yen_v120_internal_validation_test.dart` (7 test) | **PASS — 7/7** (46s) |
| Gabungan 11 suite regresi: `yen_repositioning_test.dart`, `alternative_engine_test.dart`, `alternative_engine_v110_test.dart`, `python_dart_parity_v110_test.dart` *(termasuk parity Yen v1.1.0)*, `dynamic_traffic_engine_test.dart`, `dynamic_route_search_service_test.dart`, `route_search_controller_test.dart`, `dynamic_traffic_geometry_test.dart`, `graph_repository_v110_test.dart`, `route_geometry_service_v110_test.dart`, `python_dart_parity_v120_ucs_test.dart` *(17.820/17.820 UCS v1.2.0)* | **PASS — 331/331** (36s) |

---

## 9. Status Akhir & Tindak Lanjut

- **STATUS AKHIR 14G.37 (Python–Dart Parity Yen v1.2.0)**: **`BLOCKED`**
  - **Alasan**: belum tersedia dataset referensi hasil **Yen** pada `test/fixtures/python_reference_v120/` (hanya tersedia referensi `UCS` dan `Greedy`). Sesuai aturan validasi, tidak ada hasil pembanding yang dikarang dan parity Python–Dart v1.2.0 untuk Yen **tidak** dinyatakan `PASS`.
- **Yang sudah tervalidasi `PASS`**:
  - Validitas matematis, keunikan, ranking, metrik jarak/waktu/tarif/transfer, prefix monotonicity `K`, edge cases, dan 0 pelanggaran closure pada `YenEngine` v1.2.0.
  - Isolasi penuh Yen dari pencarian utama UCS/Greedy, caching, pembatalan stale request, tabel alternatif, dan pratinjau peta.
  - Regresi Yen v1.1.0 serta **UCS v1.2.0 parity (`17.820/17.820`)**.
- **Tindak lanjut yang disarankan**:
  1. Ekspor referensi Python v1.2.0 khusus Yen (`yen_alternatives_results_v120.json`) sesuai skema pada Bagian 2, lalu jalankan test parity Python–Dart penuh untuk membuka status `BLOCKED`.
  2. Opsional (UX): tampilkan arah `direction` (`inbound`/`outbound`) pada kolom `Alternatif Rute` di `AlternativeRoutesPanel` untuk menghilangkan 52 kasus label tampilan ambigu.
  3. Opsional (arsitektur): selaraskan default `includeAlternatives` di `DynamicRouteSearchService.search()` ke `false` dan teruskan `_selectedMaxAlternatives` bila `controller.search(includeAlternatives: true)` dipanggil pada v1.2.0.
  4. Opsional (diagnostik & efisiensi kecil): catat `expandedNodes` aktual di `YenEngine` dan angkat `final traffic = TrafficEngine(repository)` keluar dari `_shortestPath`.
