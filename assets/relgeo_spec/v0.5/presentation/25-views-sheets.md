# 25. Views and Sheets

Status dokumen: `Normative`

Views dan Sheets adalah dua section top-level yang bekerja bersama untuk mengatur presentasi gambar tanpa memengaruhi model geometry.

Dalam kontrak aktif `v0.5`, section ini sah dan normatif.

Namun secara konseptual, `views` dan terutama `sheets` lebih tepat dibaca sebagai surface presentasi/domain-facing daripada sebagai kapabilitas inti bahasa RelGeo.

---

## 25.1 View

View mendefinisikan "jendela" ke satu object target beserta skala dan filter role-nya.

```rg
views:
  front:
    target: panel
    scale: "1:2"
    filter:
      roles: ["final", "centerline", "hidden"]
```

### Fields

| Field           | Wajib | Tipe               | Default | Keterangan |
|-----------------|-------|--------------------|---------|------------|
| `target`        | ✓     | string (object ID) | —       | ID object yang menjadi subjek view |
| `scale`         | ✗     | string / number    | `"1:1"` | Format `"A:B"` misal `"1:2"` (scale factor 0.5) atau `"2:1"` (scale factor 2). Nilai desimal juga diterima |
| `filter.roles`  | ✗     | array of string    | —       | Role yang diikutsertakan. Jika tidak ada, semua role diikutsertakan |
| `meta`          | ✗     | object             | —       | Metadata tambahan |

### Semantics

- View **tidak mengubah model geometry** - hanya snapshot read-only dari subset objects
- Scope view dimulai dari `target` lalu meliputi seluruh children-nya secara rekursif
- Saat view tersebut dipilih, bounding box presentasinya memakai `scaleFactor` view
  satu kali
- Role `"construction"`, `"guide"`, `"centerline"`, `"hidden"` selalu diabaikan saat menghitung bounding box (terlepas dari `filter.roles`)
- `filter.roles` adalah filter default untuk object yang tidak memiliki
  `meta.visible` eksplisit. Untuk object di dalam target view, `meta.visible: true`
  selalu tampil dan `meta.visible: false` selalu tersembunyi, sehingga keduanya
  mengungguli `filter.roles` serta visibility override `RenderedView`/`ExportConfig`.
- Object di luar target view tidak ditambahkan oleh `visible: true`. Konfigurasi
  consumer hanya global atau per kategori; tidak ada override visibility per object.

### 25.1.1 View selection versus whole-scene selection

Renderer/API yang menyediakan `viewId` harus menerapkan aturan deterministik
berikut:

| Pemilihan | Mode | Faktor presentasi |
| --- | --- | --- |
| `viewId` cocok dengan `views.<id>` | view | `views.<id>.scale` (default `1:1`) |
| `viewId` hilang | seluruh scene | `scene.scale` (default `1:1`) |
| `viewId` tidak cocok dengan view yang tersedia | seluruh scene | `scene.scale` (default `1:1`) |

Pada baris view, `scene.scale` **tidak** dikalikan lagi. Pada dua baris seluruh
scene, view tidak dipilih secara implisit dan `scene.scale` diterapkan tepat satu
kali. Seleksi ini berlaku untuk direct render/export whole-scene mode tanpa
mensyaratkan `views` atau `sheets` dideklarasikan.

Perubahan `views.<id>.scale` mengubah proyeksi/frame view, bukan `strokeWidth`
authored pada output. Angka `meta.strokeWidth` tanpa unit mengikuti `scene.unit`;
unit eksplisit dikonversi ke unit output dan tetap invariant terhadap perubahan
`scene.scale` maupun `views.<id>.scale`.

`viewId` yang tidak cocok bukan error reference pada kontrak ini; ia adalah
fallback ke mode seluruh scene. Error `UNKNOWN_REFERENCE` tetap berlaku untuk
`target` view yang tidak ada dan `use` placement sheet yang tidak ada.

Contoh:

```ts
renderToSVG(scene, { viewId: "front" }); // memakai views.front.scale saja
renderToSVG(scene, { viewId: "missing" }); // memakai scene.scale saja
renderToSVG(scene); // whole-scene mode, memakai scene.scale saja
```

### 25.1.2 Presentation dimensions

Pada direct render/export, `scene.width` dan `scene.height` tetap menentukan
ukuran frame eksplisit. `scene.scale` hanya memengaruhi konten di dalam frame;
aturan auto-size, padding, alignment, orientation, origin, dan overflow
ditetapkan oleh bab `scene`.

---

## 25.2 Sheet

Sheet mendefinisikan ukuran kertas dan menempatkan satu atau lebih view di atasnya.

```rg
sheets:
  drawing1:
    size: A4
    orientation: landscape
    views:
      - use: front
        place:
          topLeft: [20mm, 20mm]
```

### Fields

| Field         | Wajib | Tipe                     | Default      | Keterangan |
|---------------|-------|--------------------------|--------------|------------|
| `size`        | ✓     | string / `[expr, expr]`  | —            | Ukuran kertas. Wajib ada |
| `orientation` | ✗     | `"landscape"` / `"portrait"` | `landscape` | Jika `portrait`, width dan height ditukar |
| `views`       | ✗     | array of placement       | —            | Daftar view yang ditempatkan di sheet |
| `meta`        | ✗     | object                   | —            | Metadata tambahan |

### Standard Sheet Sizes

Nilai `size` yang didukung (orientasi default landscape):

