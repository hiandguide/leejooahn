# Upload the whole site to GitHub in one commit (Git Data API).
# Usage:  powershell -ExecutionPolicy Bypass -File .\upload-to-github.ps1
# It will ask for the token.
param(
    [string]$Token = "",
    [string]$Owner  = "hiandguide",
    [string]$Repo   = "leejooahn",
    [string]$Branch = "main",
    [string]$Path   = "",
    [string]$Message = "deploy: add gallery4/lstx/thumbs, remove stray files"
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if ([string]::IsNullOrWhiteSpace($Path)) {
    if (Test-Path (Join-Path $PSScriptRoot "index.html")) {
        $Path = $PSScriptRoot
    } else {
        $Path = Join-Path (Split-Path -Parent $PSScriptRoot) "leejooahn_guide"
    }
}
if (-not (Test-Path -LiteralPath $Path)) {
    Write-Host "[x] Site folder not found: $Path" -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Token)) {
    Write-Host ""
    Write-Host "Paste your GitHub token and press Enter:" -ForegroundColor Yellow
    $Token = Read-Host
}
if ([string]::IsNullOrWhiteSpace($Token)) {
    Write-Host "[x] No token, abort." -ForegroundColor Red
    exit 1
}

$headers = @{
    Authorization          = "Bearer $Token"
    Accept                 = "application/vnd.github+json"
    "X-GitHub-Api-Version" = "2022-11-28"
    "User-Agent"           = "dsh-upload-script"
}
$api = "https://api.github.com/repos/$Owner/$Repo"

function GH($method, $url, $obj) {
    if ($null -ne $obj) {
        $json  = $obj | ConvertTo-Json -Depth 20 -Compress
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        return Invoke-RestMethod -Uri $url -Method $method -Headers $headers -Body $bytes -ContentType "application/json; charset=utf-8"
    }
    return Invoke-RestMethod -Uri $url -Method $method -Headers $headers
}

Write-Host ""
Write-Host "== 1/5 read branch ==" -ForegroundColor Cyan
$ref        = GH "GET" "$api/git/ref/heads/$Branch" $null
$baseSha    = $ref.object.sha
$commitInfo = GH "GET" "$api/git/commits/$baseSha" $null
$baseTree   = $commitInfo.tree.sha
Write-Host "   head $($baseSha.Substring(0,8))"

Write-Host "== 2/5 plan deletions ==" -ForegroundColor Cyan
$remote = GH "GET" "$api/git/trees/$baseTree`?recursive=1" $null
$deleteNames = @("photo1-web.jpg", "photo2-web.jpg", "photo3-web.jpg", "profile.jpg")
$treeItems = @()
$remoteSha = @{}
$deleted = 0
foreach ($node in $remote.tree) {
    if ($node.type -ne "blob") { continue }
    $remoteSha[$node.path] = $node.sha
    $p = $node.path
    $drop = $false
    if ($p -like "leejooahn_guide/*") { $drop = $true }
    if ($p -like "thumbs/*.jpg" -or $p -like "thumbs/*.jpeg") { $drop = $true }
    foreach ($d in $deleteNames) { if ($p -eq $d) { $drop = $true } }
    if ($drop) {
        $treeItems += @{ path = $p; mode = "100644"; type = "blob"; sha = $null }
        $deleted++
        Write-Host "   delete $p"
    }
}
Write-Host "   total deleted: $deleted"

Write-Host "== 3/5 upload files ==" -ForegroundColor Cyan
$files = Get-ChildItem -LiteralPath $Path -Recurse -File -Force | Where-Object {
    $_.Name -notlike "_*" -and $_.FullName -notmatch "\\\.preview\\" -and $_.FullName -notmatch "\\\.tmp\\"
}
Write-Host "   local files: $($files.Count)"
function Get-GitBlobSha([byte[]]$bytes) {
    $header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)`0")
    $all = New-Object byte[] ($header.Length + $bytes.Length)
    [Array]::Copy($header, 0, $all, 0, $header.Length)
    [Array]::Copy($bytes, 0, $all, $header.Length, $bytes.Length)
    $sha1 = [Security.Cryptography.SHA1]::Create()
    return (-join ($sha1.ComputeHash($all) | ForEach-Object { $_.ToString("x2") }))
}

$i = 0
$skipped = 0
foreach ($f in $files) {
    $i++
    $rel = $f.FullName.Substring($Path.Length + 1).Replace("\", "/")
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $localSha = Get-GitBlobSha $bytes
    if ($remoteSha.ContainsKey($rel) -and $remoteSha[$rel] -eq $localSha) {
        $skipped++
        Write-Host ("   [skip {0}/{1}] {2}" -f $i, $files.Count, $rel) -ForegroundColor DarkGray
        continue
    }
    $b64 = [Convert]::ToBase64String($bytes)
    $blob = GH "POST" "$api/git/blobs" @{ content = $b64; encoding = "base64" }
    $treeItems += @{ path = $rel; mode = "100644"; type = "blob"; sha = $blob.sha }
    Write-Host ("   [up  {0}/{1}] {2}" -f $i, $files.Count, $rel) -ForegroundColor Green
}
Write-Host "   changed: $($files.Count - $skipped)   unchanged: $skipped"

Write-Host "== 4/5 create tree and commit ==" -ForegroundColor Cyan
$tree      = GH "POST" "$api/git/trees" @{ base_tree = $baseTree; tree = $treeItems }
$newCommit = GH "POST" "$api/git/commits" @{ message = $Message; tree = $tree.sha; parents = @($baseSha) }

Write-Host "== 5/5 update branch ==" -ForegroundColor Cyan
GH "PATCH" "$api/git/refs/heads/$Branch" @{ sha = $newCommit.sha } | Out-Null

Write-Host ""
Write-Host "DONE. new commit: $($newCommit.sha.Substring(0,8))" -ForegroundColor Green
Write-Host "commits: https://github.com/$Owner/$Repo/commits/$Branch"
Write-Host "site:    https://hiandguide.github.io/leejooahn/"
Write-Host ""
Write-Host "Now delete the token: https://github.com/settings/tokens" -ForegroundColor Yellow
