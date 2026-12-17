# Real Firebase configuration - 9 December 2026

This edition runs the existing real project gainpath-0619, not a local/demo Firebase project. Mobile and Admin default public configurations set USE_FIREBASE_EMULATORS=false. Admin uses production reCAPTCHA Enterprise with the existing public site key; Mobile uses Android Play Integrity. No App Check debug token, privileged server key or signing keystore is included. The public JSON files are config/firebase/admin.real.json and mobile.real.json. Their flags are normal runtime feature flags, not fabricated data.

## Existing real websites

- Admin Hosting live: https://gainpath-admin-0619.web.app
- Admin Hosting preview: https://gainpath-admin-0619--viva-preview-bumzts85.web.app
- Default Firebase Hosting: https://gainpath-0619.web.app
- Firebase console: https://console.firebase.google.com/project/gainpath-0619/overview

The existing Admin live and preview release version was read as sites/gainpath-admin-0619/versions/7c21ee6a506d0d94 (30 November 2026). Preview expires 31 December 2026 15:59:17 UTC (23:59:17 MYT). No Hosting release was deployed by this configuration task; deployed content is not automatically the newest local source.

## Owner-authorised metadata changes

The owner explicitly approved adding localhost to the existing registered reCAPTCHA Enterprise key. This addition preserves every prior domain, allowAllDomains=false, SCORE integration and all other key fields. Firebase officially discourages localhost on a production key; this is the owner's explicitly authorised exception, not a recommendation to disable protection. The existing Android signing identity already registered by SHA-1 now also has its matching SHA-256 registered. No Rules, Function deployments, user permissions or business records changed.

## New-machine security boundary

A new machine must install/configure Flutter and Android SDK/JDK. Running Admin with the included Real Firebase configuration uses localhost, which is now explicitly allowed. Use genuine authorised accounts with their actual server roles. A new self-built Android APK normally has that machine's own debug signing key; it may require its own SHA-256/App Check/Google Sign-In registration. The supplied prebuilt APK uses the owner's existing registered signing identity. Neither private signing material nor a universal App Check bypass can be distributed in public source. Physical-device Play Integrity acceptance remains unverified because the phone was unavailable; see verification; a build alone is not proof of token acceptance.

Official references: https://firebase.google.com/docs/app-check/web/recaptcha-enterprise-provider and https://firebase.google.com/docs/app-check/android/play-integrity-provider .
