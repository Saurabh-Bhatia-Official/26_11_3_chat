# Next-Gen Cross-Platform Chat Application

A communication platform organized around the Product Requirements Document (PRD), built with **Flutter**, **Spring Boot**, **PostgreSQL**, and configured for deployment on **Vercel**.

> **Verification status:** The sections below describe product scope, not a claim that every feature is complete. End-to-end multi-user, production call, and offline-sync behavior has not been verified. The current Flutter client has no SQLite-backed outbox; server-authoritative game rules/history and backend support for replies, reactions, read receipts, and unread notifications remain incomplete.

---

## 🌟 Architecture & Differentiating Features

### 1. 🛡️ Smart Safety Guardian (PRD Section 3.1 & 4.5)
- **Live Malicious Link Interceptor**: Heuristic and regex analysis detecting homograph spoofing (`xn--`), brand impersonation (`paypa1`), IP literals, and risky TLDs (`.fake`, `.phish`, `.top`).
- **Safety Posture Gauge**: Calculates dynamic user safety score (0-100%).
- **Active Device Sessions & Remote Kill Switch**: Instantly revoke and terminate active sessions across devices.
- **Emergency Safety Check-In**: Instant broadcast to trusted contacts.
- **Transparent Security Timeline**: Activity history logging suspicious sign-ins, intercepted links, and session terminations.

### 2. 🎨 Theme & Profile Appearance (PRD Section 3.2 & 4.6)
- **Theme Switcher**: Instant switching between **Obsidian Cyber**, **Royal Sapphire**, **Emerald Mint**, and **Minimalist Light**.
- **Fixed Application Branding**: The Whisper app name and logo are not user-editable.
- **Profile Identity**: Users can update their profile display name and status message independently of the app branding.

### 3. ♟️🎲 PlayTogether In-Chat Games (PRD Section 3.3)
- **Chess**: Interactive 8x8 board, piece selection, turns, captured pieces, and move history; backend move validation is not authoritative.
- **Ludo**: Interactive board and dice UI; backend move synchronization is incomplete.
- **Snakes & Ladders (Saanp-Seedi)**: Board and gameplay UI; multiplayer persistence and server-authoritative results are not verified.

### 4. 💬 Core Messaging & Cloudinary CDN (PRD Section 4.2)
- One-to-one and group messaging.
- Media sharing backed by **Cloudinary CDN** (images, voice note waveforms, videos, documents).
- Delivery receipts (Sent, Delivered, Read checkmarks); backend receipt/read-state support is incomplete.
- In-chat game challenges; reply persistence is not verified end to end.

### 5. 📞 Voice & Video Calls (PRD Section 4.3)
- WebRTC call UI/signaling; end-to-end encryption and production connectivity have not been verified.
- Audio mute, camera toggle, screen-sharing simulation, and live latency indicator.

### 6. ⚙️ Admin & Moderation Console (PRD Section 4.7)
- Realtime system metrics (Users, Messages, Interceptions, Server health).
- Dynamic Feature Flags switchboard (Games, WebRTC Calls, Guardian, Cloudinary).
- User verification and moderation controls.

---

## 📁 Repository Structure

```
├── .env.example              # Environment variables template
├── vercel.json               # Root Vercel deployment configuration
├── prd.md                    # Original Product Requirements Document
├── backend/                  # Spring Boot 3.3 (Java 21/25) Backend
│   ├── pom.xml
│   └── src/main/java/com/chatgen/backend/
│       ├── config/           # WebSocket (STOMP), Cloudinary, Security & CORS
│       ├── controller/       # Auth, Chat, MediaUpload, Safety, Games, Admin
│       ├── model/            # JPA Entities (User, Conversation, Message, SafetyEvent, GameRoom)
│       ├── repository/       # Spring Data Repositories
│       └── service/          # CloudinaryService, SafetyAnalyzerService, GameEngineService
├── frontend/                 # Flutter 3.44 Web/Mobile/Desktop Client
│   ├── pubspec.yaml
│   ├── vercel.json           # Frontend Vercel configuration
│   ├── build/web/            # Pre-compiled production Web bundle ready for Vercel
│   ├── lib/
│   │   ├── main.dart
│   │   ├── models/           # Typed Dart models
│   │   ├── services/         # ApiService with live Spring Boot & offline fallback
│   │   ├── theme/            # Multi-mode Glassmorphic design system
│   │   ├── views/            # HomeScreen, ChatView, SafetyGuardian, Identity, Admin
│   │   │   └── games/        # Chess, Ludo, Snakes & Ladders
│   │   └── widgets/          # GlassContainer, AvatarBadge, MessageBubble, CallModal
│   └── test/                 # Test suite (all passing)
└── database/
    └── schema.sql            # Full PostgreSQL DDL, RLS policies, indexes, and seed data
```

---

## 🚀 Running Locally

### ⚡ One-Click Run (All Services):
Double-click or run:
```cmd
run.bat
```
*(Or in PowerShell: `.\run.ps1`)*

### 1. Spring Boot Backend (Port 8085)
- **Windows CMD**:
  ```cmd
  cd backend && mvnw.cmd spring-boot:run
  ```
- **PowerShell**:
  ```powershell
  cd backend; .\mvnw spring-boot:run
  ```
- **macOS / Linux**:
  ```bash
  cd backend && ./mvnw spring-boot:run
  ```

### 2. Flutter Client (Chrome)
```bash
cd frontend && flutter run -d chrome --dart-define-from-file=.env
```

---

## 🗄️ Supabase PostgreSQL Setup
The application is pre-configured to connect to your Supabase cloud PostgreSQL database:
```env
DATABASE_URL=postgresql://<user>:<password>@<host>:5432/<database>?sslmode=require
SUPABASE_DB_URL=jdbc:postgresql://<host>:5432/<database>?sslmode=require
DB_HOST=your_database_host
DB_PORT=5432
DB_NAME=postgres
DB_USER=your_database_user
DB_PASSWORD=YOUR_DATABASE_PASSWORD
```
Database schema definitions and indexes are maintained in [`database/schema.sql`](file:///c:/Users/ssbha/Desktop/CI_Projects/26_11_3_chat/database/schema.sql).

---

## ☁️ Cloudinary Setup
1. Sign up for a free account at [Cloudinary](https://cloudinary.com).
2. Retrieve your **Cloud Name**, **API Key**, and **API Secret** from the dashboard.
3. Configure them in `application.yml` or set environment variables:
   ```env
   CLOUDINARY_CLOUD_NAME=your_cloud_name
   CLOUDINARY_API_KEY=your_api_key
   CLOUDINARY_API_SECRET=YOUR_CLOUDINARY_API_SECRET
   ```

---

## 🚢 Deploying to Vercel

The Flutter Web application is built into static HTML, JavaScript, and WebAssembly assets (`frontend/build/web/`), which deploy to Vercel in seconds.

### Deploying via Vercel CLI:
```bash
# 1. From the project root:
npx vercel --prod
```

### Deploying via GitHub / Git Integration:
1. Push this repository to GitHub.
2. In the [Vercel Dashboard](https://vercel.com/new), select **Import Git Repository**.
3. Set **Output Directory** to `frontend/build/web`.
4. Deploy!
