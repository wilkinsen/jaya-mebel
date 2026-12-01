JAYA MEBEL - REVISI LANJUTAN (PERBAIKAN KOREKSI)

Perbaikan kode yang diterapkan:
1. Ulasan: tidak lagi mengirim kolom reviews.user_name yang tidak ada.
2. Ulasan: order_id dikirim memakai UUID orders.id (o.dbId), bukan order_number yang tampil ke customer. Pemeriksaan ulasan yang sudah ada juga memakai UUID yang sama.
3. Pembatalan/pengajuan pengembalian dana oleh customer: memakai RPC jm_customer_cancel_order (khusus customer), bukan jm_cancel_order yang merupakan fungsi staf/admin.
4. Teks notifikasi refund tidak mengklaim dana sudah diajukan/terkirim sebelum pemeriksaan admin.
5. Breakdown Unit & RFID: hanya paket REGISTERED dan IN_STOCK yang dihitung sebagai unit gudang. Paket OUT_FOR_DELIVERY, IN_TRANSIT, DELIVERED, dan SHIPPED tetap tersimpan di database tetapi tidak dihitung sebagai ketersediaan gudang.
6. Riwayat aktivitas: mencoba menampilkan nama dari profil customer/staff yang tersedia; UUID tetap menjadi fallback jika profil pengguna tidak dapat dibaca oleh hak akses yang berlaku.

PENERAPAN:
A. Supabase
- Jalankan sekali file supabase/migrations/202612010002_customer_review_refund_reports.sql pada project Production Jaya Mebel.
- Pastikan SQL Editor tersambung ke database. Jika muncul "Connection string is missing", query BELUM berhasil dijalankan. Sambungkan ulang project/SQL Editor lalu jalankan seluruh file.
- Jangan jalankan ulang migration 001.

B. Website
- Salin isi folder app dari ZIP ini ke root working copy repository jaya-mebel-audit, tanpa menimpa folder .git.
- Jalankan node --check script.js (sudah diperiksa pada paket ini).
- Commit dan push ke branch jaya-mebel-audit.
- Periksa Netlify Deploys dan pastikan production deploy memakai commit terbaru dari jaya-mebel-audit.

CATATAN:
- Kode lolos pemeriksaan sintaks JavaScript, tetapi belum diuji terhadap database Production. Tes dengan akun customer dan pesanan uji bernilai kecil.
- Pengajuan refund bukan bukti bahwa dana sudah ditransfer. Admin tetap harus memeriksa dan memproses pengembalian dana.
