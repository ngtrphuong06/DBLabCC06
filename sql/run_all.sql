-- =====================================================================
-- Master Setup Script — CGV Booking System (BTL2 - Nhom 6)
-- Integrates Group A, B, C, and D in strict foreign-key & trigger order.
--
-- Usage (run from the sql/ directory with mysql CLI, not VS Code extension):
--   cd sql
--   mysql -u root -p --default-character-set=utf8mb4 < run_all.sql
-- =====================================================================

SET NAMES utf8mb4;

DROP DATABASE IF EXISTS cgv_booking_system;
CREATE DATABASE cgv_booking_system
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;

USE cgv_booking_system;

-- 1. DDL (Group B -> Group A -> Group C)
SOURCE 01_ddl_nhomB.sql;
SOURCE 02_ddl_nhomA.sql;
SOURCE 03_ddl_nhomC.sql;

-- 2. Triggers (Group B -> Group C total_amount -> Group A spending)
SOURCE triggers/01_triggers_nhomB.sql;
SOURCE triggers/02_triggers_nhomC.sql;
SOURCE triggers/03_triggers_nhomA.sql;

-- 3. Routines (Procedures & Functions: B -> A -> C -> D)
SOURCE routines/01_sp_nhomB.sql;
SOURCE routines/02_sp_fn_nhomA.sql;
SOURCE routines/04_sp_nhomC.sql;
SOURCE routines/03_sp_fn_nhomD.sql;

-- 4. Sample Data (Group B -> Group A -> Group C)
SOURCE seed/01_sample_nhomB.sql;
SOURCE seed/02_sample_nhomA.sql;
SOURCE seed/03_sample_nhomC.sql;
