param([Parameter(Mandatory=$true)][string]$SiteKey)
$ErrorActionPreference = 'Stop'
if ($SiteKey -notmatch '^[A-Za-z0-9_-]{20,}$') { throw 'Supply the public reCAPTCHA Enterprise site key, not the secret key.' }
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$webRoot = Join-Path $projectRoot 'build/admin-hosting-viva/web'
Push-Location (Join-Path $projectRoot 'apps/admin_web')
try {
  & C:/flutter/bin/flutter.bat build web --release --no-pub --base-href / --pwa-strategy none --output $webRoot --dart-define=USE_FIREBASE_EMULATORS=false --dart-define=GAINPATH_RECOMMENDATIONS_ENABLED=true --dart-define=APP_CHECK_MODE=production "--dart-define=APP_CHECK_WEB_SITE_KEY=$SiteKey"
  if ($LASTEXITCODE -ne 0) { throw 'Admin release build failed. Nothing was deployed.' }
} finally { Pop-Location }
$localConfig = Get-Content (Join-Path $projectRoot 'build/local-run/admin.firebase.json') -Raw | ConvertFrom-Json
$bundle = Get-Content (Join-Path $webRoot 'main.dart.js') -Raw
if ($localConfig.APP_CHECK_WEB_DEBUG_TOKEN -and $bundle.Contains($localConfig.APP_CHECK_WEB_DEBUG_TOKEN)) { throw 'Local App Check debug token detected. Do not deploy.' }
$manifest = @{}
Get-ChildItem -LiteralPath $webRoot -File -Recurse | ForEach-Object {
  $relativePath = [IO.Path]::GetRelativePath($webRoot, $_.FullName).Replace('\','/')
  $manifest[$relativePath] = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
$info = @{projectId='gainpath-0619';siteId='gainpath-admin-0619';target='admin';builtAtUtc=[DateTime]::UtcNow.ToString('o');appCheck='recaptcha-enterprise';mainDartJsSha256=$manifest['main.dart.js'];source='apps/admin_web';emulators=$false}
$info | ConvertTo-Json | Set-Content (Join-Path $webRoot 'admin-build-info.json') -Encoding utf8
$manifest | ConvertTo-Json | Set-Content (Join-Path $projectRoot 'build/admin-hosting-viva/artifact-sha256.json') -Encoding utf8
Write-Output 'Admin build prepared. No deployment has been performed.'
