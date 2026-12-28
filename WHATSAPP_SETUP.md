# Persiapan WhatsApp KasKita

KasKita disiapkan untuk memakai **Meta WhatsApp Cloud API** sebagai penyedia resmi. Integrasi ini sengaja belum mengirim pesan apa pun sampai admin memiliki akun bisnis dan kredensial yang valid.

## Status saat ini

- Endpoint pemeriksaan kesiapan admin: `/functions/v1/whatsapp-status`.
- Endpoint memerlukan sesi login Supabase yang valid dan role `admin`.
- Token dan Phone Number ID tidak pernah dikirim ke browser atau dikembalikan oleh endpoint.
- Belum ada pengiriman pesan, pengingat terjadwal, atau biaya WhatsApp yang berjalan.
- Nomor telepon anggota menggunakan data kontak anggota yang sudah ada; pastikan format internasional dan persetujuan penerima sebelum pengiriman diaktifkan.

## Yang perlu disiapkan

1. Masuk ke [Meta for Developers](https://developers.facebook.com/) menggunakan akun Meta.
2. Buat aplikasi dengan use case WhatsApp dan hubungkan Business Portfolio.
3. Tambahkan WhatsApp Business Account dan nomor bisnis yang dapat diverifikasi.
4. Ambil **Phone Number ID** serta token akses yang sesuai. Untuk produksi, gunakan system-user access token dengan izin minimum yang diperlukan.
5. Di Supabase Dashboard, buka **Edge Functions → Secrets**, lalu tambahkan:
   - `WHATSAPP_ACCESS_TOKEN` = token akses Meta.
   - `WHATSAPP_PHONE_NUMBER_ID` = ID nomor telepon dari WhatsApp Manager.
6. Jangan pernah menaruh token ini di `index.html`, GitHub, pesan chat, atau variabel frontend.

Panduan resmi:
- [Meta WhatsApp Cloud API](https://developers.facebook.com/docs/whatsapp/cloud-api/overview)
- [Supabase Edge Function secrets](https://supabase.com/docs/guides/functions/secrets)

## Endpoint pemeriksaan

Endpoint `whatsapp-status` hanya memberi status konfigurasi kepada admin. Endpoint ini tidak mengirim pesan. Setelah kredensial disimpan, tahap berikutnya adalah menambahkan template pesan yang disetujui Meta, persetujuan anggota, antrean dan riwayat pengiriman, batas percobaan ulang, serta jadwal pengingat.

## Catatan keamanan

- Jangan mengirim pesan kepada anggota yang belum memberikan persetujuan.
- Gunakan template WhatsApp yang sesuai untuk pesan yang dimulai oleh bisnis.
- Simpan token hanya di Supabase Edge Function Secrets.
- Jangan menonaktifkan verifikasi JWT untuk endpoint admin.
