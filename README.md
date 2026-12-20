# RABit versi online

Aplikasi RAB untuk tim: staf menyusun RAB dari HP, finance memeriksa, direktur menyetujui. Data tersimpan di Supabase, jadi setiap orang memakai HP masing-masing dan perubahan langsung terlihat oleh anggota tim lain.

Alamat aplikasi: **https://rabitid.github.io**

Database memakai proyek Supabase `rabit` (organisasi RABit, region Singapura). Langkah setup di bawah sudah dijalankan untuk alamat ini dan disimpan sebagai catatan, misalnya untuk memasang ulang di proyek lain.

## Isi folder

| File | Fungsi |
|---|---|
| `index.html` | Aplikasi RABit |
| `config.js` | Alamat dan kunci Supabase, diisi di langkah 5 |
| `supabase.sql` | Script database, dijalankan sekali di Supabase |
| `manifest.webmanifest` | Nama, warna, dan ikon saat RABit dipasang di HP |
| `sw.js` | Membuat RABit tetap bisa dibuka saat sinyal hilang |
| `icon-*.png`, `apple-touch-icon.png`, `favicon.png` | Ikon aplikasi |
| `README.md` | Panduan ini |

Selama `config.js` masih kosong, RABit berjalan dalam mode demo dan data hanya tersimpan di HP.

## Langkah setup

Semua langkah bisa dilakukan dari HP lewat browser. Waktu yang dibutuhkan sekitar 15 menit.

### 1. Unggah ke GitHub Pages

1. Buat repository baru di GitHub, misalnya `rabit`, dengan pilihan **Public**.
2. Tekan **Add file → Upload files**, lalu unggah semua file di atas. Tekan **Commit changes**.
3. Buka **Settings → Pages**. Pada **Source** pilih **Deploy from a branch**, branch `main`, folder `/ (root)`, lalu **Save**.
4. Tunggu 1–2 menit. Alamat aplikasi muncul di halaman yang sama, misalnya `https://namaanda.github.io/rabit/`.

### 2. Buat proyek Supabase

