# Gampetoo Native iOS (SwiftUI — iOS 17+)

Pure native SwiftUI implementation of Gampetoo built on the `native-app` branch without touching `main`, the Web PWA, or the legacy Capacitor `ios/` project.

## Quick Start

1. Sync canonical JSON datasets from `src/data/` (if web datasets changed):
   ```bash
   node scripts/export-shared-data.mjs
   ```
2. Generate local Supabase secrets for Xcode from `.env.local` (gitignored):
   ```bash
   node scripts/sync-ios-secrets.mjs
   ```
3. Run `GampetooCore` unit tests:
   ```bash
   swift test --package-path native-ios/GampetooCore
   ```
4. Open `native-ios/GampetooNative.xcodeproj` in Xcode and run on Simulator or your iPhone (`com.gampetoo.app.native` installs alongside the existing Capacitor app without overwriting it).
