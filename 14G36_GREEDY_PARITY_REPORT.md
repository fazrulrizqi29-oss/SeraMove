# Laporan Validasi Parity Python–Dart Greedy v1.2.0 (14G.36)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Kondisi awal**: Setelah tahap **14G.35 — Yen Repositioning & Alternative Route Integration** selesai.
- **Dataset**: `assets/data_v1_2_0` (72 lokasi, 55 terlayani, 2.970 pasangan OD berarah)
- **Referensi Python v1.2.0**:
  - `test/fixtures/python_reference_v120/dynamic_traffic_time_results_v120.json` (35.640 total baris; **17.820 Greedy**, 17.820 UCS)
  - `test/fixtures/python_reference_v120/distance_fare_regression_results_v120.json` (35.640 total baris; **17.820 Greedy**, 17.820 UCS)
- **Status akhir**: **PASS** (**35.640 / 35.640** record Greedy cocok — **100,0000%**, **0 mismatch**; seluruh **51/51** regression test PASS)

---

## 1. Audit Implementasi

File yang diperiksa secara langsung pada tahap 14G.36:

- [greedy_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/greedy_engine.dart) — menggunakan `MinPriorityQueue<String>` dengan prioritas **murni heuristic `h(n)`** (`TransportHeuristic.estimate`), `discovered.add(next)` saat enqueue, `expanded.add(current)` saat dequeue, dan meneruskan `scenario` serta `trafficPlan` ke `TrafficEngine.outgoingEdges(...)`. Total biaya dihitung dari akumulasi `edge.cost(objective)` pada lintasan hasil.
- [ucs_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/ucs_engine.dart) — menggunakan biaya akumulatif `g(n)` sebagai prioritas dan dijadikan pembanding **khusus** untuk menghitung status `optimal` dan `optimality_gap_percent` terhadap biaya optimal.
- [transport_heuristic.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/transport_heuristic.dart) — Haversine (`earthRadiusKm = 6371.0088`, `referenceSpeedKmh = 40.0`) untuk `distance` dan `time`; untuk `fare`, `0` pada node `onboard`/`alighting` dan `fareGeneralIdr` untuk node lain.
- [dynamic_route_search_service.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/services/dynamic_route_search_service.dart) — menjalankan `GreedyEngine` menggunakan `normalPlan` (`S00`) sebagai baseline miliknya sendiri dan `plan` aktif yang sama dengan `UcsEngine`; `searchAlternatives(...)` tetap terpisah sesuai arsitektur 14G.35.
- [route_result.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/route_result.dart) & [graph_edge.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/models/graph_edge.dart) — perhitungan `distanceKm`, `timeMinutes`, `fareGeneralIdr`, `fareStudentIdr`, `transferCount`, dan `routeIds` konsisten dengan metrik referensi Python.
- [python_dart_parity_v120_greedy_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_greedy_test.dart) — memfilter ketat `row['algorithm'].toString() == 'Greedy'` pada kedua fixture Python v1.2.0 dan **tidak** menggunakan hasil UCS sebagai expected route Greedy.
- [python_dart_parity_v120_ucs_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_ucs_test.dart) — tetap utuh dan tidak diubah.

**Hasil audit**: Tidak ditemukan bug atau penyimpangan logika pada `GreedyEngine`, `TrafficEngine`, `TransportHeuristic`, maupun integrasi Dynamic Traffic pasca-14G.35.

---

## 2. Jumlah Referensi Python & Distribusi Skenario / Objective

> **Catatan penamaan skenario**: Di fixture Python v1.2.0, skenario ke-5 (`S04`) bernama **`SEVERE`** (bukan `EXTREME`).

### A. `dynamic_traffic_time_results_v120.json` (Objective: `time`, 2.970 pasangan OD unik)

| Skenario | ID | Record | Found | Unreachable | Optimal (Greedy = UCS) | Rerouted | Closure Violation | Match | Mismatch |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `NORMAL` | `S00` | 2.970 | 2.970 | 0 | 601 | 0 | 0 | 2.970 | 0 |
| `LIGHT` | `S01` | 2.970 | 2.970 | 0 | 588 | 0 | 0 | 2.970 | 0 |
| `MEDIUM` | `S02` | 2.970 | 2.970 | 0 | 589 | 0 | 0 | 2.970 | 0 |
| `HEAVY` | `S03` | 2.970 | 2.970 | 0 | 570 | 0 | 0 | 2.970 | 0 |
| `SEVERE` | `S04` | 2.970 | 2.970 | 0 | 573 | 0 | 0 | 2.970 | 0 |
| `CLOSURE` | `S05` | 2.970 | 1.238 | 1.732 | 134 | 990 | 0 | 2.970 | 0 |
| **Subtotal** | — | **17.820** | **16.088** | **1.732** | **3.055** | **990** | **0** | **17.820** | **0** |

### B. `distance_fare_regression_results_v120.json` (Objectives: `distance` & `fare`, 2.970 pasangan OD unik)

