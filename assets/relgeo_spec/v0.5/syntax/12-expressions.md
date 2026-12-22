# 12. Expressions

Status dokumen: `Normative`

RelGeo mendukung ekspresi deklaratif untuk menghitung nilai numerik, geometri, dan hasil query.

Bab ini merangkum semua operator dan fungsi yang tersedia.

---

## 12.1 Arithmetic Operators

Operator berikut didukung:

```txt
+
-
*
/
%
^
```

Contoh:

```rg
derived:
  radius:
    value: diameter / 2
```

### Precedence

Urutan prioritas operator:

```txt
1. ()
2. unary !
3. ^
4. * / %
5. + -
6. comparison operators
7. &&
8. ||
9. ternary ? :
```

---

## 12.2 Built-in Functions

Nama fungsi peka huruf besar-kecil. Tabel ini mengindeks fungsi publik DSL
v0.5. Kontrak query geometri dan selector ada di
[20. Geometry Queries](../geometry/20-geometry-queries.md), sedangkan aturan
collection ada di [19. Collections](../geometry/19-collections.md).

### Matematika

| Signature | Hasil |
| --- | --- |
| `min(a, ...)`, `max(a, ...)` | Minimum atau maksimum dari satu atau lebih nilai numerik ternormalisasi, hasil number. |
| `abs(x)`, `round(x)`, `floor(x)`, `ceil(x)` | Hasil number. Pembulatan memakai angka setelah normalisasi. `round` membulatkan nilai tepat setengah menuju positif tak hingga. |
| `clamp(x, min, max)` | Membatasi nilai numerik ternormalisasi pada rentang inklusif, dengan `min <= max`. |
| `sqrt(x)`, `pow(base, exponent)` | Hasil number dari nilai numerik ternormalisasi. `pow` mengikuti operator `^`. Akar negatif dan hasil di luar domain real ditolak. |
| `sin(angle)`, `cos(angle)`, `tan(angle)` | Number. Sudut dinormalisasi ke radian. Number tanpa unit diperlakukan sebagai radian. `tan` menolak sudut jika nilai absolut kosinusnya paling besar `1e-15`. |

Sisa `a % b` memakai pembagian terpotong menuju nol, sehingga
`-5 % 3` menghasilkan `-2`. Pembagian atau sisa dengan pembagi nol,
hasil non-finite, arity salah, dan tipe tidak kompatibel menghasilkan
`INVALID_EXPRESSION` untuk kegagalan ekspresi umum. Kode khusus query tetap
berlaku. Angka pada batas panjang dinormalisasi ke `scene.unit`.

### Geometri

| Signature | Hasil |
| --- | --- |
| `distance(A, B)`, `midpoint(A, B)`, `angleBetween(A, B)` | Length, point, dan angle dari dua point. |
| `polar(C, radius, angle)` | Point dari center, radius berupa length atau angka dalam `scene.unit`, dan angle dalam radian atau literal sudut. |
| `length(path)`, `perimeter(shape)`, `area(shape)` | Length lintasan, length keliling, dan area bentuk tertutup. |
| `bbox(target)` | Record `bbox2d` world-space dengan `minX`, `maxX`, `minY`, `maxY`, `width`, `height`. |
| `width(target)`, `height(target)`, `minX(target)`, `maxX(target)`, `minY(target)`, `maxY(target)` | Length dari bounds world-space. |
| `pointAt(path, t)`, `tangentAt(path, t)`, `normalAt(path, t)`, `frameAt(path, t)` | Point, vector, vector, dan `frame2d`. Parameter berupa number tanpa satuan, finite dalam `[0,1]`. |
| `tAtLength(path, distance)` | Number parameter `t` untuk jarak sepanjang lintasan. |
| `closestPoint(P, path)`, `project(P, line)`, `reflect(P, target)` | Point. `P` harus point. Target refleksi berupa point atau line. |
| `toWorld(P, object)`, `toLocal(P, object)` | Point dalam ruang tujuan berdasarkan transformasi objek. |
| `intersection(A, B[, selector])` | Point atau collection sesuai konteks dan aturan bab 20.18. |

Argumen point menerima referensi point atau ekspresi yang menghasilkan
point. Untuk pusat bentuk, gunakan referensi eksplisit seperti
`circle1.center`. Referensi bentuk tidak otomatis dikonversi menjadi pusat.
`angleBetween` memerlukan dua point berbeda. `project` memerlukan line
dengan panjang bukan nol.
`scene.scale` dan `view.scale` memengaruhi penyajian dan tidak mengubah
hasil query model.

Referensi geometri dari luar grup memakai koordinat hasil transformasi objek
dan seluruh grup induknya. Referensi di dalam grup yang sama memakai ruang
lokal grup tersebut. `toWorld` dan `toLocal` mengonversi koordinat melalui
seluruh pipeline objek dan induknya.

