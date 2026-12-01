JAYA MEBEL - REVISI LANJUTAN CUSTOMER, ULASAN, DAN LAPORAN

Isi revisi:
1. Ulasan: menghapus pengiriman kolom reviews.user_name karena kolom tersebut tidak ada di database.
2. Pengembalian dana: customer menggunakan RPC jm_customer_cancel_order yang memvalidasi kepemilikan pesanan, status pesanan, dan mengembalikan stok satu kali bila stok memang pernah dipotong.
3. Breakdown Unit & RFID: paket LOADED, OUT_FOR_DELIVERY, IN_TRANSIT, DELIVERED, dan SHIPPED tidak dihitung sebagai ketersediaan unit gudang.
4. Riwayat aktivitas: menampilkan nama akun yang tersedia dari data profil; UUID tidak ditampilkan sebagai nama.

PENERAPAN:
A. Supabase
- Jalankan sekali file:
  app/supabase/migrations/202612010002_customer_review_refund_reports.sql
- Jalankan pada project Supabase Production Jaya Mebel yang sama.
- Jika SQL menampilkan error, hentikan dan kirim pesan error lengkap. Jangan lanjut deploy.

B. Website
- Gunakan seluruh isi folder app dari ZIP ini untuk mengganti isi folder app pada repository GitHub yang sama.
- Jangan menghapus .git dari working copy lokal yang sudah terhubung ke repository.
- Commit dan push ke branch jaya-mebel-audit.
- Netlify Production branch sudah diarahkan ke jaya-mebel-audit; setelah push, periksa Deploys sampai Published.

CATATAN PENTING:
- Kode telah diperiksa sintaks JavaScript-nya, tetapi transaksi database harus diuji di project Supabase Production.
- Untuk pembayaran yang masih Menunggu Verifikasi, pesanan dibatalkan dan status refund menunggu pemeriksaan admin; uang tidak ditandai telah dikembalikan.
- Untuk pembayaran Terverifikasi, fungsi mencoba membuat permintaan refund melalui jm_submit_refund yang sudah dibuat pada migrasi sebelumnya.
- Jangan uji dengan pesanan aktif bernilai besar. Gunakan satu pesanan uji yang aman.
