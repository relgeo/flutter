# 3. Scene

Status dokumen: `Normative`

Section `scene` mendefinisikan perilaku global dokumen.

`scene` bukan kantong metadata umum. Informasi tambahan yang tidak memengaruhi geometri atau viewport harus ditulis di `<root>.meta`, bukan di `scene.meta`.

## 3.1 Syntax

```rg
scene:
  unit: mm
  scale: "1:4"
  orientation: y-down
  width: 210mm
  height: 297mm
  autoSize: true
  padding: 20
  alignment: center
```

---

## 3.2 Fields

Field yang valid di dalam `scene` terbatas pada:

```txt
unit
scale
origin
orientation
width
height
autoSize
padding
alignment
```

> [!WARNING]
> `scene.meta` bukan bagian dari kontrak bahasa aktif.

### unit

Menentukan satuan panjang default dokumen.

Nilai yang didukung:

```txt
mm
cm
m
in
px
```

Jika tidak ditentukan:

```txt
px
```

digunakan sebagai default.

Semua nilai panjang pada dokumen dinormalisasi terhadap `scene.unit` selama proses resolve. Satuan eksplisit tetap diperbolehkan dan harus dikonversi ke unit scene sebelum dipakai oleh runtime geometri.

Opsi resolver `targetUnit` dapat mengganti satuan resolusi tersebut. Hasil
numerik ekspresi panjang mengikuti satuan resolusi efektif. Sudut memakai
radian dan persen memakai proporsi, terlepas dari satuan panjang.

> [!NOTE]
> Angka tanpa unit di konteks yang mengharapkan panjang dibaca menggunakan `scene.unit`, kecuali aturan field tertentu menyatakan lain.

---

### scale

`scene.scale` adalah faktor **presentasi global** untuk mode seluruh scene.
Field ini diterapkan pada tahap proyeksi/render/export setelah world-space
geometry selesai di-resolve. Ia tidak mengubah koordinat world-space, anchor,
constraint, object/group transform, atau nilai ukuran/dimension model.

Nilai yang valid adalah:

```txt
number              # misalnya 0.25
"A:B"               # misalnya "1:4"; faktor efektif A / B
```

`A` dan `B` harus merupakan angka finite dan positif, dan faktor efektif harus
finite serta positif. Nilai default adalah `1:1` (faktor `1`). Angka dalam
`scene.scale` adalah skalar, bukan panjang, sehingga `scene.unit` tidak
memengaruhinya.

`scene.scale` bukan pengali tambahan untuk `views.<id>.scale`. Aturan pemilihan
presentasi ditetapkan di [25. Views and Sheets](../presentation/25-views-sheets.md):
view yang cocok memakai skala view-nya sendiri, sedangkan mode seluruh scene
memakai `scene.scale` tepat satu kali.

Contoh mode seluruh scene tanpa view atau sheet:

```rg
scene:
  unit: mm
  scale: "1:4"
objects:
  plate:
    type: rect
    size: [200mm, 100mm]
    place:
      topLeft: [0, 0]
```

Contoh numerik yang ekuivalen:

```rg
scene:
  scale: 0.25
```

Kedua contoh mengubah ukuran presentasi menjadi seperempat dari ukuran
world-space; keduanya tidak mengubah ukuran sebenarnya yang dilaporkan oleh
dimension atau query.

---

### origin

Lokasi titik (0,0) pada viewport. Bersifat visual (*viewport shift*).

Nilai:

```txt
top-left
```

Default:

```txt
top-left
```

> [!IMPORTANT]
> `origin` mengatur posisi titik (0,0) di layar, tetapi **tidak** mengubah sistem koordinat internal. Gunakan `orientation: y-up` jika ingin membalik sumbu Y (Cartesian).

Pada mode presentasi yang memakai `scene.scale`, perpindahan visual dari
`origin` ikut diskalakan bersama geometri. Nilai `origin` sendiri tetap
merupakan pilihan viewport, bukan transformasi object/group.

---

### orientation

Menentukan arah sumbu Y global.

Nilai:

```txt
y-down
y-up
```

Default:

```txt
y-down
```

`orientation` tetap mengatur arah sumbu Y (`y-down` atau `y-up`). Ia tidak
menentukan alignment dan tidak mengubah faktor `scene.scale`; sumbu X tetap
mengarah ke kanan.

---

### width dan height

`scene.width` dan `scene.height` menetapkan dimensi frame presentasi dan
bertipe `length`. Nilainya harus finite dan lebih besar dari nol. Satuan
eksplisit menang; angka tanpa satuan memakai `scene.unit`. Kedua field ini
tidak diskalakan oleh `scene.scale`.

Setiap dimensi boleh ditentukan secara terpisah. Jika hanya satu dimensi ada,
dimensi lainnya dihitung dari aspect ratio bounds scene setelah `scene.scale`.
Jika bounds tidak memiliki rasio yang dapat dihitung, dimensi otomatis memakai
`minAutoSize` renderer. Jika tidak ada `width` maupun `height`, kedua dimensi
dapat dihitung otomatis.

---

### autoSize

Menentukan apakah ukuran *viewport* gambar (`viewBox`) dihitung otomatis dari
batas geometri. Bounds dihitung setelah `scene.scale` dan `origin` diterapkan
pada proyeksi, tetapi sebelum padding ditambahkan.

Tipe:

```txt
boolean
```

Default:

```txt
true
```

Default tersebut bergantung pada dimensi frame:

| `width` | `height` | Default `autoSize` | Nilai eksplisit yang valid |
| --- | --- | --- | --- |
| tidak ada | tidak ada | `true` | hanya `true` |
| ada | tidak ada | `true` | hanya `true` |
| tidak ada | ada | `true` | hanya `true` |
| ada | ada | `false` | hanya `false` |

Nilai eksplisit yang bertentangan dengan tabel adalah over-constraint dan harus
ditolak saat validasi. `autoSize` tidak boleh dipilih diam-diam untuk
memperbaiki kombinasi yang bertentangan.

---

### padding

Margin tambahan di sekitar batas geometri.

Contoh:

```rg
padding: 20
```

menggunakan satuan `scene.unit`.

```rg
padding: 10mm
```

menggunakan satuan eksplisit.

Jika tidak ditentukan, sistem menerapkan padding visual sebesar:

```txt
20px
```

yang dikonversi ke satuan scene.

Padding diterapkan **setelah** skala dan tetap dalam satuan resolved scene; ia
tidak ikut dikalikan oleh `scene.scale`. Untuk frame yang memiliki ukuran
tetap, padding menginset area tempat alignment dilakukan. Konten yang melewati
frame tetap dirender dan tidak dipotong.

---

### alignment

`scene.alignment` menentukan anchor gambar terhadap area frame bagian dalam
setelah padding. Nilai yang valid adalah:

```txt
center
topLeft
topRight
bottomLeft
bottomRight
topCenter
bottomCenter
centerLeft
centerRight
```

Default-nya `center`. Alignment adalah field presentasi tersendiri; ia bukan
turunan dari `orientation`. `topLeft`, misalnya, memasangkan pojok kiri atas
konten dengan pojok kiri atas area frame setelah padding.

---

## 3.2.1 Presentation order and diagnostics

Urutan normatif untuk mode seluruh scene adalah:

1. resolve world-space geometry dan transform object/group;
2. terapkan `scene.scale` serta `origin` pada proyeksi presentasi;
3. hitung bounds untuk dimensi auto;
4. terapkan `minAutoSize` pada dimensi yang auto;
5. tambahkan padding tetap;
6. tempatkan konten dengan `alignment` tanpa scale-to-fit atau clipping.

Ukuran text, arrow, stroke, dan annotation tetap mengikuti aturan keterbacaan
renderer yang berlaku; `scene.scale` tidak mengubah nilai model dimension.

Implementasi yang mengekspos diagnostic terstruktur harus memakai code dan path
berikut untuk pelanggaran kontrak scene:

| Code | Path | Kondisi |
| --- | --- | --- |
| `INVALID_SCENE_SCALE` | `scene.scale` | Faktor numerik atau rasio bukan finite/positif, rasio tidak berbentuk `A:B`, atau pembagian menghasilkan faktor non-finite |
| `INVALID_SCENE_DIMENSION` | `scene.width` / `scene.height` | Nilai bukan length finite positif |
| `SCENE_AUTOSIZE_CONSTRAINT` | `scene.autoSize` | `autoSize` eksplisit bertentangan dengan keberadaan `width`/`height` |
| `INVALID_SCENE_ALIGNMENT` | `scene.alignment` | Nilai bukan salah satu dari sembilan anchor yang ditetapkan |

Diagnostic tersebut adalah kontrak validasi input; ia tidak boleh mengubah
world-space geometry atau memilih sheet/view secara implisit.

---

## 3.3 Coordinate Space

RelGeo menggunakan satu ruang koordinat dunia (*world space*).

Transformasi objek, clone, dan placement menghasilkan koordinat dunia final yang dapat diakses melalui anchor dan query.

> [!NOTE]
> **Post-Transform Access**: Secara otomatis, mengakses *anchor* dari objek yang berada di dalam `group` atau `clone` akan mengembalikan koordinat dunia hasil transformasi (*Post-Transform*). Sebaliknya, komponen internal di dalam *group* yang sama akan tetap berkomunikasi secara geometris menggunakan keadaan asli objek (*Pre-Transform*) untuk menjamin modularitas.

---

## 3.4 Unit Normalization

Resolver wajib menerapkan normalisasi satuan secara deterministik:

1. nilai panjang eksplisit seperti `10mm` atau `2m` dikonversi ke `scene.unit`
2. angka tanpa unit yang berada di konteks panjang diperlakukan sebagai panjang dalam `scene.unit`
3. nilai numerik murni tetap bertipe `number` jika konteksnya memang mengharapkan skalar

Contoh:

```txt
scene.unit = cm

1m   → 100cm
10cm → 10cm
5mm  → 0.5cm
```

---

## 3.5 Unit and Coercion Baseline

`scene.unit` adalah baseline untuk seluruh panjang default dokumen.

Implikasinya:

1. angka tanpa unit yang masuk ke field atau ekspresi bertipe `length` dibaca dalam `scene.unit`
2. angka tanpa unit yang tidak berada di konteks panjang tetap `number`
3. satuan eksplisit seperti `mm`, `cm`, `m`, `in`, dan `px` harus selalu menang atas baseline `scene.unit`

Contoh:

```txt
scene.unit = mm

width: 25      -> 25mm
radius: 2cm    -> 20mm
count: 25      -> number, bukan 25mm
```

Catatan:

1. kontrak coercion lengkap tetap dijelaskan di [../syntax/07-type-system.md](../syntax/07-type-system.md)
2. bab `scene` ini hanya menetapkan baseline globalnya

---

[← 2. Document Structure](02-document-structure.md) &nbsp;|&nbsp; [↑ Index](README.md) &nbsp;|&nbsp; [4. Evaluation Order →](04-evaluation-order.md)
