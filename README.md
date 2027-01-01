# Pengimpor katalog Readverba

Mengisi katalog Readverba dengan buku Project Gutenberg (domain publik di AS): buku dari daftar
bacaan pilihan Gutenberg lebih dulu, lalu yang paling banyak diunduh,
sampai jumlah tertentu. Teks dan gambar ke R2, data katalog ke Postgres.

Perlu Node 22+, rsync, curl, tar, bzip2, dan ruang kosong sekitar 1,8 GB per 1000 buku.

1. Simpan kredensial di berkas, misalnya `~/readverba-import.env`:

       DATABASE_URL=postgresql://user:sandi@localhost:5432/namadb
       R2_ACCOUNT_ID=...
       R2_BUCKET=readverba-books
       R2_ACCESS_KEY_ID=...
       R2_SECRET_ACCESS_KEY=...

2. Ambil paket ini dan jalankan (bertanya dulu sebelum menulis; `--ya` untuk melewatinya):

       git clone https://github.com/bbal10/readverba-importer
       cd readverba-importer
       bash tambah-buku.sh 10000 --env ~/readverba-import.env

Aman dihentikan dan dijalankan ulang. Berkas kerja ada di `~/pg` (ganti dengan `PG_DIR`).
Bila muncul pesan bahwa tabel reader_catalog tidak ada, terapkan dulu migrasi
`0014_reader_catalog.sql` dari askverba-api.

Dibuat oleh `readverba/importer/paket.sh` di repo askverba-all. `run.mjs` adalah hasil build; ubah kodenya di sana, lalu buat ulang paketnya.
