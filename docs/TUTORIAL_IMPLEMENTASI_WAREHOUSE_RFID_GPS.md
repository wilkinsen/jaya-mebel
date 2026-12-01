# Tutorial Implementasi Jaya Mebel Warehouse, Barcode, RFID, dan GPS

Dokumen ini menjelaskan perubahan pada source code yang diberikan dan urutan implementasinya. Kerjakan pada salinan/staging terlebih dahulu, jangan langsung pada website produksi.

## 1. Apa yang sudah ditambahkan ke source code

1. Menu admin **Paket & RFID**.
2. Saat menerima Purchase Order, form meminta:
   - jumlah produk yang benar-benar diterima;
   - jumlah paket fisik yang akan diberi label.
3. Database membuat satu `Package ID` unik per paket fisik.
4. Barcode Code 128 dicetak dari `Package ID`.
5. Halaman Paket & RFID menyediakan scan barcode untuk memilih paket, lalu menghubungkan EPC RFID ke paket tersebut.
6. Menu **Armada & GPS** untuk mendaftarkan kendaraan dan GPS Device ID.
7. Pembuatan Delivery Order sederhana beserta manifest paket.
8. Form verifikasi loading: barcode dan EPC harus cocok dan paket harus ada di manifest.
9. Tombol mulai perjalanan hanya aktif secara logika jika semua paket pada manifest telah diverifikasi.
10. Migration SQL menambahkan tabel paket, RFID, zona, reader, kendaraan, delivery, GPS, dan POD.
11. Fungsi SQL `jm_receive_po_with_packages` menggabungkan RPC penerimaan stok lama dengan pembuatan paket dalam satu transaksi database.
12. Fungsi SQL `jm_upsert_vehicle_position` disediakan untuk integrasi GPS melalui backend tepercaya.

## 2. Prasyarat

- Akses Admin ke project Supabase yang digunakan website.
- Backup database sebelum menjalankan migration.
- VS Code.
- Ekstensi Live Server (atau server lokal lain).
- Browser Chrome/Edge.
- Perangkat barcode scanner atau handheld RFID yang dapat mengirim hasil scan sebagai input keyboard (keyboard-wedge mode) untuk uji awal.
- File source code hasil ZIP ini.

**Penting:** handheld RFID yang membutuhkan Android SDK khusus belum terintegrasi native di browser. Untuk tahap awal, gunakan mode keyboard-wedge/HID jika didukung. Jika perangkat hanya menyediakan vendor SDK, perlu dibuat aplikasi Android companion atau middleware yang mengirim EPC ke backend.

## 3. Backup dan staging

1. Buka Supabase Dashboard.
2. Pilih project Jaya Mebel.
3. Buat backup database atau setidaknya export schema dan data penting.
4. Sebaiknya buat project Supabase staging untuk pengujian.
5. Jangan uji migration pertama kali pada database produksi.

## 4. Jalankan migration SQL

File migration:

`supabase/migrations/202611230001_warehouse_rfid_delivery.sql`

Langkah:

1. Buka Supabase Dashboard.
2. Masuk ke **SQL Editor**.
3. Pilih **New query**.
4. Buka file migration di VS Code.
5. Salin seluruh isi SQL ke SQL Editor.
6. Klik **Run**.
7. Pastikan tidak ada error.

Migration mengasumsikan schema website sudah memiliki:

- `public.profiles` dengan kolom `id`, `role`, dan `active`;
- `public.purchase_order_items` dengan kolom `id`, `product_id`, `quantity`, dan `received_quantity`;
- fungsi `public.jm_receive_po(p_po_item_id, p_qty, p_note)` yang saat ini dipanggil oleh source website.

Source ZIP tidak menyertakan schema SQL lama. Karena itu, sebelum menjalankan migration, jalankan pemeriksaan berikut di SQL Editor:

