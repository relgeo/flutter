# 24. Drawing Roles

Status dokumen: `Normative`

Role mengelompokkan object berdasarkan fungsi visual/teknis. Renderer dan tools dapat menerapkan style atau visibility yang berbeda berdasarkan role.

Role adalah kategori isi dokumen, bukan preference viewport. `PreviewConfig` dan
`ExportConfig` adalah request milik consumer yang diterapkan di luar DSL; keduanya
tidak disimpan kembali ke dokumen sebagai metadata editor.

Dalam pembacaan konseptual RelGeo, `drawing roles` berada di lapisan presentasi.

Sebagian semantics-nya dapat berfungsi sebagai capability yang reusable, tetapi himpunan role aktif `v0.5` juga memuat muatan yang berat ke domain `technical drawing`.

---

## 24.1 Syntax

```rg
objects:
  centerAxis:
    type: line
    from: panel.top
    to: panel.bottom
    meta:
      role: centerline
```

---

## 24.2 Supported Roles

| Role           | Deskripsi |
|----------------|-----------|
| `final`        | (Default) Objek utama yang dicetak/diekspor |
| `construction` | Objek bantu geometri, tidak diekspor ke output final |
| `guide`        | Garis panduan visual |
| `dimension`    | Objek dimensi/ukuran |
| `annotation`   | Teks anotasi |
| `centerline`   | Garis sumbu (center axis) |
| `hidden`       | Garis tersembunyi (hidden line drawing) |
| `section`      | Garis potongan (section view) |
| `cut`          | Garis potong |
| `fold`         | Garis lipatan (sheet metal) |

---

## 24.3 Semantics

- Jika `meta.role` tidak ditentukan, default ke `"final"`
- Role `"construction"` dan `"guide"` **selalu diabaikan** dalam perhitungan bounding box global
- Role `"construction"` dan `"guide"` juga diabaikan dari bounding box view (lihat [25. Views and Sheets](25-views-sheets.md))
- Renderer dapat menerapkan style berbeda per role (garis putus-putus untuk `hidden`, warna khusus untuk `centerline`, dll)
- Filter role pada `views` memungkinkan view menampilkan subset role tertentu saja
- Untuk object yang berada di dalam target scene/view/sheet terpilih, `meta.visible`
  yang ditulis eksplisit bersifat otoritatif: `true` tetap menyertakan object dan
  `false` mengecualikannya. Nilai ini mengungguli filter role view serta override
  visibility `RenderedView`/`ExportConfig`.
- Jika `meta.visible` tidak ditulis, renderer menerapkan filter role view dan
  override global/per kategori dari request consumer, lalu default role pada
  bagian 24.4. Consumer tidak menyediakan visibility per object.
- Target render tetap membatasi himpunan object: `visible: true` tidak menarik
  object dari scene/view/sheet yang tidak dipilih.
- Role `hidden` berarti hidden-line yang tetap digambar, biasanya dengan pola
  dashed. Role itu tidak sama dengan `meta.visible: false`.

---

## 24.4 Default Final Output Visibility

Spec bahasa menetapkan default visibility role untuk output final lintas-renderer.

| Role | Default di output final |
|------|--------------------------|
| `final` | tampil |
| `construction` | tersembunyi |
| `guide` | tersembunyi |
| `dimension` | tampil |
| `annotation` | tampil |
| `centerline` | tampil |
| `hidden` | tampil |
| `section` | tampil |
| `cut` | tampil |
| `fold` | tampil |
| object `point` tanpa role eksplisit | tersembunyi |
| object tanpa role eksplisit selain `point` | tampil |

Semantics:

- Default ini berlaku sebagai baseline untuk renderer RelGeo
- Renderer boleh menyediakan option override untuk inspection, debug, atau mode kerja lain
- Override renderer tidak mengubah makna role di level bahasa; ia hanya mengubah presentasi pada render tertentu
- Jika tidak ada override eksplisit, renderer harus mengikuti default pada tabel di atas
- Object `point` tetap merupakan isi dokumen dan mengikuti `pointShape` dari
  [14. Geometry Objects](../geometry/14-geometry-objects.md). Ia bukan anchor,
  handle, atau marker overlay editor. Ukuran simbol pada gambar kerja dapat
  berasal dari `PreviewConfig`, tetapi bentuk authored tidak boleh diganti oleh
  konfigurasi ukuran tersebut.
- Default pada tabel ini adalah target `RenderedView` setelah amendment ini
  dirilis. Parser/consumer yang masih berada pada kontrak v0.5 sebelum rilis
  amendment harus mengikuti compatibility record dan tidak boleh mengklaim
  migrasi telah selesai hanya karena source spec sudah diperbarui.

## 24.5 Default Final Output Palette

Spec aktif `v0.5` juga membakukan baseline palette untuk final output lintas-renderer ketika object tidak memberi `meta.stroke` eksplisit.

| Role | Default stroke/final-output color |
|------|-----------------------------------|
| `final` | `#000000` |
| `construction` | `#3B82F6` |
| `guide` | `#3B82F6` |
| `dimension` | `#000000` |
| `annotation` | `#000000` |
| `centerline` | `#FF0000` |
| `hidden` | `#555555` |
| `section` | `#000000` |
| `cut` | `#000000` |
| `fold` | `#000000` |

Semantics:

- Tabel ini berlaku untuk default final-output renderer, bukan untuk tema workbench/editor
- Renderer preview interaktif boleh memakai palette kerja yang berbeda selama jalur final-output tetap mengikuti baseline ini
- `meta.stroke` eksplisit selalu menang atas warna default role
- `dimension` dan `annotation` tetap mengikuti aturan default fill text masing-masing:
  - `dimension` text fallback: setara `#444444`
  - `annotation` text fallback: setara `#333333`
- Dash pattern atau style role lain tetap boleh berbeda per role, selama warna default final-output mengikuti tabel ini

## 24.6 Default Final Output Dash Pattern

Spec aktif `v0.5` juga membakukan baseline dash pattern untuk final output ketika object tidak memberi `meta.dash` eksplisit.

| Role | Default dash pattern final-output |
|------|-----------------------------------|
| `construction` | `2 2` |
| `guide` | `2 2` |
| `hidden` | `6 4` |
| `centerline` | `12 3 3 3` |
| `fold` | solid |
| lainnya | solid |

Semantics:

- Tabel ini berlaku untuk final-output renderer, bukan tema preview/editor
- `meta.dash` eksplisit selalu menang atas default role
- Renderer preview interaktif boleh memakai pattern berbeda untuk kebutuhan UX, selama jalur final-output tetap mengikuti baseline ini
- Jika role tidak tercantum sebagai dashed role pada tabel, renderer final-output harus jatuh ke garis solid secara default

## 24.7 Default Final Output Stroke Width

Spec aktif `v0.5` membakukan baseline stroke width final-output berikut:

- Jika object memiliki stroke terlihat tetapi tidak memberi `meta.strokeWidth` eksplisit, fallback width final-output adalah `0.5` dalam `scene.unit` setelah resolver memilih default spec/renderer
- `meta.strokeWidth` adalah contextual `length`: angka tanpa unit memakai `scene.unit`, sedangkan unit eksplisit dipertahankan dan dikonversi renderer ke unit output
- Jika `meta.strokeWidth` eksplisit diberikan, nilai itu menang atas fallback dan atas `ExportConfig` untuk field yang sama
- Aturan ini berlaku juga untuk object presentasional seperti `dimension` dan `annotation` pada jalur final-output
- Renderer preview/editor boleh memakai strategi lain untuk keterbacaan workspace, selama final-output tetap mengikuti baseline ini

Pada gambar hasil, stroke authored berada di output space, bukan screen space.
Stroke `1mm` tetap `1mm` ketika `scene.scale: "1:4"` atau ketika
`views.<id>.scale` berubah; skala scene/view mengubah proyeksi geometri dan
frame sesuai [03. Scene](../core/03-scene.md) serta [25. Views and Sheets](25-views-sheets.md),
bukan lebar stroke authored. Nilai dimension tetap menyatakan ukuran model.

## 24.8 Preview configuration boundary

`PreviewConfig` boleh mengatur mode `Linework`/`ShadedView`, ukuran screen-space
stroke, ukuran simbol `point` (bukan `pointShape`), arrowhead, marker, teks
non-object, garis bantu, tema, dan visibility overlay/editor. `Static` memakai
ukuran screen-space yang diberikan; `Relative` boleh membaca nilai
authored/dependency satu arah untuk menghitung ukuran tampilan. Hasil
perhitungan tidak boleh menulis balik ke DSL, geometri, dependency, atau output
downstream.

`ShadedView` mempertahankan warna serta pola garis hasil resolusi DSL/standar/spec
dan memakai ukuran screen-space serta visibility kerja yang sama dengan
`Linework`. `Linework` hanya mengganti warna dengan warna kontras dan fill
senada (default opacity 50%); pola role tetap dipertahankan. Overlay editor
memakai palette tersendiri.

`ExportConfig` terpisah dari `PreviewConfig`. Untuk output, precedence per field
adalah nilai DSL eksplisit, lalu `ExportConfig` untuk field yang tidak ditulis,
lalu default standar/spec/renderer. Grid, selection, anchor, handle, bounding
inspector, dan overlay editor tidak masuk output normal kecuali diagnostic export
diminta secara eksplisit. Opsi output yang tidak didukung harus gagal dengan
diagnostic, bukan diabaikan diam-diam.

## 24.9 Role and Semantic-Output Fixtures

Fixture role harus memisahkan semantic contract dari render presentation:

| Assertion | Contract |
| --- | --- |
| Role identity | `meta.role` diproyeksikan ke role/data attribute yang stabil; jika kosong, gunakan `final` |
| Visibility/filter | `construction` dan `guide` dikeluarkan dari bounding-box calculation; view role filter hanya mengubah subset presentasi |
| Presentation defaults | Palette, dash, stroke width, dimension, dan annotation defaults mengikuti tabel di bab ini ketika tidak dioverride |
| Semantic replay | Object identity, kind, references, geometry, placement, dan order tetap sama; perubahan style tidak mengubah geometry |
| SVG representation | Renderer boleh berbeda pada whitespace, attribute order, path formatting, text baseline, atau viewBox selama assertion semantic dan safety terpenuhi |

Fixture `v05-presentation-escaping` juga menjadi role boundary: hostile
`meta.role`, `meta.intent`, label, dan metadata presentation tidak boleh
menghasilkan markup atau attribute name baru. Nilai tersebut boleh tampil sebagai
escaped data value atau diabaikan sesuai field metadata, tetapi tidak boleh
menjadi executable element/event handler.

---

[← 23. Annotation Objects](23-annotation.md) &nbsp;|&nbsp; [↑ Index](README.md) &nbsp;|&nbsp; [25. Views and Sheets →](25-views-sheets.md)
