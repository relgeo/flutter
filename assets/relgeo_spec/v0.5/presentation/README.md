# Presentation

Status dokumen: `Informative Index`

Folder ini menampung lapisan presentasi gambar yang dibangun di atas model DSL.

Untuk kontrak aktif `v0.5`, area ini tetap normatif.

Namun secara konseptual, tidak semua topik di folder ini memiliki bobot yang sama:

1. sebagian dapat dibaca sebagai capability presentasi yang reusable
2. sebagian lain lebih berat ke domain `technical drawing`
3. keberadaan topik-topik ini di spec aktif tidak otomatis berarti semuanya adalah kapabilitas inti bahasa RelGeo

Urutan baca yang disarankan:

1. dimension objects
2. annotation objects
3. drawing roles
4. views dan sheets
5. metadata presentasional

Untuk amendment mode tampilan dan hasil ekspor, baca juga:

- [24. Drawing Roles](./24-drawing-roles.md) untuk default `RenderedView`,
  precedence `visible`, hidden-line, dan batas `PreviewConfig`/`ExportConfig`;
- [14. Geometry Objects](../geometry/14-geometry-objects.md) untuk vocabulary
  authored `pointShape` yang berbeda dari overlay editor;
- [25. Views and Sheets](./25-views-sheets.md) untuk filter role dan invariansi
  authored stroke terhadap `scene.scale`/`view.scale`;
- [26. Metadata](./26-metadata.md) untuk unit `strokeWidth` dan consumer
  configuration boundary.

Catatan:

1. `25-views-sheets.md` sengaja menggabungkan kontrak views dan sheets
2. jika nanti ukurannya membesar, file ini bisa dipecah tanpa mengubah struktur folder besar
3. pembacaan konseptual tentang batas `core / capability / domain` boleh dijelaskan di surface dokumentasi lain, tetapi tidak menjadi ketergantungan link dari source spec aktif

---

## Daftar Dokumen

1. [22-dimension.md](./22-dimension.md)
2. [23-annotation.md](./23-annotation.md)
3. [24-drawing-roles.md](./24-drawing-roles.md)
4. [25-views-sheets.md](./25-views-sheets.md)
5. [26-metadata.md](./26-metadata.md)
