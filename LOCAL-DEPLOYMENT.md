# Local, Render and Vercel configuration

## Local development

Ports are intentionally separated:
- Flutter Web: http://localhost:8085
- Spring Boot API: http://localhost:8086
- API base URL: http://localhost:8086/api

1. Keep `backend/.env` private. It is ignored by Git.
2. Start the backend from the `backend` directory:
   - PowerShell: `cd backend; .\mvnw.cmd spring-boot:run`
   - Or use your installed Maven: `mvn spring-boot:run`
3. Start Flutter Web from the `frontend` directory:
   `flutter run -d chrome --web-port=8085 --dart-define=API_BASE_URL=http://localhost:8086/api`

The backend `.env` contains credentials copied from the source project's application.yml defaults.
Treat these as exposed credentials and rotate the Supabase DB password, Cloudinary API secret,
and JWT secret before production use. Do not commit or share backend/.env.

## Render backend

The Render blueprint keeps secret environment variables as `sync: false`.
In the Render service dashboard, configure:
- DB_HOST, DB_PORT, DB_NAME, DB_USER, DB_PASSWORD
- CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY, CLOUDINARY_API_SECRET
- JWT_SECRET
- CORS_ORIGINS (include the exact deployed Vercel origin, plus localhost only if required)

Use the same Supabase and Cloudinary account values only if you intend both deployments to share those resources.
Render does not read the local `backend/.env` file. Set secrets in the Render dashboard.
Keep the service's PORT setting managed by Render; the application listens on `${PORT:8085}`.

## Vercel Flutter frontend

Set the Vercel project's Root Directory to `frontend` and configure the build to run:
`flutter build web --release --dart-define=API_BASE_URL=https://YOUR-RENDER-SERVICE.onrender.com/api`

Set the output directory to `build/web`.
If your Vercel build environment does not have Flutter installed, use a build image/build script that installs the Flutter SDK first.
`API_BASE_URL` is a public endpoint, not a secret. Never put DB_PASSWORD, CLOUDINARY_API_SECRET or JWT_SECRET in Vercel frontend environment variables.

After changing the Render URL or Vercel domain, update the corresponding `API_BASE_URL` and `CORS_ORIGINS`, then redeploy the frontend/backend as applicable.

## Verification checklist

- Backend health: `https://YOUR-RENDER-SERVICE.onrender.com/actuator/health`
- Local health: `http://localhost:8086/actuator/health`
- Confirm login, REST calls and WebSocket connection from local Flutter.
- Confirm login, REST calls and WebSocket connection from deployed Vercel.
- Test file upload/preview/download using Cloudinary.
- Confirm no secrets appear in Git history, browser bundles, logs or build artifacts.
