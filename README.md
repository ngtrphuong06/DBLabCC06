# CGV Booking System - BTL2 Database Systems (CO2014 - Nhóm 6)

## 1. Khởi tạo Database (MySQL 8)
```bash
cd sql
mysql -u root -p < run_all.sql
```

## 2. Chạy Backend (Bun + ElysiaJS)
```bash
cd app/backend
cp .env.example .env   # Sửa DB_PASSWORD theo máy cá nhân
bun install
bun run dev
```
## 3. Chạy Frontend (React + Vite)
```bash
cd app/frontend
cp .env.example .env
bun install
bun run dev
```
