# Setup Guide

## Prerequisites
- Flutter SDK (3.22+)
- Dart SDK (3.4+)
- Node.js (for Edge Functions)
- Supabase account
- Cloudflare account

## Installation Steps

### 1. Clone the Repository
```bash
git clone https://github.com/yourorg/bro-chat.git
cd bro-chat
```

### 2. Install Dependencies
```bash
flutter pub get
```

### 3. Configure Environment Variables
Create `.env` file based on `.env.example`:
```bash
cp .env.example .env
```

Edit `.env` with your configuration:
```
SUPABASE_URL=your_supabase_project_url
SUPABASE_ANON_KEY=your_supabase_anon_key
SUPABASE_SERVICE_ROLE_KEY=your_supabase_service_role_key
CLOUDFLARE_R2_ACCOUNT_ID=your_r2_account_id
CLOUDFLARE_R2_ACCESS_KEY_ID=your_r2_access_key
CLOUDFLARE_R2_SECRET_ACCESS_KEY=your_r2_secret_key
```

### 4. Set Up Supabase
```bash
supabase start
supabase db reset
```

Run migrations:
```bash
supabase migration up
```

### 5. Deploy Edge Functions
```bash
supabase functions deploy
```

### 6. Run the Application
```bash
flutter run
```

## Platform-Specific Setup

### iOS
- Install CocoaPods: `cd ios && pod install`
- Enable necessary capabilities in Xcode (Push Notents, Background Modes)

### Android
- Set up Firebase configuration
- Configure Gradle properties
- Enable internet and notification permissions

### Web
- Configure Firebase for web
- Set up HTTPS for service workers

## Build Commands

### Flutter Build
```bash
# Debug build
flutter build debug

# Release build
flutter build release

# APK for Android
flutter build apk --release

# IPA for iOS
flutter build ios --release
```

### Cloudflare Deploy
```bash
npm run deploy
```

## Troubleshooting
- **Issue**: Flutter build fails
  - **Solution**: Run `flutter clean` and retry
- **Issue**: Supabase connection errors
  - **Solution**: Verify `.env` variables and Supabase project status
- **Issue**: Media upload fails
  - **Solution**: Check Cloudflare R2 credentials and bucket permissions
