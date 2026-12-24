# WA Gateway — Node.js + SQLite + AdminLTE + MikroTik (ROS 6/7)

Repository resmi: **[cyber0404/wa-gateway](https://github.com/cyber0404/wa-gateway)**

Created by **Cyber004**.

Aplikasi **WhatsApp Gateway Multi-User** ringan berbasis **Node.js**, **Express**, **Socket.IO**, **Baileys**, **SQLite (`better-sqlite3` WAL mode)**, dan tampilan klasik **AdminLTE**. Dirancang khusus untuk deployment cepat dan hemat resource di **Linux** tanpa memerlukan database server terpisah (MySQL/PostgreSQL).

---

## Instal Paling Mudah di Server STB (Debian/Ubuntu)

Cukup tiga perintah ini:

```bash
git clone https://github.com/cyber0404/wa-gateway.git
cd wa-gateway
sudo bash quick-install.sh
```

Selesai. Script itu otomatis memasang Node.js 22 bila belum ada (atau masih
di bawah versi 20), memasang dependensi, membuat `.env` dengan password admin
acak, memasang service `wa-gateway` yang jalan sendiri sesudah STB restart,
lalu memeriksa aplikasinya benar-benar menjawab sebelum menyatakan berhasil.
Di akhir script menampilkan alamat buka aplikasi (port bawaan **3200**, otomatis
geser bila port itu sudah dipakai aplikasi lain) beserta email dan password
admin. Simpan password yang ditampilkan itu.

Update nanti juga cukup:

```bash
cd wa-gateway
git pull
sudo bash quick-install.sh
```

Data, sesi WhatsApp, dan `.env` tidak disentuh saat update. Kode lama
dibackup dulu dan dikembalikan otomatis bila versi baru gagal jalan.

Cara manual di bawah ini hanya bila ingin mengatur sendiri.

---

## Fitur Utama

### 1. Multi-User & Panel Admin
- Halaman **Register (Gratis)** dan **Login** dengan proteksi rate-limiter & session tersimpan di SQLite.
- Setiap user memiliki **API Key** sendiri (bisa di-regenerate kapan saja).
- **Admin Panel** untuk mengelola daftar user, mengatur batas maksimal device per user, mengaktifkan/menonaktifkan akun, serta membuka/menutup halaman registrasi.

### 2. WhatsApp Device Manager
- Multi-device per user dengan **Scan QR Code** dan **Pairing Code** secara real-time via Socket.IO.
- Auto-reconnect otomatis saat server restart.
- Pengaturan per-device: **Webhook URL**, **Delay Kirim**, **Auto Read**, **Typing Indicator**, dan **Auto Reject Call**.

### 3. REST API & Webhook
- Mendukung pengiriman **Text**, **Media** (gambar/video/audio/dokumen via URL), **Location**, **vCard**, dan **Poll**.
- Endpoint cek nomor terdaftar (`/api/check-number`), daftar grup (`/api/groups`), dan daftar device (`/api/devices`).
- Forward pesan masuk secara real-time ke **Webhook URL** masing-masing device (`POST` JSON).
- Dilengkapi halaman **REST API Docs** lengkap dengan contoh `curl`.

### 4. Auto-Reply, Phonebook & Campaign / Blast
- **Auto-Reply:** Pencocokan keyword `contain` atau `equal` dengan balasan teks maupun file media.
- **Phonebook:** Manajemen Tag/Grup, tambah kontak manual, **Import/Export CSV**, dan **Fetch Groups** langsung dari WhatsApp.
- **Campaign / Blast:** Pengiriman pesan massal terjadwal berbasis antrean SQLite dengan template `{name}`, delay anti-ban, serta kontrol **Pause / Resume**.
- **Riwayat Pesan:** Log pesan masuk & keluar beserta status pengirimannya.

### 5. Monitoring & Manajemen MikroTik (RouterOS v6 & v7)
- Mendukung banyak router via **RouterOS API** (`8728` / `8729` TLS) dengan password terenkripsi **AES-256-GCM** di SQLite.
- **Overview Router:** CPU Load, Board, versi ROS, Uptime, jumlah PPPoE Active, Hotspot Active, dan status Interface.
- **PPPoE Management:** Tambah Secret, **Isolir (Ganti Profile + Auto-Kick)** & **Buka Isolir** (otomatis kembali ke profile asal), Disable/Enable, Hapus, dan Kick sesi aktif.
- **Hotspot Management:** Tambah User, **Generate Voucher Massal** (hingga 200 voucher), Disable/Enable, Hapus, dan Kick sesi aktif.
- **Notifikasi Login/Logout PPPoE & Router Down/Up ke WhatsApp:**
  - **Polling otomatis** tiap 30 detik.
  - **Generator Script `/tool fetch` (ROS 6 & ROS 7)** langsung di menu **MikroTik → Script Monitoring PPPoE** dengan URL aplikasi dan API Key terisi otomatis.

---

## Persyaratan Sistem (Linux)
- OS: **Ubuntu 20.04 / 22.04 / 24.04** atau **Debian 11 / 12**
- **Node.js v20 LTS** atau **v22 LTS**
- Paket build native untuk `better-sqlite3`: `build-essential`, `python3`, `sqlite3`

---

## Cara Install di Linux (Ubuntu / Debian)

### 1. Install Node.js & Dependensi Sistem
```bash
sudo apt update
sudo apt install -y curl git build-essential python3 sqlite3

# Install Node.js 20 LTS (jika belum terpasang)
curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
sudo apt install -y nodejs
```

### 2. Clone Repository & Install Package
```bash
git clone https://github.com/cyber0404/wa-gateway.git
cd wa-gateway
npm install --omit=dev
```

### 3. Konfigurasi Environment (`.env`)
```bash
cp .env.example .env
nano .env
```
Sesuaikan nilai berikut di `.env`:
```env
PORT=3200
NODE_ENV=production
APP_NAME="WA Gateway"
APP_URL=https://wa.domainanda.com
SESSION_SECRET=ganti-dengan-string-acak-yang-panjang-dan-aman
DB_PATH=./data/app.sqlite
SESSIONS_DIR=./data/sessions
UPLOADS_DIR=./data/uploads
ADMIN_EMAIL=admin@admin.com
ADMIN_PASSWORD=ganti-password-admin
```

### 4. Menjalankan Aplikasi

#### Opsi A: Menggunakan PM2 (Rekomendasi)
```bash
sudo npm install -g pm2
pm2 start ecosystem.config.cjs
pm2 save
pm2 startup
```
> **Catatan:** Jangan ubah `instances: 1` di `ecosystem.config.cjs` karena Baileys dan SQLite berjalan dengan pola single-instance.

#### Opsi B: Menggunakan `systemd`
Salin contoh service dari [deploy/wa-gateway.service](deploy/wa-gateway.service):
```bash
sudo cp deploy/wa-gateway.service /etc/systemd/system/wa-gateway.service
sudo nano /etc/systemd/system/wa-gateway.service   # sesuaikan WorkingDirectory & User
sudo systemctl daemon-reload
sudo systemctl enable --now wa-gateway
sudo systemctl status wa-gateway
```

### 5. Reverse Proxy Nginx + HTTPS (Certbot)
Contoh konfigurasi tersedia di [deploy/nginx.conf](deploy/nginx.conf):
```bash
sudo apt install -y nginx certbot python3-certbot-nginx
sudo cp deploy/nginx.conf /etc/nginx/sites-available/wa-gateway
sudo nano /etc/nginx/sites-available/wa-gateway   # sesuaikan server_name & port proxy_pass
sudo ln -s /etc/nginx/sites-available/wa-gateway /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d wa.domainanda.com
```

---

## Login Admin
Setelah server berjalan pertama kali, akun Admin otomatis dibuat berdasarkan `.env`:
- **Email:** `admin@admin.com`
- **Password:** password acak yang ditampilkan `quick-install.sh` saat instal
  pertama (tersimpan di `/opt/wa-gateway/.env`), atau sesuai
  `ADMIN_PASSWORD` di `.env` bila instal manual.

> Segera ubah password admin melalui menu **Profil & API Key** setelah login pertama.

---

## Update Aplikasi
```bash
cd wa-gateway
git pull
sudo bash quick-install.sh
```
Data, sesi WhatsApp, dan `.env` tidak disentuh saat update.

---

## Backup & Restore Data
Seluruh data persisten berada di dalam satu folder `data/` (instal quick-install: `/opt/wa-gateway/data/`):
- `data/app.sqlite` — Database SQLite utama
- `data/sessions/` — Sesi WhatsApp Baileys
- `data/uploads/` — Media upload (Auto-Reply & Campaign)

Backup database dengan aman saat aplikasi tetap berjalan:
```bash
sqlite3 data/app.sqlite ".backup 'backup-app.sqlite'"
```
Untuk backup lengkap beserta sesi WhatsApp:
```bash
tar -czf backup-wa-gateway-$(date +%F).tar.gz data/ .env
```