1. Buka [supabase.com](https://supabase.com) dan masuk (bisa memakai akun GitHub).
2. Tekan **New project**. Isi nama `rabit`, buat **Database password** (simpan di tempat aman, tidak dipakai di aplikasi), pilih region **Southeast Asia (Singapore)**, lalu **Create new project**.
3. Tunggu sampai proyek selesai disiapkan.

Gunakan proyek baru khusus RABit, jangan proyek yang sudah dipakai aplikasi lain.

### 3. Jalankan script database

1. Di GitHub, buka file `supabase.sql` lalu tekan tombol **Copy raw file** (ikon salin di atas isi file). Jika tombol itu tidak ada, tekan **Raw**, lalu salin seluruh isinya.
2. Di Supabase, buka menu **SQL Editor**, tekan **New query**, tempel isinya, lalu tekan **Run**.
3. Berhasil jika muncul tulisan **Success. No rows returned**.

Script ini aman dijalankan ulang, misalnya saat ada versi baru.

### 4. Matikan konfirmasi email

1. Buka **Authentication → Sign In / Providers → Email**.
2. Matikan **Confirm email**, lalu **Save**.

Langkah ini wajib. Layanan email bawaan Supabase hanya mengirim ke anggota tim proyek Supabase, sehingga staf tidak akan menerima email konfirmasi dan tidak bisa masuk.

### 5. Isi config.js

1. Di Supabase, tekan tombol **Connect** di bagian atas halaman proyek. Salin **Project URL** dan **Publishable key** (diawali `sb_publishable_`).
   Keduanya juga ada di **Project Settings → Data API** (Project URL) dan **Project Settings → API Keys** (Publishable key).
2. Di GitHub, buka `config.js`, tekan ikon pensil, lalu isi:

   ```js
   window.RABIT_CONFIG = {
     url: 'https://abcdefghijklmnop.supabase.co',
     key: 'sb_publishable_xxxxxxxxxxxx'
   };
   ```

3. Tekan **Commit changes**. Tunggu 1–2 menit sampai GitHub Pages diperbarui.

Publishable key memang dirancang untuk dipasang di aplikasi. Jangan pernah memakai **Secret key** (`sb_secret_...`) atau `service_role` di file ini. Jika itu terjadi, RABit menolak berjalan dan menampilkan peringatan.

### 6. Daftarkan perusahaan

1. Buka alamat aplikasi, tekan **Daftarkan perusahaan baru**. Akun pertama otomatis menjadi direktur.
2. Tambahkan finance dan staf di **Setelan → Tim**. Berikan email dan kata sandinya kepada masing-masing.
3. Buat proyek di **Setelan → Proyek dan anggaran**, lalu centang staf yang boleh mengaksesnya.
4. Bagikan alamat aplikasi ke tim, lalu minta mereka memasangnya di HP (lihat bagian berikut).

## Memasang di HP

RABit bisa dipasang seperti aplikasi biasa tanpa Play Store. Setelah dipasang, RABit punya ikon sendiri di layar utama, terbuka layar penuh, dan tetap bisa dibuka saat sinyal hilang. Pembaruan masuk otomatis.

- **Android:** buka alamat aplikasi di Chrome, lalu tekan **Pasang RABit di HP** di halaman masuk. Bisa juga lewat menu **⋮ → Instal aplikasi** (atau **Tambahkan ke layar utama**).
- **iPhone dan iPad:** buka alamat aplikasi di Safari, tekan tombol **Bagikan**, lalu pilih **Tambahkan ke Layar Utama**. Di iOS terbaru, tombol Bagikan ada di menu **⋯** di samping alamat. Setelah terpasang, masuk sekali lagi di aplikasinya.

Petunjuk yang sama ada di aplikasi: **Setelan → Pasang aplikasi di HP**.

## Hal yang perlu diketahui

- **Hak akses dijaga di server.** Staf hanya bisa membaca dan mengubah RAB dari proyek yang diikutinya. Staf tidak bisa menyetujui RAB atau mencatat pencairan. Finance hanya bisa menyetujui RAB sampai batas persetujuan, di atas itu wajib direktur.
- **Bisa dipakai saat sinyal hilang.** Perubahan disimpan dulu di HP, lalu dikirim otomatis saat online. Jika dua orang mengubah RAB yang sama, keduanya digabung.
- **Proyek gratis Supabase dijeda** jika tidak dipakai selama 7 hari. Buka dashboard Supabase lalu tekan **Resume project**. Data tidak hilang.
- **Paket gratis tidak punya cadangan otomatis.** Unduh **Rekap anggaran** dalam format Excel secara berkala sebagai cadangan.
- **Kapasitas paket gratis** sekitar 500 MB database dan 1 GB foto, cukup untuk ribuan RAB dan foto nota.

## Masalah umum

**Muncul "Database belum disiapkan"**
Jalankan `supabase.sql` (langkah 3).

**Muncul "Email belum dikonfirmasi"**
Akun dibuat sebelum Confirm email dimatikan. Buka **Authentication → Users**, hapus akun tersebut, lalu daftarkan ulang dari aplikasi.

**Staf lupa kata sandi**
Direktur membuka **Setelan → Tim**, memilih nama staf, mengisi **Kata sandi baru**, lalu **Simpan**.

**Direktur lupa kata sandi**
Di Supabase, buka **SQL Editor** dan jalankan (ganti email dan kata sandinya):

```sql
update auth.users
set encrypted_password = extensions.crypt('katasandibaru', extensions.gen_salt('bf', 10))
where email = 'direktur@perusahaan.co.id';
```

**Perubahan dari HP lain belum muncul**
Buka **Setelan → Perbarui data**. Pastikan proyek Supabase tidak sedang dijeda.

**Staf keluar dari perusahaan**
Direktur membuka **Setelan → Tim**, memilih nama staf, lalu **Cabut akses**. Riwayat RAB yang pernah dibuatnya tetap tersimpan.