```sql
select table_name
from information_schema.tables
where table_schema = 'public'
  and table_name in ('profiles','purchase_order_items','purchase_orders','products');

select column_name, data_type
from information_schema.columns
where table_schema = 'public'
  and table_name in ('profiles','purchase_order_items')
order by table_name, ordinal_position;

select routine_name, data_type
from information_schema.routines
where routine_schema = 'public'
  and routine_name = 'jm_receive_po';
```

Jika kolom atau fungsi berbeda dari asumsi di atas, jangan jalankan migration sebelum fungsi penerimaan disesuaikan. Jangan menghapus atau mengganti fungsi lama secara manual.

Setelah migration, cek tabel:

```sql
select table_name
from information_schema.tables
where table_schema = 'public'
  and table_name like 'jm_%'
order by table_name;
```

## 5. Jalankan website secara lokal

1. Extract ZIP hasil implementasi.
2. Buka folder `jaya-mebel` di VS Code.
3. Periksa `supabase-config.js`. URL dan publishable key harus menunjuk project yang benar.
4. Jangan memasukkan `service_role` key ke file frontend. Publishable/anon key boleh berada di frontend dengan syarat RLS aktif dan benar.
5. Klik kanan `index.html`.
6. Pilih **Open with Live Server**.
7. Login menggunakan akun admin.
8. Buka menu **Purchase order**.

## 6. Uji alur restock dan label barcode

1. Buat Purchase Order seperti proses biasa.
2. Tandai PO sebagai **Dipesan ke Supplier**.
3. Klik **Terima barang**.
4. Isi jumlah produk yang datang.
5. Isi jumlah paket fisik. Contoh: 2 lemari terdiri dari total 6 kardus, masukkan jumlah produk `2` dan jumlah paket fisik `6`.
6. Konfirmasi penerimaan.
7. Fungsi database memanggil proses `jm_receive_po` lama untuk menambah stok produk, lalu membuat 6 baris paket.
8. Browser membuka jendela cetak label.
9. Cetak label pada printer label atau simpan sebagai PDF untuk uji awal.

**Penting:** jumlah produk dan jumlah paket adalah dua hitungan berbeda. Jika satu meja terdiri dari dua kardus, jumlah produk bisa 1 tetapi jumlah paket 2.

Jika popup cetak tidak muncul, izinkan pop-up untuk localhost/website, lalu buka menu **Paket & RFID** dan klik **Cetak label** pada paket terkait.

## 7. Pasangkan RFID dengan barcode

1. Pasang satu RFID tag UHF pada setiap paket fisik.
2. Buka menu **Paket & RFID**.
3. Pada kolom **Scan barcode paket**, scan barcode label.
4. Pastikan dropdown memilih Package ID yang benar.
5. Scan EPC RFID menggunakan handheld dalam mode EPC/keyboard-wedge, atau masukkan EPC untuk uji manual.
6. Klik **Hubungkan RFID dengan paket**.
7. Pastikan EPC tampil di daftar paket.

Satu EPC aktif hanya boleh terhubung dengan satu paket, dan satu paket hanya boleh memiliki satu EPC aktif. Jika tag rusak, nonaktifkan relasi lama lalu registrasikan tag pengganti.

## 8. Uji handheld RFID

Sebelum digunakan operasional, periksa manual perangkat:

- Apakah perangkat membaca EPC UHF EPC Gen2 / ISO 18000-63?
- Apakah bisa mengirim EPC sebagai input keyboard?
- Apakah tersedia barcode imager?
- Apakah ada SDK Android atau API jika keyboard-wedge tidak tersedia?
- Apakah perangkat mendukung penyimpanan lokal saat offline?

Uji sederhana:

1. Fokuskan cursor ke kolom EPC RFID.
2. Tekan trigger handheld.
3. Pastikan EPC muncul sebagai teks.
4. Uji beberapa tag sekaligus dan pastikan hasil tidak terpotong/tergabung.
5. Jika handheld tidak mengetikkan EPC ke browser, perangkat memerlukan integrasi SDK/companion app; jangan menganggap aplikasi web sudah dapat membaca semua model handheld.

