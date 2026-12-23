# Laporan Validasi Parity Python–Dart Greedy v1.2.0 (14G.34)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Dataset**: `assets/data_v1_2_0` (72 lokasi, 55 terlayani, 2.970 pasangan OD berarah)
- **Referensi Python**:
  - `test/fixtures/python_reference_v120/dynamic_traffic_time_results_v120.json` (35.640 baris; **17.820 Greedy**)
  - `test/fixtures/python_reference_v120/distance_fare_regression_results_v120.json` (35.640 baris; **17.820 Greedy**)
- **Backup file test sebelum diubah**: `C:\Users\Heru\SeraMove_Archive_20261219\14G34_backup\python_dart_parity_v120_greedy_test.dart`
- **Status akhir**: **PASS (35.640 / 35.640 referensi Greedy cocok — 100,0000%)**

---

## 1. Audit Implementasi Greedy & Penyebab Kegagalan Sebelumnya

Audit dilakukan terhadap `greedy_engine.dart`, `ucs_engine.dart`, `dynamic_route_search_service.dart`, `dynamic_traffic_repository.dart`, `route_result.dart`, `graph_edge.dart`, `transport_heuristic.dart`, dan `python_dart_parity_v120_ucs_test.dart`:

1. **`GreedyEngine`** ([greedy_engine.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/algorithms/greedy_engine.dart)):
   - Menggunakan priority queue berdasarkan heuristic `h(n)` saja (`TransportHeuristic.estimate`), bukan `g(n) + h(n)`.
   - Meneruskan parameter `trafficPlan` ke `TrafficEngine.outgoingEdges(current, scenario: scenario, trafficPlan: trafficPlan)`.
   - Menggunakan `discovered.add(next)` saat enqueue dan `expanded.add(current)` saat dequeue; menghitung `totalCost` dari jumlah `edge.cost(objective)` pada lintasan akhir.
   - Tidak ditemukan bug pada algoritma produksi `GreedyEngine`, `UcsEngine`, `TrafficEngine`, maupun `TransportHeuristic`.
2. **Akar masalah kegagalan `python_dart_parity_v120_greedy_test.dart` sebelumnya**:
   - File test lama adalah salinan dari test UCS yang masih memfilter `row['algorithm'].toString() == 'UCS'` pada baris 133, sehingga membandingkan hasil `GreedyEngine` terhadap baris referensi **UCS**.
   - Catatan penamaan skenario: dataset `v1.2.0` menggunakan nama **`SEVERE` (`S04`)** (bukan `EXTREME`).

---

## 2. Metode Pengujian

[python_dart_parity_v120_greedy_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_greedy_test.dart) ditulis ulang secara khusus untuk referensi Greedy (tanpa mengubah kode produksi):

- **Suite 1 — Dynamic Traffic Time (`17.820` baris)**:
  - Skenario: `NORMAL` (`S00`), `LIGHT` (`S01`), `MEDIUM` (`S02`), `HEAVY` (`S03`), `SEVERE` (`S04`), `CLOSURE` (`S05`).
  - Membandingkan: `affected_state_edges`, `affected_geometries`, `found`, `normal_routes`, `normal_time`, `normal_path_blocked`, `time_without_rerouting`, `rerouted`, `time_saved`, `closure_violation`, `valid_journey` (termasuk `YenEngine.validJourney`), `routes`, `distance_km`, `time_minutes`, `fare_general`, `fare_student`, `transfers`, `optimal`, dan `optimality_gap_percent`.
  - Baseline `normalResult` dihitung dari `GreedyEngine` (bukan UCS). Status `optimal` dan `optimality_gap_percent` dibandingkan terhadap biaya optimal `UcsEngine` pada plan yang sama.
- **Suite 2 — Distance & Fare Regression (`17.820` baris)**:
  - Objective: `distance` (8.910 baris) dan `fare` (8.910 baris).
  - Skenario: `NORMAL` (`S00`), `HEAVY` (`S03`), `CLOSURE` (`S05`).
  - Membandingkan: `affected_state_edges`, `found`, `closure_violation`, `rerouted`, `baseline_cost`, `valid_journey`, `cost`, `routes`, `distance_km`, `time_minutes`, `fare_general`, `fare_student`, dan `optimal`.