| Nilai    | Ukuran (mm) |
|----------|-------------|
| `"A0"`   | 1189 × 841  |
| `"A1"`   | 841 × 594   |
| `"A2"`   | 594 × 420   |
| `"A3"`   | 420 × 297   |
| `"A4"`   | 297 × 210   |

Untuk ukuran kustom, gunakan array ekspresi panjang (dapat merujuk `parameters`):

```rg
sheets:
  customSheet:
    size: ["500mm", "400mm"]
```

---

## 25.3 View Placement

Setiap item dalam `sheets.<id>.views` menempatkan sebuah view di posisi tertentu pada sheet.

```rg
sheets:
  drawing1:
    size: A3
    views:
      - use: front
        place:
          topLeft: [20, 20]
      - use: detail
        place:
          center: [300, 150]
```

### Fields

| Field           | Keterangan |
|-----------------|------------|
| `use`           | **Wajib.** Nama view yang digunakan. Harus merujuk ke view yang terdefinisi di `views` |
| `place.topLeft` | Posisi sudut kiri-atas view di koordinat sheet. Format: `[x, y]` |
| `place.center`  | Posisi titik tengah view di koordinat sheet. Format: `[x, y]` |

Jika `place` tidak ditentukan, view ditempatkan di koordinat `[0, 0]`.

Hanya satu anchor (`topLeft` atau `center`) yang boleh digunakan per placement.

---

## 25.4 Rendering Behavior

Saat sheet di-render (misal ke SVG dengan opsi `sheetId`):

- **Background**: latar abu-abu muda sebagai representasi halaman
- **Sheet border**: garis tepi sesuai `scene.padding` sebagai batas area gambar
- **Setiap view**:
  - Dirender di posisi `place` dengan transform: `translate(x, y) scale(scaleFactor) translate(-viewBbox.x, -viewBbox.y)`
  - Batas view ditampilkan sebagai dashed rectangle
  - Label nama view + skala ditampilkan di bawah batas view
- **Title block**: di pojok kanan-bawah, berisi nama sheet, versi RelGeo, tanggal, ukuran kertas

Untuk me-render sheet tertentu, gunakan opsi `sheetId` pada renderer:

```ts
renderToSVG(scene, { sheetId: "drawing1" });
```

> [!NOTE]
> Sheet bersifat murni composition/render layer. Ia tidak mengubah model geometry, tidak menciptakan objects baru, dan tidak memengaruhi dependency graph.

Sheet tanpa item `views` bukan mode whole-scene yang tersirat pada Rencana 16.
Perilaku sheet tanpa view berada di luar scope kontrak scene-scale ini dan tidak
boleh disimpulkan dari `scene.scale`. Implementasi boleh tetap menolak,
menampilkan frame sheet kosong, atau menerapkan kebijakan sheet yang sudah ada,
tetapi pilihan tersebut memerlukan kontrak sheet tersendiri.

---

## 25.5 Semantic Projection Boundary

Output semantic renderer (`relgeo.svg-semantic`, schema version `1`, compatibility
line `0.5`) membawa layout presentasi yang diperlukan consumer untuk parity tanpa
menjadikan raw SVG sebagai kontrak:

- `viewOrder` dan `sheetOrder` mempertahankan urutan declaration/resolution;
- setiap view membawa `id`, `target`, `scale`, `scaleFactor`, bounding box,
  `objectOrder`, dan semantic objects dalam scope view;
- setiap sheet membawa `id`, `size`, `width`, `height`, serta daftar placement
  `{ use, x, y, width, height }` dalam urutan deklarasi;
- metadata document/view/sheet yang berupa data dibawa secara canonical dan
  finite; metadata tersebut tidak boleh mengubah geometry atau dependency graph;
- semantic object mempertahankan identity, kind, role, references, geometry,
  transform, dan placement. Business metadata object yang dibawa ke projection
  terbatas pada `material`, `thickness`, `process`, `partNo`, dan `description`;
  raw paint/style tidak menjadi semantic geometry.

Consumer harus membandingkan projection terstruktur dan assertion safety secara
terpisah. Whitespace, attribute order, title-block typography, viewBox, dan
formatting SVG tetap merupakan renderer policy, bukan semantic mismatch.

## 25.6 Error Codes

| Error                    | Kondisi |
|--------------------------|---------|
| `MISSING_REQUIRED_FIELD` | `size` tidak ada pada sheet |
| `INVALID_VALUE`          | `size` bukan string atau `[expr, expr]`; `orientation` bukan `"portrait"`/`"landscape"`; `views` bukan array; `topLeft`/`center` bukan `[x, y]` |
| `UNKNOWN_REFERENCE`      | `target` pada view tidak ditemukan di `objects`; `use` pada placement tidak ditemukan di `views` |
| `INVALID_SCENE_SCALE` | Faktor `scene.scale` bukan finite dan positif |
| `INVALID_SCENE_DIMENSION` | `scene.width` atau `scene.height` bukan length finite positif |
| `SCENE_AUTOSIZE_CONSTRAINT` | Nilai `scene.autoSize` eksplisit bertentangan dengan kombinasi dimensi frame |
| `INVALID_SCENE_ALIGNMENT` | `scene.alignment` bukan anchor yang didukung |

---

[← 24. Drawing Roles](24-drawing-roles.md) &nbsp;|&nbsp; [↑ Index](README.md) &nbsp;|&nbsp; [26. Metadata →](26-metadata.md)