## 9. Daftarkan kendaraan

1. Buka menu **Armada & GPS**.
2. Isi kode kendaraan, contoh `JM-01`.
3. Isi nomor polisi.
4. Isi GPS Device ID/Traccar uniqueId setelah tracker didaftarkan ke server GPS.
5. Klik Simpan kendaraan.

Untuk sementara, menu ini menyimpan data kendaraan dan ID perangkat. Peta GPS live belum aktif sampai GPS tracker dan server GPS benar-benar dikonfigurasi serta backend mengirim data ke tabel posisi.

## 10. Buat Delivery Order dan manifest

1. Buka **Armada & GPS**.
2. Isi kode pengiriman yang unik.
3. Pilih kendaraan.
4. Isi tujuan pengiriman.
5. Isi Driver User ID jika akun driver sudah tersedia.
6. Pilih paket dari daftar. Gunakan Ctrl (Windows) atau Command (Mac) untuk memilih beberapa paket.
7. Klik **Buat manifest**.

Satu paket tidak boleh berada pada dua pengiriman aktif sekaligus. Jika sistem memberi peringatan paket sudah terikat, selesaikan atau batalkan proses pengiriman sebelumnya terlebih dahulu.

## 11. Verifikasi loading

1. Pilih Delivery Order pada form verifikasi.
2. Scan barcode paket.
3. Scan EPC RFID paket yang sama.
4. Klik **Verifikasi paket dimuat**.
5. Sistem memeriksa barcode, EPC, dan keanggotaan paket pada manifest.
6. Ulangi untuk seluruh paket.
7. Klik **Mulai perjalanan** pada baris Delivery Order.

Sistem tidak akan memulai perjalanan jika semua paket dalam manifest belum berstatus LOADED.

## 12. Integrasi GPS live (tahap lanjutan)

Menu kendaraan menyimpan `gps_device_id`. Untuk GPS live, langkah berikut diperlukan:

1. Pilih tracker yang protokolnya didukung oleh Traccar atau GPS server pilihan.
2. Pasang tracker dan SIM/data seluler di kendaraan.
3. Daftarkan tracker di GPS server.
4. Catat uniqueId/device identifier.
5. Masukkan ID tersebut pada data kendaraan Jaya Mebel.
6. Buat backend integration service/Edge Function yang menerima posisi dari GPS server secara aman.
7. Backend memetakan GPS Device ID ke `jm_vehicles.gps_device_id`.
8. Backend memanggil RPC `jm_upsert_vehicle_position` menggunakan service-role credential yang hanya disimpan di server.
9. Frontend membaca posisi terbaru melalui backend dengan otorisasi per pengiriman.
10. Buat peta admin dan halaman tracking customer.

Jangan pernah menaruh service-role key, password Traccar, atau token privat di `script.js`, `index.html`, atau repository publik.

Contoh pemanggilan RPC dari backend tepercaya (bukan browser):

```json
{
  "p_gps_device_id": "gps-jm-01",
  "p_latitude": 3.5952,
  "p_longitude": 98.6722,
  "p_speed_kph": 32.5,
  "p_recorded_at": "2026-11-23T10:00:00+07:00"
}
```

## 13. Keamanan dan akses staff

Menu baru bernama `packages` dan `fleet`. Untuk staff, admin utama perlu memberikan permission menu yang sesuai melalui pengaturan Staff. RLS migration membatasi data internal kepada role `admin` dan `staff`; permission menu tetap perlu diperiksa di aplikasi. Untuk produksi, sebaiknya kebijakan RLS diperketat lagi agar staff hanya dapat mengakses tabel sesuai tugasnya.

Customer belum diberi akses langsung ke tabel internal RFID/armada. Customer tracking harus disediakan melalui endpoint backend yang memeriksa bahwa pesanan tersebut memang milik customer yang sedang login.

## 14. Checklist pengujian sebelum produksi