- **Toleransi numerik**:
  - Perbandingan nilai float yang dibulatkan 6 desimal di JSON (`distance_km`, `time_minutes`, `cost`, dll.): `1e-5` (konsisten dengan test parity UCS).
  - Perbandingan flag `optimal` (`|actualCost - ucsOptimalCost| <= optimalTolerance`): **`1e-6`** (diverifikasi langsung terhadap fixture Python — lihat Bagian 4).
  - Perbandingan `optimality_gap_percent`: `1e-4`.

---

## 3. Distribusi Skenario & Hasil Parity

### A. `dynamic_traffic_time_results_v120.json` (Objective: `time`)

| Skenario | ID | Referensi | Found | Unreachable | Optimal (Greedy = UCS) | Match | Mismatch | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `NORMAL` | `S00` | 2.970 | 2.970 | 0 | 601 | 2.970 | 0 | 100,00% |
| `LIGHT` | `S01` | 2.970 | 2.970 | 0 | 588 | 2.970 | 0 | 100,00% |
| `MEDIUM` | `S02` | 2.970 | 2.970 | 0 | 589 | 2.970 | 0 | 100,00% |
| `HEAVY` | `S03` | 2.970 | 2.970 | 0 | 570 | 2.970 | 0 | 100,00% |
| `SEVERE` | `S04` | 2.970 | 2.970 | 0 | 573 | 2.970 | 0 | 100,00% |
| `CLOSURE` | `S05` | 2.970 | 1.238 | 1.732 | 134 | 2.970 | 0 | 100,00% |
| **Subtotal** | — | **17.820** | **16.088** | **1.732** | **3.055** | **17.820** | **0** | **100,0000%** |

### B. `distance_fare_regression_results_v120.json` (Objectives: `distance`, `fare`)

| Objective | Skenario | Referensi | Found | Unreachable | Optimal | Match | Mismatch | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `distance` | `NORMAL` | 2.970 | 2.970 | 0 | 254 | 2.970 | 0 | 100,00% |
| `distance` | `HEAVY` | 2.970 | 2.970 | 0 | 254 | 2.970 | 0 | 100,00% |
| `distance` | `CLOSURE` | 2.970 | 991 | 1.979 | 110 | 2.970 | 0 | 100,00% |
| `fare` | `NORMAL` | 2.970 | 2.970 | 0 | 2.970 | 2.970 | 0 | 100,00% |
| `fare` | `HEAVY` | 2.970 | 2.970 | 0 | 2.970 | 2.970 | 0 | 100,00% |
| `fare` | `CLOSURE` | 2.970 | 1.289 | 1.681 | 1.289 | 2.970 | 0 | 100,00% |
| **Subtotal** | — | **17.820** | **15.160** | **2.660** | **7.847** | **17.820** | **0** | **100,0000%** |

### C. Total Keseluruhan Greedy v1.2.0

- **Total referensi diuji**: **35.640**
- **Match**: **35.640**
- **Mismatch**: **0**
- **Persentase parity**: **100,0000%**

---

## 4. Analisis Mismatch Awal (Sebelum Penyesuaian Toleransi Test)

Pada eksekusi pertama setelah memperbaiki filter `'UCS'` → `'Greedy'`:

- Suite `time`: **17.820 / 17.820 (100,0000%) PASS**.
- Suite `distance/fare`: **17.600 / 17.820 (98,7654%)** — seluruh **220 mismatch** (137 OD berbeda; `NORMAL: 82`, `HEAVY: 82`, `CLOSURE: 56`) terjadi **eksklusif pada field `optimal`** (`expected=false, actual=true`). Seluruh metrik rute, biaya, jarak, waktu, tarif, status `found`, `valid_journey`, `rerouted`, dan `closure_violation` sudah **100% cocok**.

