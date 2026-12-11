<#
Copy Spareprice from this PC to the Hostinger VPS and install or update it there.

  powershell -ExecutionPolicy Bypass -File deploy\vps\upload.ps1 -Server 1.2.3.4 -WithDatabase

-Server        the VPS IP address (hPanel > VPS > Overview)
-User          SSH user, root by default
-Port          SSH port, 22 by default
-WithDatabase  also send this PC's price_history.sqlite3 (first install only;
               the server never replaces a database it already has)

ssh asks for the VPS root password unless an SSH key is set up. Nothing is
sent through GitHub.
#>
param(
    [Parameter(Mandatory = $true)][string]$Server,
    [string]$User = "root",
    [int]$Port = 22,
    [switch]$WithDatabase
)
$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$stage = Join-Path $env:TEMP "spareprice-vps-upload"
$archive = Join-Path $env:TEMP "spareprice-vps.tgz"

Write-Host "== Packing the project"
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Path $stage | Out-Null
foreach ($item in @("spareprice.py", "dashboard.py", "price_store.py", "requirements.txt", "config.json", "templates", "static", "deploy\vps")) {
    $from = Join-Path $root $item
    $to = Join-Path $stage $item
    New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
    Copy-Item -Recurse -Force $from $to
}
# Linux needs LF line endings in the scripts and service files.
Get-ChildItem (Join-Path $stage "deploy\vps") -File | Where-Object { $_.Extension -ne ".ps1" -and $_.Extension -ne ".md" } | ForEach-Object {
    $text = [IO.File]::ReadAllText($_.FullName) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($_.FullName, $text, (New-Object Text.UTF8Encoding $false))
}
if ($WithDatabase) {
    $db = Join-Path $root "price_history.sqlite3"
    $python = Join-Path $root ".venv\Scripts\python.exe"
    if (-not (Test-Path $python)) { $python = "python" }
    # A consistent copy even if the local dashboard is open.
    & $python -c "import sqlite3,sys; s=sqlite3.connect(sys.argv[1]); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close(); print('database rows:', s.execute('select count(*) from price_history').fetchone()[0])" $db (Join-Path $stage "price_history.sqlite3")
}
if (Test-Path $archive) { Remove-Item -Force $archive }
tar -czf $archive -C $stage .
Write-Host ("   {0:N1} MB" -f ((Get-Item $archive).Length / 1MB))

Write-Host "== Sending to $User@$Server"
scp -P $Port -o StrictHostKeyChecking=accept-new $archive "${User}@${Server}:/root/spareprice-vps.tgz"
if ($LASTEXITCODE -ne 0) { throw "scp failed" }

Write-Host "== Installing on the VPS (takes a few minutes the first time)"
ssh -t -p $Port -o StrictHostKeyChecking=accept-new "${User}@${Server}" "rm -rf /root/spareprice-upload && mkdir -p /root/spareprice-upload && tar -xzf /root/spareprice-vps.tgz -C /root/spareprice-upload && bash /root/spareprice-upload/deploy/vps/install.sh"
if ($LASTEXITCODE -ne 0) { throw "install.sh failed on the VPS" }
Remove-Item -Recurse -Force $stage
Write-Host "== Done. Open http://$Server/"