- [ ] Backup database berhasil.
- [ ] Migration berjalan tanpa error.
- [ ] Admin dapat membuat PO.
- [ ] Penerimaan PO menambah stok sesuai jumlah produk.
- [ ] Jumlah paket fisik sesuai input.
- [ ] Barcode setiap paket unik.
- [ ] Label dapat dicetak dan terbaca scanner.
- [ ] EPC RFID dapat diregistrasikan.
- [ ] EPC duplikat ditolak database.
- [ ] EPC dan barcode yang tidak cocok ditolak saat loading.
- [ ] Paket di luar manifest ditolak.
- [ ] Satu paket tidak bisa masuk dua pengiriman aktif.
- [ ] Semua paket wajib diverifikasi sebelum perjalanan dimulai.
- [ ] GPS tracker mengirim data ke server GPS.
- [ ] Backend dapat menyimpan posisi GPS.
- [ ] Customer hanya dapat melihat pengirimannya sendiri.
- [ ] Uji offline dan sinkronisasi tidak membuat event duplikat.

## 15. Batas implementasi paket ini

Paket source code ini menambahkan alur awal restock -> Package ID/barcode -> registrasi EPC -> manifest -> verifikasi loading -> registrasi kendaraan. Namun, beberapa komponen masih membutuhkan perangkat dan integrasi lanjutan:

- Native SDK untuk handheld yang tidak mendukung keyboard-wedge.
- Pembacaan fixed RFID reader gudang secara otomatis.
- GPS live map dan backend ingestion dari Traccar.
- Halaman tracking customer yang aman.
- Upload foto/tanda tangan Proof of Delivery.
- Integrasi otomatis dengan order customer lama.
- Stock opname per paket dan proses pengembalian.

Jangan menganggap fitur-fitur tersebut sudah aktif hanya karena tabel atau menu awalnya tersedia. Implementasikan dan uji sesuai tahapan.

## Tambahan revisi 23 November 2026: foto paket dan perlindungan data tampilan

Setelah migration `202611230001_warehouse_rfid_delivery.sql`, jalankan satu kali migration baru `202611230002_package_photos_data_safety.sql` di Supabase SQL Editor. Migration ini membuat tabel metadata foto paket dan bucket Storage `jm-package-photos` (maksimal 8 MB per foto). Jangan menghapus tabel lama atau menjalankan reset database.

Alur penerimaan terbaru:
1. Admin membuka Purchase Order dan memilih **Terima barang**.
2. Masukkan jumlah unit produk yang benar-benar datang dan jumlah paket fisik.
3. Klik **Lanjutkan**. Sistem menyimpan penerimaan melalui RPC dan membuat satu Package ID/barcode untuk setiap paket fisik.
4. Tab cetak label dibuka. Cetak barcode, lalu tempelkan satu label pada setiap paket fisik.
5. Buka menu **Paket & RFID**. Pada baris paket, pilih **Foto paket** untuk mengambil/mengunggah foto menggunakan kamera perangkat atau memilih file gambar. Foto tersimpan dan dapat dibuka kembali.
6. Scan barcode paket, kemudian scan EPC dengan handheld RFID dan hubungkan keduanya.

Foto adalah dokumentasi paket fisik, bukan pengganti barcode/RFID. Setiap paket tetap mempunyai identitas unik sendiri. Bila satu produk terdiri dari beberapa kardus, jumlah paket fisik boleh lebih banyak daripada jumlah unit produk.

Perlindungan tampilan data: bila query tertentu gagal sementara, aplikasi sekarang mempertahankan data yang sudah termuat pada sesi tersebut alih-alih menggantinya dengan daftar kosong. Ini mencegah kesan data hilang akibat kegagalan pemuatan. Tetap lakukan backup Supabase sebelum migration dan verifikasi data melalui dashboard/database; perubahan ini tidak dapat memulihkan data yang memang sudah terhapus dari database.

Catatan: browser harus mengizinkan pop-up untuk tab cetak. Kode membuka tab cetak lebih awal saat tombol Lanjutkan ditekan untuk mengurangi risiko pemblokiran pop-up.
