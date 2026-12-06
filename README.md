# CGV Booking System — BTL2 Hệ Quản Trị Cơ Sở Dữ Liệu (CO2014 - Nhóm 6)

## 1. Phân công nhóm (Groups A / B / C / D)
- **Nhóm A (Khang):** `User_account`, `Admin`, `Customer`, `Membership_tier`, `Point_history`, `Wishlist`, RB8–RB9, Trigger 2.2.2 (`current_year_spending`), `sp_customer_spending_report` (2.3), `fn_calc_booking_points` (2.4), UI 3.3 (`CustomerReportPage`).
- **Nhóm B (Khánh):** `Cinema`, `Screening_room`, `Seat`, `Movie` (+ 3 bảng đa trị), `Showtime`, RB1–RB2, RB11, Trigger `capacity` & `prequel_id`, 3 thủ tục 2.1 (`sp_insert_showtime`, `sp_update_showtime`, `sp_delete_showtime`), khung app + UI 3.1 (`ShowtimeManager`).
- **Nhóm C (Thịnh):** `Booking`, `Ticket`, `Voucher`, `Combo_item`, `Combo_item_line`, `Payment` (+ 3 bảng con), RB3–RB7, RB10, RB12–RB13, RB15, Trigger 2.2.2 (`Booking.total_amount`), thủ tục quản lý đặt vé/combo/voucher/thanh toán, UI Đặt vé / Thanh toán / Combo / Voucher.
- **Nhóm D (Phương):** Tích hợp repo, `sql/seed/03_sample_nhomC.sql`, `sql/run_all.sql`, `sp_list_showtimes` (2.3), `fn_room_occupancy_rate` (2.4), nâng cấp UI 3.2 (`ShowtimeManager` + Room Occupancy Checker), script kiểm thử tích hợp `test/test_nhomD.sql`.

---

## 2. Cấu trúc thư mục
```text
sql/
  01_ddl_nhomB.sql            # DDL Cinema, Screening_room, Seat, Movie, Showtime
  02_ddl_nhomA.sql            # DDL User_account, Admin, Membership_tier, Customer, Point_history, Wishlist
  03_ddl_nhomC.sql            # DDL Voucher, Booking, Ticket, Combo_item, Combo_item_line, Payment + 3 subclass
  triggers/
    01_triggers_nhomB.sql     # Trigger capacity, prequel, RB1, RB2
    02_triggers_nhomC.sql     # Trigger RB3, RB4, RB5 (total_amount), RB6, RB7
    03_triggers_nhomA.sql     # Trigger RB8, current_year_spending (2.2.2)
  routines/
    01_sp_nhomB.sql           # 2.1: sp_insert_showtime, sp_update_showtime, sp_delete_showtime
    02_sp_fn_nhomA.sql        # 2.3 (sp_customer_spending_report), 2.4 (fn_calc_booking_points), review năm
    04_sp_nhomC.sql           # Thủ tục Voucher, Combo, Booking, Ticket, Payment
    03_sp_fn_nhomD.sql        # 2.3 (sp_list_showtimes), 2.4 (fn_room_occupancy_rate)
  seed/
    01_sample_nhomB.sql       # Dữ liệu mẫu nhóm B
    02_sample_nhomA.sql       # Dữ liệu mẫu nhóm A
    03_sample_nhomC.sql       # Dữ liệu mẫu nhóm C (tất cả 23 bảng >= 5 dòng)
  run_all.sql                 # Script tổng khởi tạo toàn bộ CSDL sạch từ đầu
test/
  test_nhomA.sql              # Kiểm thử độc lập nhóm A
  test_nhomB.sql              # Kiểm thử trigger & thủ tục Showtime (nhóm B)
  test_nhomC.sql              # Kiểm thử trigger RB3..RB7 (nhóm C)
  test_nhomD.sql              # Kiểm thử tích hợp 23 bảng, RB6, sp_list_showtimes, fn_room_occupancy_rate
app/
  backend/                    # Bun + ElysiaJS + mysql2 (port 5000)
  frontend/                   # React + TypeScript + Vite (port 5173)
```

---

## 3. Khởi tạo Database (MySQL 8)
Chạy bằng **MySQL CLI** từ thư mục `sql/` (không dùng VS Code Database Client extension vì không hỗ trợ `DELIMITER`):
```bash
cd sql
mysql -u root -p --default-character-set=utf8mb4 < run_all.sql
```
*(Nếu MySQL bật binary log với user không có quyền SUPER, chạy thêm `SET GLOBAL log_bin_trust_function_creators = 1;`.)*

---

## 4. Chạy Script Kiểm Thử SQL
Từ thư mục gốc repo (dùng `--force` để chạy qua các ca `EXPECT ERROR` có chủ đích):
```powershell
cmd /c "mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test\test_nhomD.sql"
cmd /c "mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test\test_nhomB.sql"
cmd /c "mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test\test_nhomC.sql"
```

---

## 5. Chạy Ứng Dụng (Backend & Frontend)

### Cách nhanh: một lệnh duy nhất (Windows PowerShell, từ thư mục gốc repo)
```powershell
.\start.ps1            # tạo .env nếu thiếu, bun install nếu thiếu, chạy backend + frontend
.\start.ps1 -ResetDb   # như trên, nhưng chạy lại sql/run_all.sql trước (XÓA toàn bộ dữ liệu cũ)
```
Mật khẩu MySQL lấy từ `app/backend/.env` (`DB_PASSWORD`). Ctrl+C dừng cả hai.
Nếu đã có `.env` và `node_modules`, có thể chạy `bun run dev` ở thư mục gốc (mọi hệ điều hành).

### Hoặc chạy riêng từng phần

### Backend (Bun + ElysiaJS)
```bash
cd app/backend
cp .env.example .env   # Cập nhật DB_PASSWORD (và DB_PORT nếu cần)
bun install
bun run dev            # http://localhost:5000/api
```

### Frontend (React + Vite)
```bash
cd app/frontend
cp .env.example .env
bun install
bun run dev            # http://localhost:5173
```
