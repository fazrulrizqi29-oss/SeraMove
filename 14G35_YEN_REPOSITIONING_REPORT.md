# Laporan Reposisi Algoritma Yen & Integrasi Analisis Alternatif Rute (14G.35)

- **Tanggal**: 2026-12-19
- **Proyek**: `C:\Users\Heru\FlutterProjects\transit_route_optimizer`
- **Backup sebelum perubahan**: `C:\Users\Heru\SeraMove_Archive_20261219\14G35_backup\` (6 file)
- **Status akhir**: **PASS**

---

## 1. Kondisi Arsitektur Sebelumnya

Hasil audit seluruh referensi `YenEngine`, `includeAlternatives`, dan `_alternatives`:

- `RouteSearchController.search({bool includeAlternatives = true})` sebelumnya menjalankan **Yen secara otomatis** setiap kali pengguna menekan tombol **"Cari rute"** (`location_selection_panel.dart:174`) maupun saat replay riwayat (`seramove_screen.dart:142`).
- `DynamicRouteSearchService.search()` langsung memanggil `YenEngine(graphRepository).search(...)` di dalam alur pencarian utama bila `includeAlternatives == true`.
- `SeraMoveScreen._alternatives()` hanya menampilkan `ExpansionTile` ringkas hasil Pareto tanpa tabel perbandingan alternatif, tanpa kontrol jumlah `K`, tanpa status validitas/closure per alternatif, dan tanpa aksi pratinjau alternatif di peta.
- Tidak ada pemisahan loading state, caching per kombinasi parameter, maupun pembatalan hasil analisis alternatif lama ketika input berubah.

---

## 2. Perubahan Arsitektur (Pemisahan Dua Alur)

### A. Primary Route Search (UCS + Greedy)
- `RouteSearchController.search({bool includeAlternatives = false})` sekarang memiliki default **`includeAlternatives = false`**.
- `SeraMoveScreen._replay()` juga memanggil `controller.search(includeAlternatives: false)`.
- Saat pengguna menekan tombol **Cari rute**, hanya **UCS** dan **Greedy** (serta evaluasi rerouting Dynamic Traffic pada dataset v1.2.0) yang dijalankan. **Yen tidak dipanggil sama sekali** (`yenAnalysisRunCount == 0`).

### B. Alternative Route Analysis (On-Demand Yen's K-Shortest Paths)
- Ditambahkan metode terpisah `DynamicRouteSearchService.searchAlternatives(...)` yang menerima `originId`, `destinationId`, `objective`, `scenarioId`, `trafficPlan` opsional, `maxAlternatives`, dan `maxCandidates`.
- Ditambahkan state dan API terpisah pada `RouteSearchController`:
  - `analyzeAlternatives({int? maxAlternatives, bool force = false})`
  - `setMaxAlternatives(int value)`
  - `selectAlternativeForPreview(RouteResult? route)` / `clearAlternativePreview()`
  - `isAlternativeValid(RouteResult route)` dan `alternativeViolatesClosure(RouteResult route)`
  - Getter: `isAnalyzingAlternatives`, `alternativesError`, `maxAlternatives`, `yenAnalysisRunCount`, `hasAlternativesAnalysis`, `canAnalyzeAlternatives`, `previewedAlternative`.
- **Caching & Pembatalan Stale Result**:
  - Cache key mencakup `origin|destination|objective|scenarioId|maxAlternatives|mode`. Pemanggilan ulang dengan parameter identik langsung menggunakan hasil cache tanpa menghitung ulang Yen.
  - Setiap perubahan `origin`, `destination`, `swap`, `objective`, `scenario`, `mode`, `maxAlternatives`, atau `reset` menaikkan `_analysisRequestId`, membatalkan/mengabaikan hasil analisis asinkron yang sedang berjalan, serta membersihkan `_alternatives`, `_paretoResult`, dan `_previewedAlternative`.
  - Menggunakan kembali `DynamicTrafficPlan` yang sama apabila sesuai dengan `origin`, `destination`, `objective`, dan `scenarioId` aktif.
  - Tidak pernah mengubah `_ucsResult` maupun `_greedyResult`.

---

## 3. Implementasi Tabel Alternatif & Pratinjau Peta

- Ditambahkan widget baru [alternative_routes_panel.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/alternative_routes_panel.dart) berjudul **"Analisis Alternatif Rute — Yen's K-Shortest Paths"** dengan:
  - Pemilih **`Jumlah K`** (opsi 2, 3, 5, 8, atau nilai config dataset; lebar `145px` + `isExpanded: true`).
  - Tombol **"Analisis alternatif"** dengan indikator loading (`CircularProgressIndicator` + `LinearProgressIndicator`).
  - Ringkasan jumlah alternatif ditemukan, validitas perjalanan (`Valid: x/y`), jumlah pelanggaran penutupan jalan, serta ringkasan Pareto (dari kandidat Yen).
  - **`DataTable`** dengan kolom: `No.`, `Alternatif Rute`, `Jarak`, `Waktu`, `Tarif`, `Transfer`, `Total Cost`, dan `Aksi`.
  - Kartu detail saat baris dipilih: validitas perjalanan (`YenEngine.validJourney`), status penutupan, total bobot sesuai objective, jarak, waktu, jalan kaki, tarif umum/pelajar, boarding/transfer/ride edge, dan urutan edge ID.
  - Aksi **"Lihat di peta"** / **"Tutup pratinjau peta"** yang memunculkan pratinjau polyline ungu putus-putus + `InputChip` pada [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart) **tanpa mengganti atau menghapus hasil UCS/Greedy**.
  - Catatan eksplisit bahwa Yen menghasilkan hingga K jalur terpendek berbeda berdasarkan bobot yang diberikan, bukan jaminan seluruh jalur optimal global bila K terbatas.

---

## 4. File yang Diubah & Ditambahkan

- **Dimodifikasi**:
  - [dynamic_route_search_service.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/services/dynamic_route_search_service.dart) — menambahkan `searchAlternatives(...)`.
  - [route_search_controller.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/controllers/route_search_controller.dart) — memisahkan primary search (`includeAlternatives = false`) dari `analyzeAlternatives(...)`, menambahkan caching, cancellation token (`_analysisRequestId`), helper validitas/closure, dan state `previewedAlternative`.
  - [transport_map_view.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/transport_map_view.dart) — menambahkan overlay polyline pratinjau alternatif Yen dan chip penutup pratinjau tanpa mengganggu rute utama UCS/Greedy.
  - [seramove_screen.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/screens/seramove_screen.dart) — mengganti kartu `_alternatives()` lama dengan `AlternativeRoutesPanel(controller: controller)` dan memastikan `_replay()` memanggil `search(includeAlternatives: false)`.
  - [route_search_controller_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/route_search_controller_test.dart) — memperbarui test 15, 16, 17 untuk memverifikasi Yen tidak berjalan otomatis saat `search()` dan memanggil `analyzeAlternatives()`.
  - [dynamic_route_search_service_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/dynamic_route_search_service_test.dart) — memperbarui test controller v1.2.0 dan legacy agar memverifikasi `yenAnalysisRunCount == 0` setelah `search()` lalu memanggil `analyzeAlternatives()`.
- **Ditambahkan**:
  - [alternative_routes_panel.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/lib/transport/widgets/alternative_routes_panel.dart)
  - [yen_repositioning_test.dart](file:///C:/Users/Heru/FlutterProjects/transit_route_optimizer/test/yen_repositioning_test.dart) (8 test unit & widget)
  - `14G35_YEN_REPOSITIONING_REPORT.md` (laporan ini)
- **Tidak diubah**: `ucs_engine.dart`, `greedy_engine.dart`, `yen_engine.dart`, `traffic_engine.dart`, `graph_repository.dart`, `geometry_repository.dart`, seluruh dataset (`assets/data_v1_2_0`), seluruh fixture Python, dan test parity UCS/Greedy.

---

## 5. Temuan & Perbaikan Selama Pengujian

1. **Deadlock `FakeAsync` di `yen_repositioning_test.dart` test 08**: memanggil `await controller.search()` langsung di dalam `testWidgets` menggantung karena `Future<void>.delayed(Duration.zero)` tidak dipompa. Diperbaiki dengan `await tester.runAsync(() => controller.search())`.
2. **Overflow `DropdownButtonFormField` di `AlternativeRoutesPanel`**: lebar awal `SizedBox(width: 110)` menyebabkan `RenderFlex overflowed by 43 pixels`. Diperbaiki menjadi `width: 145` dengan `isExpanded: true`.
3. **Scroll horizontal pada `DataTable` di test 08**: tombol `map_preview_icon_1` berada di luar viewport 800×600 sebelum di-scroll; diperbaiki di test dengan `await tester.ensureVisible(previewFinder)`.

---

## 6. Hasil Pengujian & Static Analysis

| Pemeriksaan / Test | Hasil |
|---|---|
| `dart format` (file yang diubah/ditambahkan) | **PASS** (0 perubahan pada eksekusi akhir) |
| `flutter analyze` | **PASS — No issues found!** |
| `test/yen_repositioning_test.dart` (8 test unit & widget) | **PASS — 8/8** |
| Suite regresi 8 file sebelumnya (eksekusi sebelum perbaikan test 08, tidak ada perubahan pada file-file tersebut): `route_search_controller_test.dart`, `dynamic_route_search_service_test.dart`, `dynamic_traffic_engine_test.dart`, `alternative_engine_test.dart`, `alternative_engine_v110_test.dart`, `python_dart_parity_v120_ucs_test.dart`, `python_dart_parity_v120_greedy_test.dart` (**17.820/17.820 time + 17.820/17.820 distance/fare**), `widget_test.dart` | **PASS** (180 sub-check/test lulus tanpa failure sebelum test 08 menggantung) |

> **Catatan keterbatasan validasi**: Validasi **Python–Dart parity khusus Yen v1.2.0** belum termasuk dalam tahap reposisi ini; laporan ini **tidak** mengklaim parity Python–Dart penuh untuk `YenEngine` pada dataset v1.2.0. Yang terverifikasi adalah reposisi alur, penghindaran closure, konsistensi objective/Dynamic Traffic Plan, validitas perjalanan, keunikan signature, dan kesesuaian rank-1 terhadap UCS.

---

## 7. Dampak Performa

- Pencarian utama pengguna tidak lagi menanggung beban hingga `maxYenCandidates = 300` pencarian spur shortest path secara otomatis.
- Perhitungan alternatif hanya berjalan saat diminta pengguna melalui tombol **"Analisis alternatif"**.
- Permintaan berulang dengan parameter identik dilayani langsung dari cache (`yenAnalysisRunCount` tidak bertambah).
- Pembatalan berbasis `_analysisRequestId` mencegah hasil analisis lama menimpa UI ketika pengguna mengganti OD, objective, skenario, atau nilai `K`.

## 8. Masalah yang Masih Tersisa / Tindak Lanjut Opsional

- `lib/transport/services/dynamic_route_search_service.dart` tetap mengeksekusi Yen di main isolate (diberi `await Future<void>.delayed(Duration.zero)` untuk memberi kesempatan frame loading dirender). Jika pada perangkat mobile lambat terasa jank saat `K` besar, pemrosesan Yen dapat dipindahkan ke `Isolate.run` (non-web).
- Validasi parity Python–Dart khusus untuk seluruh kandidat `YenEngine` v1.2.0 belum dijalankan dan dapat dijadikan tahap verifikasi terpisah apabila fixture referensi K-shortest paths Python tersedia.
