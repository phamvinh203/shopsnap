# ShopSnap — Kế Hoạch Chuyển Đổi & Phát Triển Hệ Thống (Flutter + REST API + SQLite)

> **Trạng thái hiện tại:** ✅ **Hoàn tất toàn bộ Phase 1 → Phase 7** (đã nghiệm thu đầy đủ build, unit, integration, migration, security & E2E tests trên cả Backend SQLite và Flutter Mobile).  
> **Ngày hoàn thành:** 2026-12-17  
> **Phạm vi:** Toàn bộ workspace `d:\PROJECT\project_shopsnap` (`backend/`, `mobile/`, `shopsnap/`).  
> **Nguyên tắc:** Mọi nhận định AS-IS dưới đây đều được đối chiếu trực tiếp từ mã nguồn thực tế; ưu tiên tái sử dụng tối đa các module ổn định, không thay đổi business logic, không xóa dữ liệu/database cũ trước khi nghiệm thu.

---

## Mục lục

1. [Tổng quan hệ thống hiện tại (AS-IS)](#1-tổng-quan-hệ-thống-hiện-tại-as-is)
2. [Kiến trúc hệ thống mục tiêu (TO-BE)](#2-kiến-trúc-hệ-thống-mục-tiêu-to-be)
3. [Danh sách chức năng](#3-danh-sách-chức-năng)
4. [Cấu trúc thư mục đề xuất](#4-cấu-trúc-thư-mục-đề-xuất)
5. [Database Schema mới (SQLite)](#5-database-schema-mới-sqlite)
6. [Danh sách REST API Endpoints](#6-danh-sách-rest-api-endpoints)
7. [Danh sách màn hình Flutter](#7-danh-sách-màn-hình-flutter)
8. [Kế hoạch Migration dữ liệu (PostgreSQL → SQLite)](#8-kế-hoạch-migration-dữ-liệu-postgresql--sqlite)
9. [Roadmap theo từng giai đoạn (Phase 1 – Phase 7)](#9-roadmap-theo-từng-giai-đoạn-phase-1--phase-7)
10. [Checklist công việc theo mức độ ưu tiên (P0, P1, P2)](#10-checklist-công-việc-theo-mức-độ-ưu-tiên-p0-p1-p2)
11. [Dependencies giữa các nhiệm vụ](#11-dependencies-giữa-các-nhiệm-vụ)
12. [Rủi ro và phương án xử lý](#12-rủi-ro-và-phương-án-xử-lý)
13. [Tiêu chí nghiệm thu cho từng giai đoạn](#13-tiêu-chí-nghiệm-thu-cho-từng-giai-đoạn)

---

## 1. Tổng quan hệ thống hiện tại (AS-IS)

### 1.1. Môi trường & Công nghệ thực tế

| Thành phần | Công nghệ / Phiên bản thực tế | Nguồn đối chiếu |
|---|---|---|
| **Runtime Backend** | Node.js `v24.22.3`, npm `11.19.1`, TypeScript `^5.4.2` | `node -v`, `backend/package.json` |
| **Framework Backend** | NestJS `^10.0.0` (Express), `@nestjs/swagger ^7.3.0`, `@nestjs/throttler ^5.1.2`, `@nestjs/schedule ^4.1.2` | `backend/package.json`, `backend/src/app.module.ts` |
| **ORM & Database Backend** | Prisma `^5.10.2`, **PostgreSQL** (`DATABASE_URL=postgresql://...`) | `backend/prisma/schema.prisma`, `backend/.env` |
| **Bảo mật Backend** | JWT (`@nestjs/jwt ^10.2.0`, `passport-jwt`), mật khẩu & refresh token hash bằng `argon2 ^0.31.2` | `backend/src/auth/auth.service.ts` |
| **Mobile SDK** | Flutter `3.22.0` (stable), Dart `3.4.0`, app version `1.1.0+7` | `flutter --version`, `mobile/pubspec.yaml` |
| **State & Routing Mobile** | `flutter_riverpod ^2.5.1`, `go_router ^13.2.0` | `mobile/pubspec.yaml`, `mobile/lib/core/router/app_router.dart` |
| **Local DB Mobile** | `sqflite ^2.3.3+1` (SQLite local, schema version `7`, bật WAL + FK) | `mobile/lib/database/database_helper.dart` |
| **HTTP & Auth Mobile** | `http ^1.2.1` (`ApiClient`), `shared_preferences ^2.2.3` (`SharedPreferencesTokenStorage`) | `mobile/lib/core/network/api_client.dart`, `token_storage.dart` |
| **OCR / Barcode / Camera** | `mobile_scanner ^5.2.3`, `google_mlkit_text_recognition ^0.13.1`, `camera ^0.10.5+9`, Gemini Vision API (backend) | `mobile/pubspec.yaml`, `backend/src/ocr/ocr.service.ts` |
| **Kiểm thử hiện có** | Backend: **37** unit/integration specs (`src/**/*.spec.ts`) + **1** E2E (`test/app.e2e-spec.ts`). Mobile: **42** unit tests + **49** widget tests + **1** `widget_test.dart` | Kiểm đếm trực tiếp trong repo |

### 1.2. Cấu trúc Workspace & Trạng thái Git

- Workspace chứa **2 Git repository độc lập**: `backend/` (sạch, HEAD `2a0a794`) và `mobile/` (HEAD `01d21e2`, **đang có 8 file chỉnh sửa chưa commit + 1 file test untracked** `test/unit/sync_engine_recurring_shopping_test.dart` liên quan đồng bộ `recurring_expenses` và `shopping_list`).
- Thư mục `shopsnap/` chứa 12 file tài liệu thiết kế/spec (PRD, API spec v1/v2, DB schema, Roadmap v2, Feature specs Phase 2/3).
- Thư mục gốc có `CODE_AUDIT_REPORT.md` và `FINAL_AUDIT_REPORT.md` (ngày `2026-05-18`, phiên bản `1.0.0`) đã **lỗi thời** so với mã nguồn hiện tại (hiện đã hoàn thiện tới Phase 3 v1.1.0 với 129 test files).
- Thư mục `mobile/` hiện chứa rác build chưa dọn: 6 file APK (`ShopSnap-v1.0.2.apk` → `ShopSnap-v1.1.0.apk`) và 9 file log (`a.log`, `build-apk.log`, `fulltest.log`, `pw.log`, `t.log`, `test_f5.log`, ...).

### 1.3. Phân tích Database hiện tại

#### A. Backend Database (PostgreSQL — `backend/prisma/schema.prisma`)
Gồm **15 models**:
1. `User` (`users`) — PK UUID, unique `email`, `password_hash`, `refresh_hash`.
2. `Category` (`categories`) — PK `VarChar(36)` (slug cho 6 default như `cat_food`, UUID cho custom), self-relation `parent_id`, soft-delete song song `is_deleted` + `deleted_at`.
3. `Item` (`items`) — PK UUID, FK `user_id`, `category_id`, `merchant_id`, giá integer VND (`price`, `quantity`, `total_price`), `sticker_data Json?`, `purchase_date Timestamptz`, soft-delete.
4. `PriceHistory` (`price_history`) — auto-insert mỗi lần tạo Item để so sánh giá.
5. `Budget` (`budgets`) — `period_type` (`day|week|month|custom`), `start_date`/`end_date` (`YYYY-MM-DD`), `total_amount`, `alert_threshold`, `is_recurring`, soft-delete.
6. `CategoryBudget` (`category_budgets`) — unique `(budget_id, category_id)`, hạn mức riêng theo danh mục.
7. `BudgetAlert` (`budget_alerts`) — lịch sử 4 loại cảnh báo (`threshold_reached`, `budget_exceeded`, `category_threshold_reached`, `category_exceeded`).
8. `BarcodeContribution` (`barcode_contributions`) — đóng góp mã vạch từ người dùng (`pending_review`).
9. `CategoryCorrection` (`category_corrections`) — unique `(user_id, item_name_normalized, corrected_category_id)` cho auto-classifier học hỏi.
10. `SyncLog` (`sync_log`) — audit trail sync.
11. `SyncRecord` (`sync_records`) — store server-side LWW cho `/sync/push` & `/sync/pull`, unique `(user_id, entity, local_id)`.
12. `NotificationPreference` (`notification_preferences`) — PK `user_id`, cờ `budget_alerts`, `price_alerts`, `recurring_alerts`.
13. `NotificationOutbox` (`notification_outbox`) — outbox thông báo, cột `payload Json?`.
14. `Merchant` (`merchants`) — unique `(user_id, normalized_name)`, dẫn xuất từ `Item.store_name`.
15. `RecurringExpense` (`recurring_expenses`) — khoản chi lặp hằng tháng, `due_day` (1..28), `next_due_date`, `last_reminded_cycle`.

> **Phát hiện nghiêm trọng về Migration Drift:** Thư mục `backend/prisma/migrations/` hiện chỉ có duy nhất 1 migration (`20260912231840_them_sql/migration.sql`) chứa **10 bảng**; **thiếu hoàn toàn 5 bảng mới** (`sync_records`, `notification_preferences`, `notification_outbox`, `merchants`, `recurring_expenses`) và cột `items.merchant_id`. Do đó `prisma migrate deploy` trên DB trống hiện tại sẽ không khớp với `schema.prisma`.

#### B. Mobile Local Database (SQLite — `mobile/lib/database/database_helper.dart`)
- Đã sử dụng **SQLite (`sqflite`)** phiên bản schema **v7**, bật `PRAGMA foreign_keys = ON`, `PRAGMA journal_mode = WAL`, `PRAGMA cache_size = -4000`.
- Gồm **11 bảng**: `categories`, `items`, `price_history`, `budgets`, `budget_alerts`, `sync_queue`, `sync_metadata`, `barcode_cache`, `shopping_list_items`, `recurring_expenses`, `schema_migrations`.
- Cơ chế migration v1→v7 rõ ràng, an toàn, có unit test riêng cho migration v6 và v7.

### 1.4. Phân tích vấn đề kỹ thuật, bảo mật & rủi ro chuyển đổi (từ source code thực tế)

| # | Nhóm | Vấn đề phát hiện trong mã nguồn | Vị trí chính xác | Mức độ |
|---|---|---|---|---|
| 1 | **SQLite Compat** | Prisma dùng 4 native type PostgreSQL (`@db.Uuid`, `@db.VarChar`, `@db.Text`, `@db.Timestamptz`) không tồn tại trên SQLite connector | `backend/prisma/schema.prisma` | **Critical** |
| 2 | **SQLite Compat** | Prisma 5.10.2 với SQLite **không hỗ trợ kiểu `Json`** (`Item.sticker_data`, `NotificationOutbox.payload`) | `schema.prisma:109,338`, `notifications.service.ts:40,51,100` | **Critical** |
| 3 | **SQLite Compat** | **5 truy vấn dùng `mode: 'insensitive'`** — Prisma SQLite không hỗ trợ; ngoài ra `LIKE` của SQLite chỉ case-insensitive với ASCII, không xử lý chữ hoa/thường tiếng Việt Unicode (`Đ`/`đ`, `Ă`/`ă`) | `categories.service.ts:237`, `items.service.ts:70,75,384,475` | **Critical** |
| 4 | **SQLite Compat** | Transaction dùng `isolationLevel: Prisma.TransactionIsolationLevel.Serializable` — Prisma SQLite không hỗ trợ tham số `isolationLevel` | `budget-alert-checker.service.ts:297-298` | **Critical** |
| 5 | **DB Integrity** | Migration drift giữa `prisma/migrations/` (10 bảng) và `schema.prisma` (15 bảng) | `backend/prisma/migrations/` | **High** |
| 6 | **Security** | `POST /auth/refresh` decode `dto.refreshToken.split('.')[1]` bằng `JSON.parse` không bọc `try/catch` → token sai định dạng gây crash **500** thay vì **401** | `backend/src/auth/auth.controller.ts:45-50` | **High** |
| 7 | **Security** | `POST /ocr/scan-vision` (gọi `GEMINI_API_KEY` trả phí) và `POST /ocr/parse` **không có `@UseGuards(JwtAuthGuard)`** | `backend/src/ocr/ocr.controller.ts:13-30` | **High** |
| 8 | **Security** | Mobile lưu `accessToken` & `refreshToken` dưới dạng plaintext trong `SharedPreferences` | `mobile/lib/core/network/token_storage.dart:26` | **High** |
| 9 | **API Contract** | `GET /auth/me` khai báo `@ApiResponse(UserResponseDto)` nhưng thực tế chỉ trả `{ userId, email }` (thiếu `id`, `name`, `createdAt`) | `backend/src/auth/auth.controller.ts:64-71` | **Medium** |
| 10 | **API Contract** | Error response không đồng nhất: domain mới trả `{ error: { code, message, field?, timestamp } }`, module cũ & `ValidationPipe` trả `{ statusCode, message, error }` | `backend/src/common/filters/http-exception.filter.ts` | **Medium** |
| 11 | **API Gap** | Có model `NotificationPreference` trong DB nhưng **chưa có REST endpoint** `GET/PATCH /notifications/preferences` để mobile đồng bộ cấu hình thông báo | `backend/src/notifications/notifications.controller.ts` | **Medium** |
| 12 | **Architecture** | `SyncService` chỉ ghi JSON thô vào `sync_records`, không đồng bộ sang bảng nghiệp vụ (`items`, `budgets`, ...) — cần làm rõ ranh giới REST CRUD vs Sync | `backend/src/sync/sync.service.ts` | **Medium** |
| 13 | **Mobile Arch** | Mobile tổ chức theo Layer-first (`screens/`, `providers/`, `services/`, `database/daos/`), một số `AsyncNotifier` gọi trực tiếp cả `ApiService` và `DAO` mà chưa qua lớp `Repository` thống nhất | `mobile/lib/providers/items_provider.dart`, `summary_provider.dart` | **Medium** |
| 14 | **Hygiene** | 6 file APK + 9 file `.log` nằm ở gốc `mobile/`; 8 file uncommitted trong `mobile/` | `mobile/` | **Low** |

### 1.5. Ma trận Tái sử dụng / Refactor / Loại bỏ

| Thành phần | Quyết định | Lý do |
|---|---|---|
| NestJS 10 core, 12 domain modules, business logic (`BudgetAlertChecker`, `BudgetRollover`, `CategoryClassifier`, `OcrService`, `AiAssistant`, `RecurringDetection`, `MerchantsService`) | **Tái sử dụng (Reuse)** | Nghiệp vụ đầy đủ, đã có 37 bộ spec test kiểm chứng; không viết lại để tránh sai lệch business logic. |
| Prisma ORM (`5.10.2`) trên Backend | **Giữ lại & Chuyển đổi connector sang `sqlite`** | Tái sử dụng toàn bộ model/type/query, chỉ chuyển đổi các điểm không tương thích PostgreSQL → SQLite; không thêm ORM mới. |
| `PrismaService`, `GlobalExceptionFilter`, `AuthController`, `OcrController`, `NotificationsController`, 5 query `mode: 'insensitive'`, transaction `BudgetAlertChecker` | **Refactor có mục tiêu** | Khắc phục tương thích SQLite, chuẩn hóa error/response, bổ sung PRAGMA WAL/FK, vá lỗ hổng bảo mật & thiếu endpoint. |
| Flutter 3.22 + Riverpod + GoRouter + Design System (`widgets/ui/`, `core/theme/`) + `sqflite` local DB + 92 test files | **Tái sử dụng & Tái cấu trúc dần sang Feature-first** | Đã hoạt động ổn định (v1.1.0), tái cấu trúc thư mục theo Feature-first kết hợp thêm lớp `Repository` và `SecureTokenStorage` mà không phá vỡ màn hình & test hiện có. |
| `SharedPreferencesTokenStorage` (plaintext token) | **Thay thế bằng `SecureTokenStorage`** | Lưu JWT an toàn qua Android Keystore / iOS Keychain (`flutter_secure_storage`), có migration đọc token cũ một lần rồi xóa khỏi `SharedPreferences`. |
| Các file `.log` tạm và APK cũ trong `mobile/` | **Loại bỏ (sau khi xác nhận)** | Giảm rác repo, bổ sung `.gitignore` cho `*.apk`, `*.log`. |
| `backend/prisma/migrations/20260912231840_them_sql` | **Lưu trữ (Archive) trong nhánh/thư mục `migrations_pg_archive/`** | Không xóa ngay cho tới khi nghiệm thu SQLite thành công; tạo chuỗi migration SQLite mới sạch và đầy đủ 15 bảng. |

---

## 2. Kiến trúc hệ thống mục tiêu (TO-BE)

### 2.1. Sơ đồ kiến trúc tổng thể

```mermaid
flowchart LR
    subgraph Mobile["Flutter Mobile App (Feature-first Architecture)"]
        UI["Presentation Layer\n(Screens, Widgets, Theme)"]
        State["State Management\n(Riverpod Providers / Notifiers)"]
        Repo["Repository Layer\n(Offline-first Coordinator)"]
        Remote["Remote Data Source\n(ApiClient HTTP/JSON + Auth Refresh)"]
        Local["Local Data Source\n(sqflite SQLite v7 + DAOs)"]
        Secure["SecureTokenStorage\n(Keystore / Keychain)"]

        UI --> State
        State --> Repo
        Repo --> Remote
        Repo --> Local
        Remote --> Secure
    end

    subgraph Backend["NestJS 10 REST API (Modular Layered Architecture)"]
        Guards["Global Pipes, Throttler,\nJWT AuthGuard, ExceptionFilter"]
        Ctrl["Controllers + DTOs + Swagger\n(/api/v1/*, /docs)"]
        Svc["Domain Services\n(Business Logic & Cron Jobs)"]
        Dal["Data Access / PrismaService\n(SQLite Adapter + JSON/Search Helpers)"]
        Ext["External Integrations\n(OpenFoodFacts, Gemini API)"]

        Guards --> Ctrl
        Ctrl --> Svc
        Svc --> Dal
        Svc --> Ext
    end

    subgraph DB["Backend Database"]
        SQLite[("SQLite Database File\n(WAL Mode, FK=ON, busy_timeout=5000)")]
    end

    Remote <-->|"HTTPS REST / JSON\nBearer JWT"| Guards
    Dal <-->|"Prisma Client (SQLite)"| SQLite
```

### 2.2. Lý do lựa chọn công nghệ & kiến trúc (Minimal Dependencies)

1. **Backend — Giữ NestJS 10 + TypeScript + Prisma 5.10.2:**
   - NestJS đã có cấu trúc module, DI, `ValidationPipe`, `ThrottlerGuard`, `ScheduleModule`, `@nestjs/swagger` sẵn sàng.
   - Prisma 5.10.2 hỗ trợ sẵn SQLite (`provider = "sqlite"`), không cần cài thêm ORM hay query builder khác.
   - Tách rõ 3 tầng: **Controller (HTTP/Validation/Swagger) → Service (Business Logic) → Repository/PrismaService (Data Access & SQLite-specific handling)**.
2. **Database Backend — SQLite (WAL Mode):**
   - Đơn giản hóa triển khai (single-file DB, không cần vận hành PostgreSQL server riêng), chi phí thấp, backup dễ dàng bằng `.backup` / `VACUUM INTO`.
   - Cấu hình PRAGMA bắt buộc khi mở kết nối (`PrismaService.onModuleInit`):
     - `PRAGMA foreign_keys = ON;` (đảm bảo toàn vẹn khóa ngoại — SQLite tắt mặc định)
     - `PRAGMA journal_mode = WAL;` (cho phép nhiều reader đọc song song khi có writer)
     - `PRAGMA synchronous = NORMAL;` (cân bằng an toàn & hiệu năng trong WAL)
     - `PRAGMA busy_timeout = 5000;` (chờ tối đa 5s khi lock thay vì lỗi `SQLITE_BUSY` ngay lập tức)
     - `PRAGMA cache_size = -16000;` (~16MB page cache)
3. **Frontend — Flutter 3.22.0 (stable) + Riverpod + GoRouter + Feature-first Architecture:**
   - Giữ nguyên Flutter `3.22.0` / Dart `3.4.0`, `flutter_riverpod`, `go_router`, `http`, `sqflite` đã được kiểm chứng với 92 test files.
   - Tổ chức lại theo **Feature-first** (`features/<domain>/{data,domain,presentation}`) kết hợp tách lớp `Repository` khỏi `Notifier` để kiểm thử độc lập và dễ bảo trì.
   - **Dependency mới duy nhất thực sự cần thiết:**
     - Mobile: `flutter_secure_storage` (bắt buộc theo yêu cầu "lưu trữ thông tin xác thực an toàn", cắm thẳng vào interface `TokenStorage` đã thiết kế sẵn).
     - Migration tool (dev-only / script riêng): `pg` (chỉ cài ở `devDependencies` hoặc chạy qua script tách biệt nếu nguồn dữ liệu thực tế nằm trên PostgreSQL; không dính vào production runtime).

---

## 3. Danh sách chức năng

Toàn bộ chức năng hiện có được bảo toàn 100% và bổ sung các phần còn khuyết (đánh dấu `[Bổ sung]`):

| # | Nhóm chức năng | Chi tiết nghiệp vụ | Backend | Mobile |
|---|---|---|---|---|
| 1 | **Xác thực & Tài khoản** | Đăng ký, đăng nhập, refresh token xoay vòng (Argon2 + JWT), đăng xuất, lấy hồ sơ `GET /auth/me` đầy đủ `[Chuẩn hóa]`, Auth gate mềm (dùng offline không cần đăng nhập), lưu token mã hóa `[Bổ sung]` | `auth` | `features/auth`, `features/profile` |
| 2 | **Quản lý Mặt hàng & Cửa hàng** | CRUD mặt hàng (soft-delete), thêm hàng loạt (tối đa 50), chống trùng lặp (`409 ITEM_DUPLICATE` + `?force=true`), lọc/tìm kiếm tiếng Việt không phân biệt hoa thường `[Nâng cấp cho SQLite]`, phân trang, tự động chuẩn hóa & gom nhóm `Merchant` | `items`, `merchants` | `features/items`, `features/home` |
| 3 | **Danh mục & Tự động phân loại** | 6 danh mục mặc định + danh mục tùy chỉnh (1 cấp cha–con), gợi ý phân loại bằng từ điển từ khóa + học từ `CategoryCorrection` | `categories` | `features/categories` |
| 4 | **Quét mã vạch & Đóng góp** | Quét camera (`mobile_scanner`), tra cứu OpenFoodFacts + `BarcodeContribution`, cache local `barcode_cache`, đóng góp mã vạch mới | `barcode` | `features/barcode` |
| 5 | **OCR Hóa đơn & AI Vision** | Parse raw text ML Kit (`POST /ocr/parse`), quét ảnh AI Vision Gemini (`POST /ocr/scan-vision` — bảo vệ bằng JWT `[Bổ sung]`), review/chỉnh sửa hàng loạt, gán cửa hàng, phát hiện trùng lặp hóa đơn & tự động khớp danh sách mua | `ocr` | `features/ocr` |
| 6 | **AR Price Sticker** | Chụp ảnh kèm nhãn giá kéo thả trực tiếp trên camera, lưu đính kèm `sticker_data` | `items` | `features/ar_sticker` |
| 7 | **Ngân sách & Cảnh báo** | Ngân sách theo ngày/tuần/tháng/tùy chỉnh, hạn mức tổng & theo danh mục, tự động rollover (`@Cron`), 4 loại cảnh báo chống trùng theo chu kỳ, thanh tiến độ & nhận xét nhanh | `budgets` | `features/budgets` |
| 8 | **Lịch sử giá & Danh sách mua sắm** | Tự ghi `PriceHistory`, thống kê min/max/avg/% biến động, danh sách món mua thường xuyên, thẻ Deal hời, Danh sách mua sắm + biểu đồ sparkline + Price Watch + deep-link | `items` (`price-history`) | `features/price_history`, `features/shopping_list` |
| 9 | **Chi tiêu định kỳ** | CRUD khoản chi lặp hằng tháng (`due_day` 1..28), phát hiện & gợi ý tự động từ lịch sử 90 ngày, nhắc nhở trước hạn (cron server + local notification) | `recurring` | `features/recurring` |
| 10 | **Tổng kết, Insights, AI & Export** | Tổng kết theo ngày/tuần/tháng/năm, breakdown danh mục & cửa hàng, rule-based insights, trợ lý AI Gemini dự báo & mẹo tiết kiệm, xuất CSV/JSON (tối đa 366 ngày) | `summary` | `features/summary`, `features/export` |
| 11 | **Trung tâm Thông báo** | Hộp thông báo phân trang, đánh dấu đã đọc, bật/tắt tùy chọn thông báo qua `GET/PATCH /notifications/preferences` `[Bổ sung]`, deep-link | `notifications` | `features/notifications` |
| 12 | **Đồng bộ 2 chiều & Cập nhật App** | Push/Pull/Status với LWW (`SyncRecord`), hàng đợi offline `sync_queue`, cấu hình giao diện Sáng/Tối/Hệ thống, kiểm tra cập nhật GitHub Releases, Healthcheck endpoint `GET /health` `[Bổ sung]` | `sync`, `health` | `features/sync`, `features/profile` |

---

## 4. Cấu trúc thư mục đề xuất

### 4.1. Backend (`backend/`)

Giữ nguyên bố cục NestJS module, bổ sung lớp helper SQLite & script migration rõ ràng:

```text
backend/
├── prisma/
│   ├── schema.prisma                    # SQLite schema (15 models, chuẩn hóa)
│   ├── migrations/                      # Chuỗi migration SQLite sạch
│   └── migrations_pg_archive/           # Lưu trữ migration PG cũ (không xóa sớm)
├── scripts/
│   ├── backfill-merchants.ts            # Script hiện có
│   ├── migrate-pg-to-sqlite.ts          # [Mới] ETL chuyển dữ liệu PG -> SQLite
│   ├── verify-migration.ts              # [Mới] Đối chiếu count, checksum, FK, integrity
│   └── backup-sqlite.ts                 # [Mới] Online backup bằng VACUUM INTO
├── data/                                # [Mới, gitignored] Chứa shopsnap.db & backups
├── src/
│   ├── main.ts                          # Bootstrap, prefix /api/v1, Swagger /docs
│   ├── app.module.ts
│   ├── health/                          # [Mới] GET /api/v1/health (DB ping + WAL status)
│   ├── prisma/
│   │   ├── prisma.module.ts
│   │   └── prisma.service.ts            # Bật PRAGMA WAL/FK/busy_timeout + seed
│   ├── common/
│   │   ├── dto/pagination.dto.ts
│   │   ├── errors/api-error.ts
│   │   ├── filters/http-exception.filter.ts  # Chuẩn hóa error response thống nhất
│   │   ├── interceptors/                     # (nếu cần logging/request-id)
│   │   ├── utils/
│   │   │   ├── normalize.util.ts             # Chuẩn hóa tiếng Việt (lowercase/search)
│   │   │   ├── json-column.util.ts           # [Mới] Serialize/deserialize JSON cho SQLite
│   │   │   └── tz-date.util.ts
│   │   └── pagination.util.ts
│   ├── auth/                            # Controllers, Services, Guards, Strategies, DTOs
│   ├── barcode/
│   ├── budgets/
│   ├── categories/
│   ├── items/
│   ├── merchants/
│   ├── notifications/                   # Bổ sung preferences endpoints
│   ├── ocr/
│   ├── recurring/
│   ├── summary/
│   └── sync/
└── test/
    ├── app.e2e-spec.ts                  # E2E chạy trên SQLite test DB cô lập
    ├── migration.e2e-spec.ts            # [Mới] Test chuyển đổi & toàn vẹn dữ liệu
    └── jest-e2e.json
```

### 4.2. Flutter Application (`mobile/lib/`) — Feature-first Architecture

Tổ chức lại theo **Feature-first** với 3 tầng rõ ràng trong từng feature (`data/`, `domain/`, `presentation/`), tái sử dụng tối đa code & widget hiện có:

```text
mobile/lib/
├── main.dart
├── app.dart
├── core/
│   ├── constants/app_constants.dart
│   ├── database/                        # DatabaseHelper, schemas, migrations (v1..v7+)
│   ├── network/                         # ApiConfig, ApiClient, ApiException, SecureTokenStorage
│   ├── router/app_router.dart
│   ├── theme/                           # AppColors, AppDimens, AppShadows, AppTypography, SnapColors
│   └── utils/                           # Currency, Date, RelativeTime, API error mapping
├── shared/
│   └── widgets/                         # Bộ Design System (app_button, app_card, states, skeleton, ...)
└── features/
    ├── auth/
    │   ├── data/                        # auth_api_service.dart, auth_repository.dart, user_model.dart
    │   └── presentation/                # auth_provider.dart, login_screen.dart, register_screen.dart
    ├── home/
    │   └── presentation/                # main_shell.dart, home_screen.dart, widgets/
    ├── items/
    │   ├── data/                        # item_dao.dart, item_api_service.dart, item_repository.dart, item_model.dart
    │   ├── domain/                      # deal_badge.dart, merchant_insights.dart
    │   └── presentation/                # items_provider.dart, add_item_screen.dart, history_screen.dart, widgets/
    ├── categories/
    │   ├── data/                        # category_dao.dart, category_api_service.dart, category_repository.dart, category_model.dart
    │   ├── domain/                      # category_classifier.dart
    │   └── presentation/                # categories_provider.dart
    ├── budgets/
    │   ├── data/                        # budget_dao.dart, budget_api_service.dart, budget_repository.dart, budget_model.dart
    │   ├── domain/                      # budget_alert.dart, budget_insights.dart, budget_alert_service.dart
    │   └── presentation/                # budget_provider.dart, all_budgets_provider.dart, budget_settings_screen.dart
    ├── barcode/
    │   ├── data/                        # barcode_cache_dao.dart, barcode_service.dart, barcode_contribute_service.dart
    │   └── presentation/                # barcode_provider.dart, scan_screen.dart, widgets/
    ├── ocr/
    │   ├── data/                        # ocr_service.dart
    │   ├── domain/                      # receipt_auto_match.dart, receipt_duplicate.dart
    │   └── presentation/                # ocr_confirm_provider.dart, ocr_screen.dart, widgets/
    ├── ar_sticker/
    │   └── presentation/                # ar_sticker_screen.dart, widgets/price_sticker_widget.dart
    ├── price_history/
    │   ├── data/                        # price_history_dao.dart, price_history_api_service.dart, price_history_model.dart
    │   └── presentation/                # price_history_provider.dart, price_history_screen.dart
    ├── shopping_list/
    │   ├── data/                        # shopping_list_dao.dart, shopping_list_item_model.dart
    │   ├── domain/                      # price_watch.dart, price_watch_service.dart
    │   └── presentation/                # shopping_list_provider.dart, shopping_list_screen.dart, widgets/
    ├── recurring/
    │   ├── data/                        # recurring_expense_dao.dart, recurring_expense_service.dart, recurring_expense_model.dart
    │   ├── domain/                      # recurring_schedule.dart, recurring_suggest.dart
    │   └── presentation/                # recurring_expense_provider.dart, recurring_screen.dart, widgets/
    ├── summary/
    │   ├── data/                        # summary_api_service.dart, export_api_service.dart, export_service.dart, models/
    │   ├── domain/                      # spending_dashboard.dart
    │   └── presentation/                # summary_provider.dart, export_provider.dart, summary_screen.dart, export_screen.dart, widgets/
    ├── notifications/
    │   ├── data/                        # notification_api_service.dart, notification_service.dart
    │   └── presentation/                # notification_provider.dart, notification_preferences_provider.dart, notification_feed_screen.dart
    ├── sync/
    │   ├── data/                        # sync_queue_dao.dart, sync_api_service.dart, sync_engine.dart, sync_models.dart
    │   └── presentation/                # sync_provider.dart
    └── profile/
        ├── data/                        # update_service.dart, app_update_model.dart
        └── presentation/                # profile_provider.dart, theme_provider.dart, update_provider.dart, profile_screen.dart
```

---

## 5. Database Schema mới (SQLite)

### 5.1. Bảng ánh xạ chuyển đổi PostgreSQL → SQLite

| Khía cạnh | PostgreSQL hiện tại | SQLite mục tiêu (Prisma 5.10.2) | Xử lý chi tiết |
|---|---|---|---|
| **Datasource** | `provider = "postgresql"` | `provider = "sqlite"` | `DATABASE_URL="file:../data/shopsnap.db"` |
| **UUID (`@db.Uuid`)** | `String @id @default(uuid()) @db.Uuid` | `String @id @default(uuid())` | Lưu dạng `TEXT` 36 ký tự (UUIDv4 sinh ở Prisma Client). |
| **VarChar / Text** | `@db.VarChar(n)`, `@db.Text` | `String` (bỏ `@db.*`) | Validation độ dài giữ nguyên ở tầng DTO (`@MaxLength`). |
| **Timestamptz** | `DateTime @db.Timestamptz` | `DateTime` | Prisma SQLite lưu ISO-8601 UTC string / epoch thống nhất qua Prisma Client. |
| **Json (`JSONB`)** | `sticker_data Json?`, `payload Json?` | `sticker_data String?`, `payload String?` | Dùng `json-column.util.ts` (`stringifyJsonColumn` / `parseJsonColumn`) tại Service/Mapper → API JSON contract **không đổi**. |
| **Case-insensitive Search (`mode: 'insensitive'`)** | `contains` / `equals` với `mode: 'insensitive'` (5 chỗ) | Thêm cột chuẩn hóa lowercase UTF-8: `Category.name_normalized`, `Item.search_text` (hoặc `name_normalized`, `store_name_normalized`, `note_normalized`) + chuẩn hóa `PriceHistory.item_name` (đã lowercase) | Xử lý chính xác cả **tiếng Việt Unicode** (`Đ`/`đ`, `Ă`/`ă`) vốn không được SQLite `LIKE` mặc định hỗ trợ; vẫn tận dụng được index! |
| **Transaction Isolation** | `$transaction(run, { isolationLevel: Serializable })` | `$transaction(run)` | SQLite mặc định thực thi giao dịch ghi tuần tự (Serializable). Bỏ option `isolationLevel`, vẫn giữ retry khi gặp `P2034` / `SQLITE_BUSY`. |
| **Foreign Keys** | Mặc định bật ở PG | `PRAGMA foreign_keys = ON` lúc boot | Thực thi `await this.$executeRawUnsafe('PRAGMA foreign_keys = ON;')` ngay sau `$connect()` trong `PrismaService`. |
| **Indexes** | 25 indexes + 4 unique constraints | Giữ đủ toàn bộ 25 indexes + 4 unique + bổ sung index trên `categories(user_id, name_normalized)` & `items(user_id, is_deleted, name_normalized)` | Giữ nguyên hiệu năng lọc theo `user_id`, `purchase_date`, `category_id`, `merchant_id`, `barcode`. |

### 5.2. Tóm tắt 15 bảng trong Schema SQLite mới (`backend/prisma/schema.prisma`)

```prisma
datasource db {
  provider = "sqlite"
  url      = env("DATABASE_URL")
}

// 1. users              (PK: id TEXT UUID, UNIQUE: email)
// 2. categories         (PK: id TEXT slug/UUID, FK: user_id->users CASCADE, parent_id->categories SET NULL, + name_normalized)
// 3. items              (PK: id TEXT UUID, FK: user_id->users CASCADE, category_id->categories RESTRICT, merchant_id->merchants SET NULL,
//                        sticker_data String?, + name_normalized, store_name_normalized, note_normalized)
// 4. price_history      (PK: id TEXT UUID, FK: user_id->users CASCADE; item_name đã lưu lowercase-trim)
// 5. budgets            (PK: id TEXT UUID, FK: user_id->users CASCADE)
// 6. category_budgets   (PK: id TEXT UUID, UNIQUE: (budget_id, category_id), FK: budget_id CASCADE, category_id RESTRICT)
// 7. budget_alerts      (PK: id TEXT UUID, FK: budget_id->budgets CASCADE)
// 8. barcode_contributions (PK: id TEXT UUID, FK: user_id->users SET NULL)
// 9. category_corrections  (PK: id TEXT UUID, UNIQUE: (user_id, item_name_normalized, corrected_category_id), FK: user_id CASCADE, corrected_category_id RESTRICT)
// 10. sync_log          (PK: id TEXT UUID)
// 11. sync_records      (PK: id TEXT UUID, UNIQUE: (user_id, entity, local_id), FK: user_id CASCADE)
// 12. notification_preferences (PK: user_id TEXT UUID, FK: user_id->users CASCADE)
// 13. notification_outbox      (PK: id TEXT UUID, FK: user_id->users CASCADE, payload String?)
// 14. merchants         (PK: id TEXT UUID, UNIQUE: (user_id, normalized_name), FK: user_id CASCADE)
// 15. recurring_expenses (PK: id TEXT UUID, FK: user_id->users CASCADE)
```

> **Ghi chú:** Mobile `sqflite` (`shopsnap.db`, v7, 11 bảng) tiếp tục đóng vai trò local cache/offline DB trên thiết bị, hoàn toàn tương thích với mô hình dữ liệu trên.

---

## 6. Danh sách REST API Endpoints

**Base URL:** `/api/v1` — **Swagger UI:** `/docs` — **Format:** `application/json; charset=utf-8`

### 6.1. Chuẩn hóa Envelope & Error Contract

- **Success response:**
  ```json
  { "success": true, "data": { ... } }
  ```
- **Error response thống nhất (áp dụng toàn cục qua `GlobalExceptionFilter`, vẫn giữ trường tương thích ngược cho mobile cũ):**
  ```json
  {
    "success": false,
    "error": {
      "code": "ITEM_DUPLICATE",
      "message": "Mô tả lỗi dễ hiểu",
      "field": "optional_field",
      "timestamp": "2026-12-17T00:00:00.000Z"
    }
  }
  ```
- **HTTP Status Codes chuẩn:** `200 OK`, `201 Created`, `204 No Content`, `400 Bad Request` (validation), `401 Unauthorized`, `403 Forbidden`, `404 Not Found`, `409 Conflict`, `429 Too Many Requests`, `500 Internal Server Error`.

### 6.2. Danh mục Endpoints (47 endpoints)

| Nhóm | Method | Endpoint | Auth | Ghi chú / Chuẩn hóa |
|---|---|---|---|---|
| **Health** | `GET` | `/health` | Public | `[Mới]` Kiểm tra DB SQLite (`SELECT 1`), WAL mode, uptime |
| **Auth** | `POST` | `/auth/register` | Public | Tạo tài khoản + trả `{ user, tokens }` (201) |
| | `POST` | `/auth/login` | Public | Đăng nhập + trả `{ user, tokens }` (200) |
| | `POST` | `/auth/refresh` | Public | `[Sửa bug 500]` Xoay vòng refresh token an toàn (401 nếu malformed) |
| | `POST` | `/auth/logout` | JWT | Thu hồi `refresh_hash` (200) |
| | `GET` | `/auth/me` | JWT | `[Chuẩn hóa]` Trả đủ `UserResponseDto` (`id`, `userId` compat, `email`, `name`, `createdAt`) |
| **Categories** | `GET` | `/categories` | JWT | Danh sách danh mục default + custom (lọc `include_deleted`) |
| | `GET` | `/categories/suggest` | JWT | Tự động gợi ý phân loại theo `?name=` |
| | `GET` | `/categories/:id` | JWT | Chi tiết danh mục |
| | `POST` | `/categories` | JWT | Tạo danh mục tùy chỉnh (check trùng tên không phân biệt hoa thường tiếng Việt) |
| | `PUT` / `PATCH` | `/categories/:id` | JWT | Cập nhật danh mục |
| | `DELETE` | `/categories/:id` | JWT | Soft-delete + reassign items về `cat_other` + thăng cấp category con |
| **Items** | `GET` | `/items` | JWT | Phân trang, lọc `date_from`/`date_to`, `category_id`, `source`, `price_min`/`price_max`, `store_name`, `search` (Unicode normalized), `sort`, `order` |
| | `POST` | `/items` | JWT | Tạo item, auto-classify, ghi `PriceHistory`, resolve `Merchant`, kiểm tra budget alert, check trùng (`?force=true`) |
| | `POST` | `/items/bulk` | JWT | Tạo tối đa 50 items (sau OCR confirm), xử lý partial failure |
| | `GET` | `/items/price-history` | JWT | Lịch sử biến động giá theo `name`/`barcode` & `days` |
| | `GET` | `/items/price-history/frequent` | JWT | Các mặt hàng mua nhiều lần nhất |
| | `GET` | `/items/:id` | JWT | Chi tiết 1 item (kèm `category`, `merchant`, `sticker_data` parsed JSON) |
| | `PUT` / `PATCH` | `/items/:id` | JWT | Cập nhật toàn phần / một phần (học `CategoryCorrection` khi đổi category) |
| | `DELETE` | `/items/:id` | JWT | Soft-delete item (204) |
| **Budgets** | `GET` | `/budgets` | JWT | Danh sách ngân sách (phân trang, lọc `status`/`period_type`/`include_deleted`) |
| | `GET` | `/budgets/current` | JWT | Ngân sách hiện hành kèm số đã chi, tiến độ & category breakdown |
| | `GET` | `/budgets/:id` | JWT | Chi tiết 1 ngân sách |
| | `GET` | `/budgets/:id/alerts` | JWT | Lịch sử cảnh báo của ngân sách |
| | `POST` | `/budgets` | JWT | Tạo ngân sách + `category_budgets` |
| | `PUT` / `PATCH` | `/budgets/:id` | JWT | Cập nhật ngân sách |
| | `DELETE` | `/budgets/:id` | JWT | Soft-delete ngân sách (204) |
| **Summary** | `GET` | `/summary` | JWT | Tổng kết theo `period` (`day|week|month|year|custom`), `date`, `group_by` |
| | `GET` | `/summary/insights` | JWT | Rule-based insights (`budget_warning`, `category_spike`, `best_day`) |
| | `GET` | `/summary/merchants` | JWT | Top cửa hàng + so sánh giá trung bình giữa các cửa hàng |
| | `GET` | `/summary/ai-assistant` | JWT | Trợ lý AI Gemini phân tích & dự báo chi tiêu |
| | `GET` | `/summary/export` | JWT | Xuất dữ liệu CSV hoặc JSON (tối đa 366 ngày) |
| **Recurring** | `GET` | `/recurring/suggestions` | JWT | Phát hiện gợi ý khoản định kỳ từ items 90 ngày |
| | `GET` | `/recurring` | JWT | Danh sách khoản định kỳ (phân trang, lọc `active`) |
| | `GET` | `/recurring/:id` | JWT | Chi tiết 1 khoản định kỳ |
| | `POST` | `/recurring` | JWT | Tạo khoản định kỳ (`due_day` 1..28, `amount > 0`) |
| | `PUT` / `PATCH` | `/recurring/:id` | JWT | Cập nhật toàn phần / một phần |
| | `DELETE` | `/recurring/:id` | JWT | Xóa khoản định kỳ |
| **Barcode** | `GET` | `/barcode/lookup` | Public (Throttle 60/m) | Tra cứu theo `?code=` (Contribution DB → OpenFoodFacts) |
| | `POST` | `/barcode/contribute` | JWT | Đóng góp thông tin mã vạch |
| **OCR** | `POST` | `/ocr/parse` | Public/JWT (xem chú thích) | Parse raw text ML Kit → danh sách items |
| | `POST` | `/ocr/scan-vision` | **JWT** `[Bổ sung]` (Throttle 15/m) | AI Vision Gemini 1.5 Flash — bắt buộc đăng nhập để chống lạm dụng API key trả phí |
| **Notifications** | `GET` | `/notifications` | JWT | Danh sách thông báo outbox (mới nhất trước, phân trang, `payload` parsed JSON) |
| | `PATCH` | `/notifications/:id/read` | JWT | Đánh dấu đã đọc (idempotent) |
| | `GET` | `/notifications/preferences` | JWT | `[Mới]` Đọc cấu hình bật/tắt thông báo của user |
| | `PATCH` | `/notifications/preferences` | JWT | `[Mới]` Cập nhật `budget_alerts`, `price_alerts`, `recurring_alerts` |
| **Sync** | `POST` | `/sync/push` | JWT (Throttle 30/m) | Đẩy thay đổi local (LWW) lên `sync_records` |
| | `GET` | `/sync/pull` | JWT (Throttle 30/m) | Kéo thay đổi từ `?since=` |
| | `GET` | `/sync/status` | JWT | Thống kê `recordCount` và `lastUpdated` |

> **Lưu ý về `POST /ocr/parse`:** Giữ cho phép dùng ở chế độ auth mềm (không tốn API key ngoài, chỉ xử lý regex trên CPU kèm `@Throttle` 30/m) để không phá vỡ trải nghiệm offline/guest hiện có; riêng `POST /ocr/scan-vision` (gọi Gemini API) bắt buộc `JwtAuthGuard` và giới hạn kích thước ảnh Base64 đầu vào.

---

## 7. Danh sách màn hình Flutter

Giữ nguyên 100% 16 tuyến đường (routes) và bottom sheets hiện có trong `app_router.dart`, đảm bảo mọi màn hình xử lý đầy đủ 5 trạng thái (**Loading / Skeleton, Empty, Error + Retry, Timeout, Offline Banner**):

| # | Route | Màn hình | Chức năng chính | Xử lý trạng thái & Offline |
|---|---|---|---|---|
| 1 | `/login` | `LoginScreen` | Đăng nhập email/mật khẩu | Validation form, loading nút, lỗi 401/network rõ ràng |
| 2 | `/register` | `RegisterScreen` | Đăng ký tài khoản mới | Validation, lỗi 409 trùng email |
| 3 | `/` (Tab 0) | `HomeScreen` (trong `MainShell`) | Chọn ngày, `BudgetProgressCard`, `DealBadgeCard`, lọc `CategoryChipsRow`, danh sách `ItemCard`, `ItemDetailSheet`, lối vào Shopping List / Notifications / Profile | Đọc SQLite trước → merge API; banner mời đăng nhập khi chưa login |
| 4 | `/summary` (Tab 1) | `SummaryScreen` | Biểu đồ tròn theo danh mục, kỳ ngày/tuần/tháng/năm, `MerchantBreakdownCard`, `HeuristicInsightCard`, `AiAssistantCard` | Fallback tính toán local khi offline; ẩn/thông báo trạng thái offline cho AI Assistant |
| 5 | `/history` (Tab 2) | `HistoryScreen` | Lịch sử chi tiêu đa ngày, tìm kiếm, lọc danh mục, lối vào `PriceHistoryScreen` | Search/filter local + remote, empty state có CTA |
| 6 | *(push)* | `PriceHistoryScreen` | Biểu đồ & danh sách lịch sử biến động giá từng sản phẩm | Empty state khi sản phẩm mới mua 1 lần |
| 7 | `/add` (FAB) | `AddItemScreen` | Nhập món mới/sửa món, gợi ý cửa hàng, gợi ý phân loại, `PriceComparisonHint`, chọn ảnh, mở nhanh `/scan`, `/ocr`, `/ar` | Lưu local ngay nếu offline; dialog xử lý `409 ITEM_DUPLICATE` |
| 8 | `/scan` | `ScanScreen` | Camera quét mã vạch, `ScanOverlay`, tra cứu & `BarcodeContributeSheet` | Cache SQLite offline; kiểm tra quyền camera + fallback |
| 9 | `/ocr` | `OcrScreen` | Chọn/chụp hóa đơn, ML Kit / AI Vision, `OcrResultList` + `OcrReviewConfirm` (chọn cửa hàng hàng loạt, cảnh báo trùng, auto-match) | Fallback sang ML Kit local nếu mất mạng hoặc chưa đăng nhập |
| 10 | `/ar` | `ArStickerScreen` | Camera gắn `PriceStickerWidget` kéo thả & chụp ảnh | Placeholder an toàn khi simulator / thiếu quyền camera |
| 11 | `/budget` | `BudgetSettingsScreen` | Tạo/sửa/xóa ngân sách tổng & theo danh mục, ngưỡng cảnh báo, lặp kỳ | Đồng bộ với `/budgets`, fallback local |
| 12 | `/shopping-list` | `ShoppingListScreen` | Danh sách cần mua, `PriceIntelBlock`, `PriceSparkline`, bật Price Watch, highlight `?item=<id>` | Hoạt động 100% offline + sync queue |
| 13 | `/recurring` | `RecurringScreen` | Danh sách khoản định kỳ, `RecurringSuggestionCard`, `RecurringExpenseEditSheet` | Đọc local + sync API, re-arm local notification |
| 14 | `/notifications` | `NotificationFeedScreen` | Danh sách thông báo, đánh dấu đã đọc, deep-link tới `/budget`, `/shopping-list`, `/recurring` | Skeleton loading, empty state, retry khi lỗi mạng |
| 15 | `/profile` | `ProfileScreen` | Thông tin tài khoản, trạng thái đồng bộ & nút sync thủ công, `ThemeModeSection`, cài đặt thông báo `[Đồng bộ API]`, kiểm tra cập nhật, đăng xuất (cảnh báo pending sync) | Hoạt động ở cả chế độ Guest & Authenticated |
| 16 | `/export` | `ExportScreen` | Chọn khoảng ngày, định dạng CSV/JSON, chia sẻ qua `share_plus` | Ưu tiên API `/summary/export`, fallback xuất CSV từ SQLite local |

---

## 8. Kế hoạch Migration dữ liệu (PostgreSQL → SQLite)

### 8.1. Chiến lược & Nguyên tắc an toàn

- **KHÔNG XÓA** database PostgreSQL cũ và không ghi đè dữ liệu gốc trong suốt quá trình chuyển đổi.
- **Idempotent:** Script migration hỗ trợ chạy lại an toàn trên file SQLite đích mới (`--target ./data/shopsnap.db`) hoặc `--dry-run` để kiểm tra trước mà không ghi dữ liệu.
- **Đảm bảo toàn vẹn tham chiếu (FK):** Insert theo đúng thứ tự topo phụ thuộc khóa ngoại.

### 8.2. Quy trình 5 bước

1. **Bước 1 — Backup & Freeze (Trước Migration):**
   - Bật chế độ bảo trì / tạm dừng ghi vào PostgreSQL (nếu đang chạy live).
   - Tạo bản backup PostgreSQL bằng `pg_dump -Fc -f backup_pg_YYYYMMDD.dump "$PG_DATABASE_URL"` và lưu checksum SHA-256.
   - Chụp ảnh thống kê (baseline snapshot): số lượng bản ghi của từng bảng (15 bảng) + tổng đối chiếu tài chính (`SUM(total_price)` trên `items`, `SUM(total_amount)` trên `budgets`, `SUM(amount)` trên `recurring_expenses`).

2. **Bước 2 — Khởi tạo Schema SQLite đích:**
   - Chạy `prisma migrate deploy` trên file SQLite đích mới (`data/shopsnap.db`).
   - Kích hoạt `PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;`.

3. **Bước 3 — Chạy Migration Script (`backend/scripts/migrate-pg-to-sqlite.ts`):**
   - Đọc dữ liệu từng bảng từ PostgreSQL theo batch (500 rows/batch) và ghi vào SQLite trong transaction theo thứ tự topo:
     1. `users`
     2. `categories` (chèn parent trước — `parent_id IS NULL`, sau đó chèn children; tính `name_normalized`)
     3. `merchants`
     4. `items` (chuyển `sticker_data` JSONB → `JSON.stringify`, tính `name_normalized`, `store_name_normalized`, `note_normalized`)
     5. `price_history`
     6. `budgets`
     7. `category_budgets`
     8. `budget_alerts`
     9. `barcode_contributions`
     10. `category_corrections`
     11. `sync_log`
     12. `sync_records`
     13. `notification_preferences`
     14. `notification_outbox` (chuyển `payload` JSONB → `JSON.stringify`)
     15. `recurring_expenses`
   - *Trường hợp môi trường chưa có dữ liệu PostgreSQL live (chỉ khởi tạo mới):* script phát hiện DB nguồn rỗng hoặc chạy ở chế độ `--init-only`, khởi tạo SQLite sạch + seed 6 danh mục mặc định.

4. **Bước 4 — Xác minh dữ liệu (`backend/scripts/verify-migration.ts`):**
   - So sánh `COUNT(*)` cả 15 bảng giữa PostgreSQL và SQLite (sai lệch phải = `0`).
   - So sánh tổng đối chiếu: `SUM(items.total_price)`, `SUM(budgets.total_amount)`, `SUM(recurring_expenses.amount)`.
   - Kiểm tra lấy mẫu ngẫu nhiên (sample check) các trường đã chuyển đổi (`sticker_data`, `payload`, `DateTime` UTC ISO, `name_normalized` có dấu tiếng Việt).
   - Chạy `PRAGMA integrity_check;` (phải trả `ok`) và `PRAGMA foreign_key_check;` (phải trả 0 dòng).

5. **Bước 5 — Cutover, Backup định kỳ & Rollback Plan:**
   - **Cutover:** Đổi `DATABASE_URL` sang `file:../data/shopsnap.db`, khởi động backend, chạy smoke test + E2E suite.
   - **Backup định kỳ SQLite:** Tạo script `backend/scripts/backup-sqlite.ts` dùng `VACUUM INTO '<backup_path>'` (an toàn khi WAL đang mở, không khóa reader), giữ tối thiểu 7 bản gần nhất.
   - **Rollback Plan (khi có sự cố trong giai đoạn giám sát):**
     1. Dừng backend service.
     2. Đổi lại `DATABASE_URL` về PostgreSQL cũ (chưa từng bị xóa hay sửa).
     3. Checkout tag Git trước cutover (`pre-sqlite-migration`) và khởi động lại backend (RTO < 5 phút, RPO = 0 cho dữ liệu trước cutover).

### 8.3. Đánh giá giới hạn Concurrency & Khả năng mở rộng của SQLite

| Tiêu chí | Đánh giá thực tế với SQLite (WAL) | Biện pháp giảm thiểu |
|---|---|---|
| **Single-writer lock** | SQLite chỉ cho 1 kết nối ghi tại một thời điểm (nhiều reader đọc đồng thời trong WAL). | Bật `WAL` + `busy_timeout = 5000`, giữ transaction ngắn gọn, tránh gọi external API (Gemini/OpenFoodFacts) bên trong `$transaction`. |
| **Cron jobs vs API writes** | Backend có cron `BudgetRollover` & `RecurringReminder` chạy định kỳ. | Xử lý theo batch nhỏ, bọc retry khi gặp `SQLITE_BUSY` / `P2034`. |
| **Horizontal Scaling (Multi-instance)** | File SQLite gắn với local disk → **không hỗ trợ chạy nhiều container/replica ghi chung 1 file** (ví dụ không scale ngang trên stateless ephemeral disk như Render free tier mà không có persistent volume). | Triển khai single-instance với Persistent Disk/Volume; backup định kỳ bằng `VACUUM INTO` / Litestream. |
| **Ngưỡng nâng cấp tương lai** | Phù hợp rất tốt cho ứng dụng cá nhân / nhóm nhỏ / MVP / đến ~vài chục nghìn người dùng hoạt động và <50–100 write TPS. | Nhờ giữ Prisma ORM & không hardcode SQL đặc thù ngoài `PrismaService`, nếu tải ghi vượt ngưỡng trong tương lai có thể chuyển ngược lại PostgreSQL hoặc Turso/libSQL với chi phí tối thiểu. |

---

## 9. Roadmap theo từng giai đoạn (Phase 1 – Phase 7)

| Phase | Tên giai đoạn | Mục tiêu chính | Trạng thái |
|---|---|---|---|
| **Phase 1** | **Repository Audit** | Kiểm toán toàn bộ `backend/`, `mobile/`, `shopsnap/`, DB schema, API, bảo mật, test suite, git status | ✅ Hoàn tất (đã ghi nhận trong Mục 1) |
| **Phase 2** | **Architecture & Planning** | Thiết kế kiến trúc TO-BE, schema SQLite, kế hoạch migration, lập `PLAN.md` và chờ phê duyệt | ✅ Hoàn tất & đã phê duyệt |
| **Phase 3** | **Database Migration (SQLite)** | Chuyển `schema.prisma` sang SQLite, cập nhật `PrismaService` (WAL/FK/busy_timeout), xử lý `Json` & Unicode search & transaction, viết script migration + verify + backup, chạy migration tests | ✅ Hoàn tất (38/38 suites, 346/346 tests pass) |
| **Phase 4** | **Backend & REST API Hardening** | Vá bảo mật (`auth/refresh`, `ocr/scan-vision`, validate size ảnh), chuẩn hóa `GET /auth/me` & `GlobalExceptionFilter`, thêm `GET/PATCH /notifications/preferences` & `GET /health`, hoàn thiện Swagger OpenAPI, pass toàn bộ 37+ specs & E2E trên SQLite | ✅ Hoàn tất (38/38 unit suites 351 tests + 20/20 E2E pass) |
| **Phase 5** | **Flutter Application Refactor & Hardening** | Rà soát uncommitted changes ở `mobile/`, chuyển `TokenStorage` sang `flutter_secure_storage`, xây dựng lớp Feature-first + `Repository`, đồng bộ `NotificationPreferences` với API, chuẩn hóa test & analyzer | ✅ Hoàn tất (`flutter analyze`: 0 issues; `flutter test`: 741/741 pass) |
| **Phase 6** | **Integration, Security & E2E Testing** | Chạy toàn bộ test suite Backend (Unit + Integration + API + Migration + E2E) & Mobile (Unit + Widget + Integration), kiểm tra bảo mật (SQLi, IDOR/phân quyền, validation, token storage), nghiệm thu luồng nghiệp vụ thực tế không mock | ✅ Hoàn tất (Backend 371 tests + Mobile 741 tests = 1.112/1.112 pass) |
| **Phase 7** | **Optimization & Documentation** | Tối ưu query/index SQLite (`EXPLAIN QUERY PLAN`), xuất OpenAPI 3.0 (`shopsnap/openapi-v2.json`), kiểm chứng online backup `VACUUM INTO`, cập nhật scripts & tiến độ `PLAN.md` | ✅ Hoàn tất (10/10 truy vấn nóng dùng Index, backup & verify `ok: true`) |

---

## 10. Checklist công việc theo mức độ ưu tiên (P0, P1, P2)

### 🔴 P0 — Bắt buộc (Core Functionality, Data Integrity & Security)

- [x] **[P0-01] (Phase 3)** Tạo git tag/backup trước chuyển đổi & lưu trữ migration PG cũ vào `backend/prisma/migrations_pg_archive/`.
- [x] **[P0-02] (Phase 3)** Chuyển `backend/prisma/schema.prisma` sang `provider = "sqlite"`, gỡ toàn bộ `@db.*`, đổi `sticker_data` & `payload` sang `String?`, bổ sung cột normalized cho tìm kiếm tiếng Việt (`Category.name_normalized`, `Item.name_normalized`, `Item.store_name_normalized`, `Item.note_normalized`) và tạo chuỗi migration SQLite mới đầy đủ 15 bảng.
- [x] **[P0-03] (Phase 3)** Cấu hình PRAGMA SQLite trong `PrismaService` (`foreign_keys = ON`, `journal_mode = WAL`, `synchronous = NORMAL`, `busy_timeout = 5000`).
- [x] **[P0-04] (Phase 3)** Thay thế 5 chỗ dùng `mode: 'insensitive'` (`categories.service.ts:237`, `items.service.ts:70,75,384,475`) bằng tìm kiếm trên cột normalized UTF-8; viết `json-column.util.ts` cho `sticker_data` và `NotificationOutbox.payload`; bỏ `isolationLevel: Serializable` ở `budget-alert-checker.service.ts:297-298` (giữ nguyên retry `P2034`/busy).
- [x] **[P0-05] (Phase 3)** Xây dựng script `migrate-pg-to-sqlite.ts`, `verify-migration.ts`, `backup-sqlite.ts` và viết bài test kiểm chứng chuyển đổi & toàn vẹn dữ liệu (`PRAGMA integrity_check`, `foreign_key_check`, row count, aggregate sums).
- [x] **[P0-06] (Phase 4)** Vá lỗi bảo mật & crash Backend:
  - Bọc parse token an toàn tại `POST /auth/refresh` (trả `401` thay vì `500`).
  - Gắn `JwtAuthGuard` và giới hạn dung lượng payload cho `POST /ocr/scan-vision`.
  - Chuẩn hóa `GET /auth/me` trả đủ `UserResponseDto`.
- [x] **[P0-07] (Phase 5)** Triển khai `SecureTokenStorage` sử dụng `flutter_secure_storage` (kèm auto-migrate token cũ từ `SharedPreferences` sang secure storage 1 lần rồi xóa bản plaintext).
- [x] **[P0-08] (Phase 6)** Chạy toàn bộ test suite Backend (`npm test`, `npm run test:e2e` trên SQLite thực) và Flutter (`flutter test`, `flutter analyze`), đạt 100% pass không có mock thay thế luồng nghiệm thu.

### 🟠 P1 — Quan trọng (Architecture, API Standardization & UX Consistency)

- [x] **[P1-01] (Phase 4)** Chuẩn hóa `GlobalExceptionFilter` cho format lỗi nhất quán (giữ tương thích ngược `ApiException.fromBody` phía Flutter) và bổ sung `GET /api/v1/health`.
- [x] **[P1-02] (Phase 4)** Bổ sung `GET /api/v1/notifications/preferences` và `PATCH /api/v1/notifications/preferences` khai thác model `NotificationPreference` sẵn có + unit/integration test.
- [x] **[P1-03] (Phase 4)** Rà soát & hoàn thiện OpenAPI/Swagger decorators (`@ApiResponse`, `@ApiQuery`, `@ApiProperty`, export `openapi.json`) trên toàn bộ 11 controllers.
- [x] **[P1-04] (Phase 5)** Rà soát & bảo toàn 8 file uncommitted trong `mobile/` (sync `recurring_expenses` & `shopping_list`) — toàn bộ test sync liên quan đều pass.
- [x] **[P1-05] (Phase 5)** Xây dựng tầng **Feature-first Architecture** (`mobile/lib/features/`) + lớp `Repository` cho các domain chính (`auth`, `items`, `categories`, `budgets`, `notifications`), giữ tương thích 100% với 94 test files.
- [x] **[P1-06] (Phase 5)** Nối `NotificationPreferencesProvider` trên Mobile với API `GET/PATCH /notifications/preferences` (offline-first fallback local) + unit tests.
- [x] **[P1-07] (Phase 5)** Kiểm tra & chuẩn hóa xử lý trạng thái mạng/lỗi/timeout/offline, khắc phục các test phụ thuộc ngày cũ & toàn bộ 14 cảnh báo `flutter analyze` (`0 issues`).
- [x] **[P1-08] (Phase 6)** Bổ sung E2E test cho các luồng nghiệp vụ quan trọng trên Backend SQLite thực (Health → Auth → Categories → Items + Merchant + PriceHistory → Budgets + Alerts → Notifications + Preferences → Recurring → Summary/Export → OCR Security → Sync) và kiểm tra bảo mật (SQLi, IDOR user-isolation, DTO validation).

### 🟡 P2 — Cải tiến & Tối ưu (Optimization, Cleanup & Documentation)

- [x] **[P2-01] (Phase 7)** Phân tích `EXPLAIN QUERY PLAN` (`npm run db:query-plans`) cho 10 truy vấn nóng trên SQLite — 10/10 truy vấn đi qua Index (`SEARCH ... USING INDEX`), không quét toàn bảng.
- [x] **[P2-02] (Phase 7)** Xác nhận `.gitignore` ở `mobile/` đã bỏ qua `*.apk`, `*.log` và `backend/.gitignore` bỏ qua `data/`, `*.db*`, `.env.pg.backup` (giữ nguyên các APK hiện có để người dùng tự quyết định xóa khi cần).
- [x] **[P2-03] (Phase 7)** Cập nhật `.env.example`, xuất OpenAPI 3.0 (`shopsnap/openapi-v2.json` via `npm run docs:openapi`), xác minh `npm run db:backup` + `npm run db:verify`, và cập nhật tiến độ cuối cùng vào `PLAN.md`.

---

## 11. Dependencies giữa các nhiệm vụ

```mermaid
flowchart TD
    P1["Phase 1: Repository Audit\n(Hoàn tất)"] --> P2["Phase 2: PLAN.md & Phê duyệt"]
    P2 --> P001["P0-01: Backup & Archive PG Migrations"]
    P001 --> P002["P0-02: Schema SQLite + Migrations mới"]
    P002 --> P003["P0-03: PrismaService PRAGMA WAL/FK"]
    P002 --> P004["P0-04: Fix insensitive, Json, Transaction"]
    P003 --> P005["P0-05: Scripts Migration + Verify + Backup"]
    P004 --> P005

    P005 --> P006["P0-06: Vá bảo mật Auth/OCR"]
    P005 --> P101["P1-01: Chuẩn hóa Error + /health"]
    P005 --> P102["P1-02: API Notification Preferences"]
    P006 --> P103["P1-03: Hoàn thiện OpenAPI/Swagger"]
    P101 --> P103
    P102 --> P103

    P2 --> P104["P1-04: Xử lý uncommitted changes mobile"]
    P104 --> P007["P0-07: SecureTokenStorage"]
    P007 --> P105["P1-05: Refactor Feature-first + Repository"]
    P102 --> P106["P1-06: Wire Notification Preferences Mobile"]
    P105 --> P106
    P105 --> P107["P1-07: Chuẩn hóa Loading/Empty/Error/Offline"]

    P103 --> P008["P0-08: Full Test Suite Backend & Mobile"]
    P106 --> P008
    P107 --> P008
    P008 --> P108["P1-08: E2E Nghiệp vụ & Security Audit"]
    P108 --> P201["P2-01..03: Tối ưu Query, Dọn rác & Docs"]
```

---

## 12. Rủi ro và phương án xử lý

| # | Rủi ro | Khả năng | Tác động | Phương án phòng ngừa & xử lý |
|---|---|---|---|---|
| R1 | **Khóa ghi SQLite (`SQLITE_BUSY`)** khi cron job chạy đồng thời với request ghi từ mobile | Trung bình | Cao | Bật `WAL` + `busy_timeout = 5000`; giữ transaction ngắn; thêm helper retry với backoff cho `P2034` / `SQLITE_BUSY`; không gọi external API trong transaction. |
| R2 | **Tìm kiếm tiếng Việt sai lệch trên SQLite** (chữ có dấu hoa/thường `Đ/đ`, `Ă/ă`) do `LIKE` chỉ hỗ trợ ASCII | Cao | Trung bình | Lưu cột `*_normalized` (chuyển bằng JS `toLocaleLowerCase('vi-VN')` / `normalize('NFC')` trước khi ghi) và truy vấn bằng tham số đã chuẩn hóa; có unit test riêng cho tiếng Việt có dấu. |
| R3 | **Mất dữ liệu hoặc lệch kiểu khi migrate PG → SQLite** (`JSONB`, `Timestamptz`, `UUID`) | Thấp | Rất cao | Giữ nguyên PostgreSQL cũ; viết `verify-migration.ts` so khớp `COUNT(*)`, tổng tiền `SUM(...)`, mẫu JSON/Date và chạy `PRAGMA integrity_check` + `foreign_key_check`; có quy trình rollback < 5 phút. |
| R4 | **Phá vỡ hợp đồng API với ứng dụng Mobile hiện có** khi chuẩn hóa `GlobalExceptionFilter` hoặc `/auth/me` | Trung bình | Cao | Giữ các field tương thích ngược (`ApiException.fromBody` đọc được cả `error.message` lẫn `message`; `/auth/me` trả cả `id` và `userId`); chạy toàn bộ mobile unit/widget tests sau mỗi thay đổi contract. |
| R5 | **Rủi ro xung đột khi refactor `mobile/` sang Feature-first** (92 test files đang import đường dẫn cũ) | Cao | Trung bình | Trước tiên xử lý sạch uncommitted changes; di chuyển theo từng feature có kiểm soát, cập nhật imports đồng bộ và chạy `flutter analyze` + `flutter test` ngay sau mỗi nhóm feature. |
| R6 | **Lỗi build native của `flutter_secure_storage` trên Windows/Android** | Thấp | Trung bình | Chỉ dùng phiên bản tương thích Flutter 3.22 / Dart 3.4 + Android `compileSdk 35` đã có; giữ abstraction `TokenStorage` để test inject in-memory fake không phụ thuộc plugin native. |
| R7 | **Bật `JwtAuthGuard` cho `POST /ocr/scan-vision` ảnh hưởng guest mode** | Trung bình | Thấp | Trên Mobile, khi user chưa đăng nhập tự động fallback sang ML Kit on-device + `POST /ocr/parse` (hoặc nhắc đăng nhập để dùng AI Vision), không làm vỡ luồng quét hóa đơn. |

---

## 13. Tiêu chí nghiệm thu cho từng giai đoạn

| Giai đoạn | Tiêu chí nghiệm thu (Definition of Done) |
|---|---|
| **Phase 1: Repository Audit** | ✅ Đã kiểm toán đầy đủ code, DB, API, test, git status của cả `backend/` và `mobile/`; mọi phát hiện đều có dẫn chứng file/dòng cụ thể. |
| **Phase 2: Architecture & Planning** | ✅ File `PLAN.md` đầy đủ toàn bộ 13 mục yêu cầu; **chưa chỉnh sửa bất kỳ source code nào**; được người dùng phê duyệt trước khi sang Phase 3. |
| **Phase 3: Database Migration** | `prisma validate` & `prisma migrate deploy` thành công trên SQLite sạch với đủ 15 bảng; `PRAGMA journal_mode` = `wal`, `PRAGMA foreign_keys` = `1`, `PRAGMA integrity_check` = `ok`, `PRAGMA foreign_key_check` = 0 lỗi; script `migrate-pg-to-sqlite.ts`, `verify-migration.ts`, `backup-sqlite.ts` chạy qua test; toàn bộ 37 backend specs pass sau khi bỏ phụ thuộc PG. |
| **Phase 4: Backend & REST API** | Toàn bộ 47 endpoints hoạt động đúng trên SQLite thực; `POST /auth/refresh` trả 401 cho token sai format; `POST /ocr/scan-vision` chặn 401 khi không có JWT; `GET/PATCH /notifications/preferences` & `GET /health` hoạt động có test; Swagger `/docs` load đầy đủ schema; `npm run build`, `npm test`, `npm run test:e2e` pass 100%. |
| **Phase 5: Flutter Application** | Cấu trúc `mobile/lib/` tuân theo Feature-first + Repository pattern; `SecureTokenStorage` mã hóa JWT; các màn hình chính xử lý đủ loading/empty/error/timeout/offline; `NotificationPreferences` kết nối API; `flutter analyze` 0 error và toàn bộ unit/widget tests pass 100%. |
| **Phase 6: Integration & Testing** | E2E test luồng nghiệp vụ đầy đủ (Auth → Items → Budgets/Alerts → Notifications → Recurring → Summary/Export → Sync) pass trên Backend SQLite thực không mock; kiểm tra bảo mật (SQLi, IDOR cross-user, validation, token storage) đạt 100%; có báo cáo kết quả test thực tế. |
| **Phase 7: Optimization & Documentation** | `EXPLAIN QUERY PLAN` xác nhận các truy vấn chính sử dụng index hợp lý; repo sạch file tạm/log; tài liệu vận hành/backup/rollback & OpenAPI được cập nhật; `PLAN.md` được đánh dấu hoàn thành 100% các mục đã thực thi. |

---

## Nhật ký cập nhật tiến độ

| Ngày | Phase | Nội dung cập nhật |
|---|---|---|
| 2026-12-17 | Phase 1 & 2 | Hoàn tất audit toàn bộ repository (`backend/`, `mobile/`, `shopsnap/`) và tạo `PLAN.md`. Đang chờ phê duyệt trước khi triển khai Phase 3. |
| 2026-12-17 | Phase 3 | Hoàn tất chuyển đổi Backend sang SQLite (`init_sqlite`, WAL+FK PRAGMA, cột `*_normalized`, `json-column.util.ts`, scripts migrate/verify/backup + `sqlite-migration.spec.ts`). Kết quả: 38/38 test suites pass (346/346 tests), `db:verify` `ok: true`. |
| 2026-12-17 | Phase 4 | Hoàn tất Backend & REST API Hardening (`auth/refresh` safe verify 401, `auth/me` full profile, `ocr/scan-vision` JWT + MIME/size validation, `GET/PATCH /notifications/preferences`, `GET /health`, Swagger v2.0). Kết quả: 38/38 unit suites (351/351 tests) + 20/20 E2E SQLite tests pass. |
| 2026-12-17 | Phase 5 & 6 | Hoàn tất Flutter Application Refactor & Hardening (`SecureTokenStorage` dùng `flutter_secure_storage` kèm auto-migrate, Feature-first Repositories tại `lib/features/`, đồng bộ `NotificationPreferences` với BE, vá 3 time-bomb tests + 14 analyzer issues). Kết quả: `flutter analyze` **0 issues**, `flutter test` **741/741 pass**. |
| 2026-12-17 | Phase 7 | Hoàn tất Optimization & Documentation: `EXPLAIN QUERY PLAN` 10/10 truy vấn nóng dùng Index, xuất `shopsnap/openapi-v2.json` (36 paths), kiểm chứng `db:backup` (`VACUUM INTO`, 294 KB) & `db:verify` (`ok: true`, WAL, 0 FK violations). |