### Contoh Mismatch Awal (hingga 20 kasus)
```text
N002->N021 [CLOSURE/distance] optimal: expected=false actual=true  (UCS=5.55796668, Greedy=5.55797089, diff=4.2100e-6)
N002->N024 [CLOSURE/distance] optimal: expected=false actual=true  (UCS=5.36122176, Greedy=5.36123028, diff=8.5200e-6)
N002->N047 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=1.89502590, Greedy=1.89503011, diff=4.2100e-6)
N002->N047 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=1.89502590, Greedy=1.89503011, diff=4.2100e-6)
N003->N008 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=9.94675502, Greedy=9.94676425, diff=9.2255e-6)
N003->N008 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=9.94675502, Greedy=9.94676425, diff=9.2255e-6)
N003->N009 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=9.93304258, Greedy=9.93305181, diff=9.2255e-6)
N003->N009 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=9.93304258, Greedy=9.93305181, diff=9.2255e-6)
N003->N016 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=9.94062332, Greedy=9.94062452, diff=1.2000e-6)
N003->N016 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=9.94062332, Greedy=9.94062452, diff=1.2000e-6)
N003->N032 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=10.06916653, Greedy=10.06917576, diff=9.2255e-6)
N003->N032 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=10.06916653, Greedy=10.06917576, diff=9.2255e-6)
N003->N045 [NORMAL/distance]  optimal: expected=false actual=true  (UCS=10.16509943, Greedy=10.16510866, diff=9.2255e-6)
N003->N045 [HEAVY/distance]   optimal: expected=false actual=true  (UCS=10.16509943, Greedy=10.16510866, diff=9.2255e-6)
N004->N007 [CLOSURE/distance] optimal: expected=false actual=true  (UCS=6.72977821, Greedy=6.72978339, diff=5.1787e-6)
N004->N024 [CLOSURE/distance] optimal: expected=false actual=true
N006->N024 [CLOSURE/distance] optimal: expected=false actual=true
N006->N042 [CLOSURE/distance] optimal: expected=false actual=true
N007->N004 [CLOSURE/distance] optimal: expected=false actual=true
N007->N024 [CLOSURE/distance] optimal: expected=false actual=true
```

### Penyebab Pasti
Verifikasi silang langsung pada fixture Python `distance_fare_regression_results_v120.json`:
- Seluruh **220** baris `optimal == False` yang terdampak memiliki `1.2000e-6 <= (Greedy.cost - UCS.cost) <= 9.6923e-6`.
- **0** baris memiliki `|diff| <= 1e-6`.
- Nilai `max |diff|` di seluruh baris `optimal == True` adalah **`6.9356e-7`**.
- Pada fixture `dynamic_traffic_time_results_v120.json`: `maxOptDiff = 0.0`, `minNonOptDiff = 1.4000e-5`.

**Kesimpulan**: Ini murni perbedaan ambang batas evaluasi flag `optimal` di dalam script test (`1e-5` vs **`1e-6`** yang digunakan Python), **bukan** bug pada algoritma `GreedyEngine`, `UcsEngine`, `TrafficEngine`, maupun dataset.

---

## 5. File yang Diubah

- **Diubah**: [python_dart_parity_v120_greedy_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/python_dart_parity_v120_greedy_test.dart) — memperbaiki filter `'UCS'` → `'Greedy'`, menambahkan validasi `distance_fare_regression_results_v120.json` (17.820 baris), menambahkan pelacakan mismatch terstruktur, dan menggunakan `optimalTolerance = 1e-6` khusus untuk flag `optimal`.
- **Ditambahkan**: `14G34_GREEDY_PARITY_REPORT.md` (laporan ini).
- **Tidak diubah**: seluruh kode produksi (`lib/`), `ucs_engine.dart`, `greedy_engine.dart`, `yen_engine.dart`, `traffic_engine.dart`, `python_dart_parity_v120_ucs_test.dart`, seluruh dataset, seluruh fixture Python, dan seluruh UI.

---

## 6. Hasil Regression Test & Static Analysis

| Pengujian / Pemeriksaan | Hasil |
|---|---|
| `dart format test/python_dart_parity_v120_greedy_test.dart` | **PASS** (1 file formatted) |
| `test/python_dart_parity_v120_greedy_test.dart` | **PASS** (2/2 test — **35.640 / 35.640** referensi cocok) |
| `test/greedy_engine_test.dart` | **PASS** |
| `test/dynamic_traffic_engine_test.dart` | **PASS** |
| `test/dynamic_route_search_service_test.dart` | **PASS** |
| `test/python_dart_parity_v120_ucs_test.dart` | **PASS** |
| Total gabungan eksekusi 5 file test | **PASS — 43/43 tests passed!** |
| `flutter analyze` | **PASS — No issues found!** |

---

## 7. Status Akhir & Rekomendasi Tahap Berikutnya

- **FINAL STATUS: PASS**
- **Greedy v1.2.0 Python–Dart Parity**: **100,0000%** (17.820 `time` + 17.820 `distance`/`fare` = **35.640 / 35.640**).
- **Tahap berikutnya yang direkomendasikan**: **14G.35 — Yen Python–Dart Parity v1.2.0**, untuk memvalidasi `YenEngine` terhadap referensi kandidat alternatif Python beserta konsistensi rank-1 terhadap `UcsEngine` pada skenario dinamis dan closure.
