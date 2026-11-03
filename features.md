# Whisper Chat Application - Feature List

A comprehensive overview of all features implemented across the **Flutter Frontend**, **Spring Boot Backend**, **Supabase PostgreSQL Database**, and **CI/CD Build System**.

---

## 1. 🔐 Authentication & Session Management
- **User Registration & Sign In**: Secure signup and login flows with hashed credentials and JWT tokens.
- **Remember Me & Credential Storage**: Persistent local storage of credentials via encrypted/secure device preferences.
- **Token Auto-Refresh & Session Persistence**: Seamless session restoration across app restarts and token lifecycle renewal without disruptive logouts.
- **Offline Session Initialization**: Local session fallback ensuring instant startup before cloud synchronization.
- **Graceful Logout**: Complete cache invalidation, session teardown, and background channel unsubscription.

---

## 2. 💬 Real-Time Messaging & Direct Chat
- **1-on-1 Direct Messaging**: Low-latency private conversations between registered users powered by STOMP WebSockets and REST fallback.
- **Strict Username Search**: Quick discovery of registered users by `@username` with live typing filter.
- **Rich Message Types**:
  - Plain text messages with multiline input and emoji support.
  - Formatted code snippets, links, and system notifications.
  - Image messages with thumbnail previews and full-screen view.
  - Document attachments (PDFs, text files, archives) with download capability.
  - Voice audio notes with waveforms and inline playback.
- **Real-Time Delivery & Read Receipts**: Live message status tracking (Sent, Delivered, Read).
- **Message Operations**:
  - Message editing with live updates for all conversation participants.
  - Message deletion (soft delete & permanent remove).
  - Quoted message replies and context forwarding.
- **Silent Background Sync**: Background polling and event-driven updates keeping conversations synchronized across devices.

---

## 3. 👥 Group Chats & Group Customization
- **Multi-User Group Creation**: Instant group chat setup with custom group title and participant selection.
- **Role-Based Group Administration**: Creator/Admin roles with permissions to add members, remove members, or delete groups.
- **Group-Specific Icon Customization (Isolated)**:
  - Exclusive customization inside group settings (`Group Info → Customize Group Icon`).
  - Strict isolation: changing Group A's icon does not affect Group B, user avatars, or global branding.
  - Multi-source selection: Camera capture, Device Gallery, File Storage, or Predefined Preset Icons.
  - Live image preview before applying changes.
  - Immediate cloud sync and local caching per group ID.

---

## 4. 📞 Real-Time WebRTC Voice & Video Calling
- **Self-Hosted WebRTC Calling**: Peer-to-peer audio and video calling between users without third-party proprietary services.
- **Coturn STUN/TURN Integration**:
  - Ephemeral HMAC-SHA1 TURN credentials generated via backend adhering to RFC 7635.
  - Traversal support for restrictive NATs, firewalls, and separate mobile/Wi-Fi networks.
  - UDP, TCP, and TLS (TURNS) relay connections.
- **Voice Calling**:
  - High-definition microphone audio capture and playback.
  - Speakerphone vs. earpiece audio routing toggle.
  - One-tap microphone mute/unmute.
- **Video Calling**:
  - Two-way live video feed with remote full-screen and local Picture-in-Picture (PiP) view.
  - Front and rear camera switching.
  - Camera enable/disable (with seamless fallback to audio-only).
- **Call Lifecycle & Signaling**:
  - Real-time signaling via WebSocket STOMP topics (`CALL_INCOMING`, `CALL_ACCEPT`, `CALL_REJECT`, `CALL_CANCEL`, `CALL_TIMEOUT`, `CALL_END`).
  - Active call conflict prevention (`409 Conflict / BUSY` handling when recipient is already in a call).
  - 45-second unanswered call timeout.
  - Live call duration timer and connection status badges (`Calling`, `Ringing`, `Connecting WebRTC`, `Connected`, `Reconnecting`, `Busy`, `Failed`, `Ended`).
- **Call History**: Persistent log of incoming, outgoing, answered, missed, and rejected calls with duration and timestamps.

---

## 5. 🖼️ Custom-Designed Themed Image Picker
- **Consistent Cyber / Dark Theme**: Fully styled modal dialog replacing standard OS image pickers.
- **Unified Multi-Source Picker**:
  - **Open Gallery**: Fast photo selection with instant memory loading.
  - **Camera**: Built-in camera capture with live preview, Confirm, and Retake flow.
  - **Files**: Device storage exploration for images and graphics.
- **Interactive Thumbnail Grid**: Responsive thumbnail grid with selection indicator badges and file size badges.
- **Single & Multiple Selection**: Configurable mode for selecting single avatars or multiple chat attachments (up to 5 images).
- **Input Validation & Safety**:
  - Format validation (`.png`, `.jpg`, `.jpeg`, `.webp`, `.gif`).
  - File size validation with warnings for oversized files (> 15 MB).
  - Protection against corrupted or empty image buffers with styled warning banners.

---

