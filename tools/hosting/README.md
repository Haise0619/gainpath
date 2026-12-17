# Dedicated Admin Hosting

Project: gainpath-0619. Site: gainpath-admin-0619. Target: admin.
Configuration: firebase.admin-hosting.json (Hosting only).
The default firebase.json and localhost launch configuration remain unchanged.

Prerequisite: register a production reCAPTCHA Enterprise score-based key and register its public site key in Firebase App Check for the existing Admin web app. Do not use the localhost debug configuration for public builds.

Build (public site key only):
  ./tools/hosting/build-admin-hosting.ps1 -SiteKey YOUR_PUBLIC_SITE_KEY

Preview:
  firebase hosting:channel:deploy viva-preview --only admin --config firebase.admin-hosting.json --project gainpath-0619 --expires 7d

After authenticated Preview acceptance, promote its EXACT version (no rebuild):
  firebase hosting:clone gainpath-admin-0619:viva-preview gainpath-admin-0619:live --project gainpath-0619

For rollback, clone an explicitly recorded prior version to live:
  firebase hosting:clone gainpath-admin-0619:@VERSION_ID gainpath-admin-0619:live --project gainpath-0619

Do not run a bare firebase deploy or change App Check enforcement. No account, business data, Rules, Functions, Storage or indexes are part of this deployment.
The new site initially has no prior live release. Previous local web build and original Hosting metadata are preserved in the deployment evidence folder.
