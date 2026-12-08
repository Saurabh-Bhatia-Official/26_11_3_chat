@echo off
setlocal
cd /d "%~dp0"
if not exist "backend\.env" (
  echo ERROR: backend\.env is missing.
  echo Copy backend\.env.example to backend\.env and fill in your Supabase and JWT values.
  pause
  exit /b 1
)
where java >nul 2>nul || (echo ERROR: Java is not installed or not on PATH.& pause & exit /b 1)
where flutter >nul 2>nul || (echo ERROR: Flutter is not installed or not on PATH.& pause & exit /b 1)
start "Whisper Backend" cmd /k "cd /d "%~dp0backend" && mvnw.cmd spring-boot:run"
timeout /t 5 /nobreak >nul
start "Whisper Flutter Frontend" cmd /k "cd /d "%~dp0frontend" && flutter pub get && flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8085/api"
echo Started backend and frontend terminals. Keep both terminals open.