## 6. 🎨 Dynamic App Branding & Android Launcher Customization
- **Dynamic Application Title**:
  - Editable software title in Settings applied across headers, about screens, drawers, and title bars.
  - Immediate local persistence in `SharedPreferences` and cloud database sync.
- **Dynamic Android Launcher Icon & Name Switching**:
  - 25 native `<activity-alias>` entries in `AndroidManifest.xml` pairing 5 icon presets with 5 title options:
    - *Whisper*
    - *Cyber Pulse*
    - *Cyber Shield*
    - *Cosmic Night*
    - *Solar Flare*
  - Safe alias transition: enables the newly selected alias before disabling previous ones (`DONT_KILL_APP`), ensuring the launcher icon never disappears.
  - Dynamic in-app logo customization via custom image upload with cloud fallback.
  - Clear user validation warnings when attempting to apply invalid or unmapped launcher assets.
- **Theme Engine**:
  - 4 distinct appearance themes:
    - *Obsidian Cyber* (Electric Cyan & Neon Violet)
    - *Royal Sapphire* (Deep Slate & Cobalt Blue)
    - *Emerald Mint* (Dark Forest & Mint Green)
    - *Minimal Light* (Clean Bright & Sapphire Blue)
  - Persistent theme mode selection with immediate reactive UI refresh.

---

## 7. 🛡️ Smart Safety Guardian & Threat Detection
- **Real-Time Link & URL Scanner**:
  - Proactive analysis of incoming and outgoing URLs for phishing patterns, deceptive typosquatting, deceptive brand impersonation, and untrusted TLDs.
  - Security score ratings (0–100) and severity classification (Safe, Suspicious, Dangerous).
- **Warning & Interception Dialogs**: User-facing security banners before opening external untrusted links.
- **Security Event Audit Log**: Chronological record of security events and scanning alerts.
- **Kill-Switch Device Session Revocation**: Immediate remote session termination for compromised devices.
- **Emergency Contacts**: Dedicated emergency contact management with quick-dial actions.

---

## 8. 🎮 Interactive In-Chat Real-Time Games
- **Synchronous Multiplayer Board Games**:
  - **Chess**: Interactive chessboard with valid move highlighting, turn indicator, piece capture log, and timer.
  - **Ludo**: Multi-token token track, dice rolling animation, home stretch, and safe zones.
  - **Snakes & Ladders**: Dynamic board generation, dice rolls, snake bites, ladder climbs, and win detection.
- **Simultaneous Split-Screen / Overlay**: Wide screens render the active game board side-by-side with the live chat; mobile screens support minimizable floating game banners while chatting.
- **State Synchronization**: Turn-by-turn game state broadcasted through WebSocket game topics.

---

## 9. 📱 Mobile UI Responsiveness & Responsive Breakpoints
- **Adaptive Single-Pane & Multi-Pane Layouts**:
  - **Phones (Portrait)**: Single-pane navigation (Conversation List → Full Chat View with back button) and bottom navigation bar.
  - **Tablets & Desktop (Landscape / Wide >= 960dp)**: 3-pane workstation view (Left icon navigation rail, conversation sidebar, and expanded chat area).
- **Notch & Status Bar Safety**: Strict `SafeArea` top-inset enforcement preventing widget overlap behind camera punch-holes, dynamic islands, or Android status bars.
- **Touch-Friendly Controls**: Standardized touch target sizing (`VisualDensity.standard`) for mobile screens.
- **Keyboard Overflow Prevention**: Auto-resizing viewports (`resizeToAvoidBottomInset`) keeping the message composer and input fields above the virtual keyboard.

---

## 10. 🌐 Cloud Infrastructure & Multi-Platform CI/CD
- **Cloud Backend**: Spring Boot 3.3.4 hosted with embedded JDK on Render cloud with health-check and branding endpoints.
- **Cloud Database**: Managed Supabase PostgreSQL with schema migrations, RLS considerations, and connection pooling.
- **Cloud Media Storage**: Cloudinary integration for scalable cloud image, avatar, and attachment hosting.
- **Automated CI/CD Pipeline (GitHub Actions)**:
  - 🤖 **Android**: Automated build generating `whisper-android-release.apk` and Google Play `whisper-android-release.aab`.
  - 🍎 **iOS**: Automated unsigned build packaging `whisper-ios-release.ipa` and `whisper-ios-bundle.zip`.
  - 💻 **macOS**: Universal desktop app build (`whisper-macos-release.zip`).
  - 🪟 **Windows**: Standalone portable archive (`whisper-windows-x64-release.zip`) and NSIS installer (`whisper-windows-setup.exe`).
  - 🐧 **Linux**: Desktop binary tarball (`whisper-linux-x64-release.tar.gz`).
  - 🌐 **Web**: Automated Vercel production deployment (`deploy-vercel.yml`).
  - 🔐 **Integrity**: Automatic SHA-256 checksum generation (`SHA256SUMS.txt`) and automated GitHub Releases.

