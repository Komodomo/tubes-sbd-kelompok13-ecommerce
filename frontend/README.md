# Frontend OmniStore OMS

Aplikasi statis (HTML + Tailwind CDN + Vanilla JS + Chart.js CDN). Tanpa Node.js.

## Cara membuka
1. Pastikan backend jalan: `docker compose up -d` lalu cek http://localhost:8000/api/health
2. Klik dua kali `frontend/index.html` (dibuka di browser). Butuh internet untuk memuat CDN.

Backend mengizinkan CORS (`Access-Control-Allow-Origin: *`), jadi tidak perlu server tambahan.
Untuk mengganti alamat API: di Console browser jalankan `localStorage.setItem('api_base','http://IP-SERVER:8000/api')`.

## Akun demo
admin1 / Admin@123, operator1 / Operator@123, manager1 / Manager@123