| Objective | Skenario | ID | Record | Found | Unreachable | Optimal | Rerouted | Closure Violation | Match | Mismatch |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `distance` | `NORMAL` | `S00` | 2.970 | 2.970 | 0 | 254 | 0 | 0 | 2.970 | 0 |
| `distance` | `HEAVY` | `S03` | 2.970 | 2.970 | 0 | 254 | 0 | 0 | 2.970 | 0 |
| `distance` | `CLOSURE` | `S05` | 2.970 | 991 | 1.979 | 110 | 842 | 0 | 2.970 | 0 |
| `fare` | `NORMAL` | `S00` | 2.970 | 2.970 | 0 | 2.970 | 0 | 0 | 2.970 | 0 |
| `fare` | `HEAVY` | `S03` | 2.970 | 2.970 | 0 | 2.970 | 0 | 0 | 2.970 | 0 |
| `fare` | `CLOSURE` | `S05` | 2.970 | 1.289 | 1.681 | 1.289 | 1.073 | 0 | 2.970 | 0 |
| **Subtotal** | — | — | **17.820** | **15.160** | **2.660** | **7.847** | **1.915** | **0** | **17.820** | **0** |

### C. Total Gabungan

- **Total referensi Python Greedy**: **35.640**
- **Total record dibandingkan**: **35.640** (`17.820` `time` + `8.910` `distance` + `8.910` `fare`)
- **Total match**: **35.640**
- **Total mismatch**: **0**
- **Persentase parity**: **100,0000%**

---

## 3. Metrik & Toleransi yang Diverifikasi

- **Suite `time`**: `affected_state_edges`, `affected_geometries`, `found`, `normal_routes`, `normal_time`, `normal_path_blocked`, `time_without_rerouting`, `rerouted`, `time_saved`, `closure_violation`, `valid_journey` (termasuk `YenEngine.validJourney`), `routes`, `distance_km`, `time_minutes`, `fare_general`, `fare_student`, `transfers`, `optimal`, dan `optimality_gap_percent`.
- **Suite `distance`/`fare`**: `affected_state_edges`, `found`, `closure_violation`, `rerouted`, `baseline_cost`, `valid_journey`, `cost`, `routes`, `distance_km`, `time_minutes`, `fare_general`, `fare_student`, dan `optimal`.
- **Toleransi numerik**:
  - Nilai numerik float (`distance_km`, `time_minutes`, `cost`, dll.): **`1e-5`** (konsisten dengan `python_dart_parity_v120_ucs_test.dart`).
  - Status `optimal` (`|actualCost - ucsOptimalCost| <= optimalTolerance`): **`1e-6`** (selaras dengan definisi Python pada kedua fixture).
  - `optimality_gap_percent`: **`1e-4`**.

---

## 4. Contoh Mismatch, Penyebab & Riwayat Perbaikan

- **Pada eksekusi validasi 14G.36 ini**: **0 mismatch** ditemukan pada seluruh **35.640** record Greedy.
- **Catatan historis (sudah diselesaikan pada tahap 14G.34 sebelum 14G.35)**:
  - File test lama pra-14G.34 sempat memfilter `row['algorithm'] == 'UCS'` alih-alih `'Greedy'` (sudah diperbaiki di 14G.34).
  - Toleransi flag `optimal` sempat bernilai `1e-5` yang menyebabkan 220 false mismatch pada `distance` (selisih aktual `1.2000e-6` s.d. `9.6923e-6`, sedangkan `max |diff|` baris `optimal == True` di fixture Python adalah `6.9356e-7`), lalu dikalibrasi menjadi **`1e-6`**.

---

## 5. File yang Diubah pada Tahap 14G.36

- **Ditambahkan**: `14G36_GREEDY_PARITY_REPORT.md` (laporan ini).
- **Tidak diubah**: seluruh kode produksi (`lib/`), `greedy_engine.dart`, `ucs_engine.dart`, `yen_engine.dart`, `traffic_engine.dart`, UI, arsitektur reposisi Yen 14G.35, seluruh dataset (`assets/data_v1_2_0`), seluruh fixture Python, dan seluruh file test.

---

## 6. Hasil Regression Test (Pasca-14G.35)

Eksekusi aktual:
`flutter test test/python_dart_parity_v120_greedy_test.dart test/greedy_engine_test.dart test/dynamic_traffic_engine_test.dart test/dynamic_route_search_service_test.dart test/yen_repositioning_test.dart test/python_dart_parity_v120_ucs_test.dart --reporter expanded`

| File Test | Jumlah Test | Hasil |
|---|---:|---|
| `test/python_dart_parity_v120_greedy_test.dart` | 2 *(35.640 record)* | **PASS** |
| `test/greedy_engine_test.dart` | 14 | **PASS** |
| `test/dynamic_traffic_engine_test.dart` | 16 | **PASS** |
| `test/dynamic_route_search_service_test.dart` | 10 | **PASS** |
| `test/yen_repositioning_test.dart` | 8 | **PASS** |
| `test/python_dart_parity_v120_ucs_test.dart` | 1 *(17.820 record)* | **PASS** |
| **Total** | **51** | **51 / 51 PASS (exit code 0, 37s)** |

Output kunci dari eksekusi aktual:
```text
GREEDY TIME PARITY: scenarios={NORMAL: 2970, LIGHT: 2970, MEDIUM: 2970, HEAVY: 2970, SEVERE: 2970, CLOSURE: 2970} | matched=17820/17820
GREEDY DISTANCE/FARE PARITY: dist={distance|NORMAL: 2970, distance|HEAVY: 2970, distance|CLOSURE: 2970, fare|NORMAL: 2970, fare|HEAVY: 2970, fare|CLOSURE: 2970} | matched=17820/17820
00:37 +51: All tests passed!
```

---

## 7. Status Akhir

- **FINAL STATUS: PASS**
- **Greedy Python–Dart Parity v1.2.0**: **35.640 / 35.640 (100,0000%)** — tanpa merusak UCS, Yen (14G.35), Dynamic Traffic, maupun fitur SeraMove lainnya.