`distance`, `length`, `perimeter`, `width`, `height`, dan batas sumbu
menghasilkan number dalam satuan resolusi efektif. `area` menghasilkan number
dalam kuadrat satuan tersebut. `angleBetween`
menghasilkan number dalam radian. `tangentAt` dan `normalAt` menghasilkan
vector, sedangkan `pointAt` menghasilkan point.

### String

`concat(values...)` menggabungkan nilai scalar. `format(template, values...)`
menerima placeholder berurutan `{}` atau berindeks `{0}`. Indeks dimulai
dari nol dan boleh berulang. `{{` dan `}}` menghasilkan kurung literal.
Mencampur kedua bentuk atau merujuk nilai yang tidak tersedia menghasilkan
error. Nilai boolean ditulis `true` dan `false`. Angka finite ditulis
secara konsisten tanpa locale, tanpa akhiran `.0` untuk bilangan bulat,
dan `-0` menjadi `0`. Length menggunakan nilai yang dinormalisasi ke
satuan scene.

`charAt(text, index)` mengambil satu Unicode code point pada indeks
integer zero-based. Indeks di luar string menghasilkan string kosong.

```rg
label: concat("Part-", partNo)
info: format("{} × {}", width, height)
repeatLabel: format("{0}-{0}", partNo)
initial: charAt("Agus", 0)
```

Dalam literal string, garis miring terbalik dapat mengapit tanda kutip atau
sepasang garis miring terbalik. Urutan lain dipertahankan apa adanya.

`toString` bukan fungsi DSL aktif.

### Collection

`count(items)` menghasilkan jumlah elemen array atau collection.
`first(items)` dan `last(items)` menghasilkan elemen pertama atau terakhir
sesuai urutan stabil. `count` pada input kosong menghasilkan 0. `first` dan
`last` pada input kosong menghasilkan `INVALID_COLLECTION_ACCESS`.
Ketiganya menerima tepat satu argumen.

## 12.3 Comparison Operators

Operator berikut menghasilkan nilai boolean:

```txt
==
!=
<
>
<=
>=
```

---

## 12.4 Logical Operators

Operator berikut didukung:

```txt
&&
||
!
```

Operator logika menerima boolean dan memakai evaluasi short-circuit.
Operand kanan `&&` tidak dievaluasi jika operand kiri `false`. Operand kanan
`||` tidak dievaluasi jika operand kiri `true`. Sintaks kedua operand tetap
diperiksa.

---

## 12.5 Ternary Expression

Format:

```txt
condition ? valueA : valueB
```

Kondisi harus boolean. Hanya cabang yang dipilih yang dievaluasi. Sintaks dan
nama fungsi pada kedua cabang tetap diperiksa.

Contoh:

```rg
derived:
  width:
    value: compact ? 80mm : 120mm
```

---

## 12.6 References

Ekspresi dapat mereferensikan:

```txt
parameters
constants
derived values
object properties
anchors
queries
```

Contoh:

```rg
panel.width
panel.centerX
hole.radius
```

---

## 12.7 Type Rules

Operator `+`, `-`, `*`, `/`, `%`, dan `^` memakai nilai numerik
setelah normalisasi dan menghasilkan `number`. Angka tanpa unit tetap angka
biasa. Nilai panjang mengikuti satuan resolusi efektif, sudut memakai radian,
dan persen memakai proporsi. `scene.scale` dan `view.scale` tidak mengubah
nilai ini.

Contoh dalam scene mm

```txt
10.8m * 8.8m        -> 95040000
(10.8m / 1m) * (8.8m / 1m) -> 95.04
50% * 10mm          -> 5
10cm + true         -> invalid
```

Hasil perkalian panjang dapat bermakna luas atau volume sesuai rumus.
Evaluator tidak melacak dimensi turunan. Pada field panjang, hasil number
ditafsirkan dalam satuan resolusi efektif. Opsi API `targetUnit` mengganti
satuan resolusi scene bila diberikan. Literal `5%3` berarti sisa, sedangkan
`50% * W` memakai literal persentase. Untuk sisa dengan operand identifier
atau bertanda gunakan pemisah, misalnya `5 % n` dan `5 % -3`.

---

## 12.8 Evaluation Constraints

Ekspresi RelGeo harus:

```txt
deterministic
side-effect free
context dependent hanya melalui reference eksplisit
```

Kondisi berikut wajib menghasilkan error:

1. pembagian dengan nol
2. fungsi yang tidak dikenal
3. identifier yang tidak dikenal
4. operator yang tidak didukung

---

[← 11. Profiles](11-profiles.md) &nbsp;|&nbsp; [↑ Index](README.md) &nbsp;|&nbsp; [13. Object Model →](../geometry/13-object-model.md)
