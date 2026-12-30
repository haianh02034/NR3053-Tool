#requires -Version 5.1
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$env:PYTHONUTF8 = "1"; $env:PYTHONIOENCODING = "utf-8"

$RootDir = Split-Path -Parent $PSScriptRoot
$FirmwareDir = Join-Path $RootDir "firmware"
$ToolsDir = Join-Path $RootDir "tools\nr3053-tools"
$BackupDir = Join-Path $RootDir "backups"
$LogDir = Join-Path $RootDir "logs"
$OptScript = Join-Path $PSScriptRoot "optimize_nr3053.sh"
$FipFile = "immortalwrt-mediatek-filogic-viettel_nr3053-bl31-uboot.fip"
$ItbFile = "immortalwrt-mediatek-filogic-viettel_nr3053-squashfs-sysupgrade.itb"
$ShaFile = "sha256sums"; $StockIP = "192.168.1.1"; $StaticPCIP = "192.168.1.254"
$SshOpts = @("-o","StrictHostKeyChecking=no","-o","UserKnownHostsFile=NUL","-o","ConnectTimeout=5")
$LegacySshOpts = $SshOpts + @("-o","HostKeyAlgorithms=+ssh-rsa","-o","PubkeyAcceptedAlgorithms=+ssh-rsa")
New-Item -ItemType Directory -Force -Path $BackupDir, $LogDir | Out-Null
$LogFile = Join-Path $LogDir ("nr3053_{0}.log" -f (Get-Date -Format "yyyyMMdd_HHmmss"))

function Write-Log([string]$m,[string]$c="White"){ $l="["+(Get-Date -Format "HH:mm:ss")+"] $m"; Write-Host $l -ForegroundColor $c; Add-Content $LogFile $l -Encoding UTF8 }
function LastBool($v){ return [bool]($v | Select-Object -Last 1) }
function Pause-Enter{ Write-Host ""; Read-Host "Nhan Enter de tiep tuc..." | Out-Null }
function Get-DefaultRouterIP {
  try { $gw = (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -EA SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop; if($gw -and $gw -ne "0.0.0.0"){ return $gw } } catch {}
  return $StockIP
}
function Read-RouterIP([string]$d){ $ip = Read-Host "Nhap IP router ImmortalWrt (Enter = $d)"; if([string]::IsNullOrWhiteSpace($ip)){ return $d }; return $ip.Trim() }

function Test-FirmwareChecksums {
  $sha = Join-Path $FirmwareDir $ShaFile; if(-not(Test-Path $sha)){ Write-Log "Thieu $ShaFile!" Red; return $false }
  $lines = Get-Content $sha; $ok = $true
  foreach($f in @($FipFile,$ItbFile)){
    $p = Join-Path $FirmwareDir $f; if(-not(Test-Path $p)){ Write-Log "Thieu $f" Red; $ok=$false; continue }
    $m = $lines | Where-Object { $_ -match ("\s+\*?"+[regex]::Escape($f)+"$") } | Select-Object -First 1
    $e = ($m -split "\s+")[0].ToLower(); $a = (Get-FileHash $p -Algorithm SHA256).Hash.ToLower()
    if($e -eq $a){ Write-Log "SHA256 OK: $f" Green } else { Write-Log "SHA256 SAI: $f" Red; $ok=$false }
  }; return $ok
}
function Get-PythonCmd {
  foreach($c in @("py","python","python3")){
    $cmd = Get-Command $c -EA SilentlyContinue
    if($cmd -and $cmd.Source -notmatch "WindowsApps\\python"){
      try {
        $v = (& $c --version 2>&1) -join " "
        if($LASTEXITCODE -eq 0 -and $v -match 'Python\s+(\d+)\.(\d+)'){
          $maj = [int]$Matches[1]; $min = [int]$Matches[2]
          if($maj -gt 3 -or ($maj -eq 3 -and $min -ge 10)){ return $c }
        }
      } catch {}
    }
  }
  foreach($p in @(
    "$env:LocalAppData\Programs\Python\Python312\python.exe",
    "$env:ProgramFiles\Python312\python.exe",
    "$env:LocalAppData\Programs\Python\Python313\python.exe",
    "$env:ProgramFiles\Python313\python.exe"
  )){
    if(Test-Path $p){ return $p }
  }
  return $null
}
function Refresh-EnvPath {
  $m = [Environment]::GetEnvironmentVariable("Path","Machine")
  $u = [Environment]::GetEnvironmentVariable("Path","User")
  $env:Path = "$m;$u"
}
function Install-Python312 {
  Write-Log "Chua co Python >= 3.10. Dang tu dong tai va cai dat Python 3.12..." Yellow
  $wg = Get-Command "winget" -EA SilentlyContinue
  if($wg){
    Write-Log "Thu cai Python 3.12 qua winget..." Cyan
    & winget install -e --id Python.Python.3.12 --silent --accept-package-agreements --accept-source-agreements | Out-Host
    Refresh-EnvPath
    $py = Get-PythonCmd
    if($py){ Write-Log "Cai dat Python 3.12 thanh cong ($py)!" Green; return $py }
  }
  $arch = if([Environment]::Is64BitOperatingSystem){ "amd64" } else { "win32" }
  $ver = "3.12.8"
  $url = "https://www.python.org/ftp/python/$ver/python-$ver-$arch.exe"
  $inst = Join-Path $env:TEMP "python-$ver-$arch.exe"
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Write-Log "Dang tai $url..." Cyan
    Invoke-WebRequest -Uri $url -OutFile $inst -UseBasicParsing
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $allUsers = if($isAdmin){ "1" } else { "0" }
    Write-Log "Dang chay bo cai Python $ver (silent)..." Cyan
    $proc = Start-Process -FilePath $inst -ArgumentList "/quiet InstallAllUsers=$allUsers PrependPath=1 Include_test=0" -Wait -PassThru
    Remove-Item $inst -Force -EA SilentlyContinue
    if($proc.ExitCode -ne 0){ Write-Log "Bo cai Python tra ve ma loi $($proc.ExitCode)" Red; return $null }
    Refresh-EnvPath
    $py = Get-PythonCmd
    if($py){ Write-Log "Cai dat Python $ver thanh cong ($py)!" Green; return $py }
  } catch {
    Write-Log "Loi tai/cai Python: $_" Red
  }
  return $null
}
function Select-EthernetAdapter {
  $a = @(Get-NetAdapter -Physical -EA SilentlyContinue | Where-Object { $_.InterfaceDescription -notmatch "Wi-Fi|Wireless|Bluetooth|Virtual" })
  if($a.Count -eq 0){ $a = @(Get-NetAdapter -EA SilentlyContinue) }
  if($a.Count -eq 1){ return $a[0] }
  for($i=0;$i -lt $a.Count;$i++){ Write-Host ("  [{0}] {1} ({2})" -f ($i+1),$a[$i].Name,$a[$i].Status) }
  do { $s = Read-Host "Chon so card LAN" } while (-not($s -match '^\d+$' -and [int]$s -ge 1 -and [int]$s -le $a.Count))
  return $a[[int]$s-1]
}
function Set-AdapterStaticIP($nic){ & netsh interface ip set address name="$($nic.Name)" static $StaticPCIP 255.255.255.0 | Out-Null; if($LASTEXITCODE -eq 0){ Write-Log "Da dat IP tinh $StaticPCIP/24 cho $($nic.Name)" Green; return $true }; return $false }
function Set-AdapterDHCP($nic){ & netsh interface ip set address name="$($nic.Name)" dhcp | Out-Null; & netsh interface ip set dns name="$($nic.Name)" dhcp | Out-Null; Write-Log "Da tra $($nic.Name) ve DHCP" Green }
function Wait-ForPort([string]$h,[int]$p,[int]$t=120){
  $sw=[Diagnostics.Stopwatch]::StartNew(); Write-Log "Dang doi ${h}:${p}..." Cyan
  while($sw.Elapsed.TotalSeconds -lt $t){
    try{$c=New-Object Net.Sockets.TcpClient; $ar=$c.BeginConnect($h,$p,$null,$null); if($ar.AsyncWaitHandle.WaitOne(1000,$false) -and $c.Connected){$c.EndConnect($ar)|Out-Null;$c.Close();Write-Log "${h}:${p} OK!" Green;return $true};$c.Close()}catch{}
    Start-Sleep 2
  }; Write-Log "Timeout ${h}:${p}" Red; return $false
}
function Invoke-UnlockSSH {
  $py = Get-PythonCmd
  if(-not $py){ $py = Install-Python312 | Select-Object -Last 1 }
  if(-not $py){ Write-Log "Khong the tu dong cai Python >= 3.10! Vui long cai thu cong." Red; return $false }
  $sn = Read-Host "Nhap Serial Number (S/N) duoi day NR3053"; if([string]::IsNullOrWhiteSpace($sn)){ return $false }
  $defCfg = Join-Path $env:USERPROFILE "Downloads\config.bin"
  $hint = if(Test-Path $defCfg){ "Enter = $defCfg, hoac 'auto'" } else { "Enter de thu API, hoac dan duong dan config.bin" }
  $cfg = Read-Host "Duong dan config.bin ($hint)"
  if([string]::IsNullOrWhiteSpace($cfg) -and (Test-Path $defCfg)){ $cfg = $defCfg }
  if($cfg -eq "auto"){ $cfg = "" }
  & $py -m pip show requests *> $null; if($LASTEXITCODE -ne 0){ & $py -m pip install -r (Join-Path $ToolsDir "requirements.txt") | Out-Host }
  $a = @("-X","utf8",(Join-Path $ToolsDir "unlock_nr3053.py"),"--password",$sn)
  if(-not [string]::IsNullOrWhiteSpace($cfg)){ $a += @("--config-input",$cfg.Trim('"')) }
  & $py @a | Out-Host
  if($LASTEXITCODE -ne 0){ Write-Log "unlock_nr3053.py loi!" Red; return $false }
  Start-Sleep 8; return (LastBool (Wait-ForPort $StockIP 22 150))
}
function Invoke-BackupAndFlashFIP {
  Write-Host "Mat khau SSH sau unlock la: admin" -ForegroundColor Gray
  $mtd = & ssh @LegacySshOpts "root@$StockIP" "cat /proc/mtd" 2>&1
  if($LASTEXITCODE -ne 0){ Write-Log "Khong SSH duoc: $mtd" Red; return $false }
  Write-Host ($mtd -join "`n")
  if(-not ($mtd | Where-Object { $_ -match '"FIP"' })){ Write-Log "Khong thay FIP!" Red; return $false }
  $facL = $mtd | Where-Object { $_ -match '"Factory"' } | Select-Object -First 1
  if($facL){
    $fm = ($facL -split ":")[0].Trim()
    $dst = Join-Path $BackupDir ("NR3053_${fm}_Factory_{0}.bin" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
    & ssh @LegacySshOpts "root@$StockIP" "dd if=/dev/$fm of=/tmp/factory_backup.bin" | Out-Host
    & scp -O @LegacySshOpts "root@${StockIP}:/tmp/factory_backup.bin" "$dst" | Out-Host
    if((Test-Path $dst) -and ((Get-Item $dst).Length -eq 2097152)){ Write-Log "Backup Factory OK (2 MiB): $dst" Green; & ssh @LegacySshOpts "root@$StockIP" "rm -f /tmp/factory_backup.bin" | Out-Null }
    else { Write-Log "CANH BAO: Backup Factory sai kich thuoc!" Red; if((Read-Host "Go YES de tiep tuc") -ne "YES"){ return $false } }
  }
  & scp -O @LegacySshOpts (Join-Path $FirmwareDir $FipFile) "root@${StockIP}:/tmp/fip.bin" | Out-Host
  if($LASTEXITCODE -ne 0){ Write-Log "Upload FIP that bai!" Red; return $false }
  if((Read-Host "Go YES (viet hoa) de ghi U-Boot FIP va reboot (KHONG rut dien!)") -ne "YES"){ return $false }
  & ssh @LegacySshOpts "root@$StockIP" "mtd write /tmp/fip.bin FIP && sync && reboot" | Out-Host
  return $true
}
function Invoke-WebFailsafeGuide {
  $nic = Select-EthernetAdapter
  if(LastBool (Set-AdapterStaticIP $nic)){ Start-Sleep 5; Wait-ForPort $StockIP 80 90 | Out-Null }
  Write-Host "Chon Firmware update -> file: $FirmwareDir\$ItbFile -> Upload -> Update (~3 phut) -> Reboot normally." -ForegroundColor Green
  Start-Process "http://$StockIP/"; Start-Process "explorer.exe" $FirmwareDir
  Read-Host "Sau khi router vao ImmortalWrt, nhan Enter de tra ve DHCP..." | Out-Null
  Set-AdapterDHCP $nic
}
function Invoke-ChangeLanIP {
  $cur = Read-RouterIP (Get-DefaultRouterIP)
  $new = Read-Host "Nhap IP LAN moi (Enter = 192.168.2.1)"; if([string]::IsNullOrWhiteSpace($new)){ $new = "192.168.2.1" }
  $cmd = "uci -q delete network.lan.ipaddr; uci set network.lan.ipaddr='$new'; uci set network.lan.netmask='255.255.255.0'; uci -q delete dhcp.lan.ignore; uci commit network; uci commit dhcp; /etc/init.d/network restart; /etc/init.d/dnsmasq restart"
  & ssh @SshOpts "root@$cur" $cmd | Out-Host
  Write-Log "Da doi LAN sang $new! Rut/cam lai day LAN (hoac tat/bat Wi-Fi) de nhan IP moi." Green
}
function Invoke-Optimize {
  $ip = Read-RouterIP (Get-DefaultRouterIP)
  $s = Read-Host "SSID chung 2.4G+5G (Enter = GIU NGUYEN WiFi hien tai)"; $p = ""
  if([string]::IsNullOrWhiteSpace($s)){ $s = "KEEP" } else { $p = Read-Host "Mat khau WiFi (>=8 ky tu)"; if($p.Length -lt 8){ Write-Log "Mat khau phai >= 8 ky tu!" Red; return } }
  $d = Read-Host "SQM Download kbit/s (Enter=250000)"; if(!$d){ $d = "250000" }
  $u = Read-Host "SQM Upload kbit/s (Enter=300000)"; if(!$u){ $u = "300000" }
  & scp -O @SshOpts $OptScript "root@${ip}:/tmp/optimize_nr3053.sh" | Out-Host
  if($LASTEXITCODE -eq 0){
    $ss = $s.Replace("'","'`"'`"'"); $sp = $p.Replace("'","'`"'`"'")
    & ssh @SshOpts "root@$ip" "chmod +x /tmp/optimize_nr3053.sh && sh /tmp/optimize_nr3053.sh '$ss' '$sp' '$d' '$u'" | Out-Host
  }
}
while($true){
  Clear-Host
  Write-Host "=== SDMC NR3053 ALL-IN-ONE TOOL v2 (ImmortalWrt v2.5.3) ===" -ForegroundColor Cyan
  Write-Host "  [1] ROM goc -> Tron goi (Unlock SSH + Backup Factory + FIP + Web Failsafe)" -ForegroundColor Green
  Write-Host "  [2] Chi Unlock SSH tu ROM goc"
  Write-Host "  [3] Da co SSH -> Backup Factory + Ghi FIP + Web Failsafe"
  Write-Host "  [4] Doi IP LAN ImmortalWrt (192.168.1.1 -> 192.168.2.1)" -ForegroundColor Yellow
  Write-Host "  [5] Toi uu WiFi Roaming 802.11r/k/v + SQM/cake"
  Write-Host "  [6] Nang cap ImmortalWrt (sysupgrade)"
  Write-Host "  [7] Kiem tra SHA256 firmware"
  Write-Host "  [8] Doi IP card LAN PC (Tinh 192.168.1.254 <-> DHCP)"
  Write-Host "  [0] Thoat"
  switch(Read-Host "Chon [0-8]"){
    "1" { if((LastBool (Test-FirmwareChecksums)) -and (LastBool (Invoke-UnlockSSH)) -and (LastBool (Invoke-BackupAndFlashFIP))){ Invoke-WebFailsafeGuide }; Pause-Enter }
    "2" { Invoke-UnlockSSH | Out-Null; Pause-Enter }
    "3" { if((LastBool (Test-FirmwareChecksums)) -and (LastBool (Invoke-BackupAndFlashFIP))){ Invoke-WebFailsafeGuide }; Pause-Enter }
    "4" { Invoke-ChangeLanIP; Pause-Enter }
    "5" { Invoke-Optimize; Pause-Enter }
    "6" {
      if(LastBool (Test-FirmwareChecksums)){
        $ip = Read-RouterIP (Get-DefaultRouterIP)
        $k = Read-Host "Giu cau hinh? (Y/N [mac dinh Y])"
        $c = if($k -match '^[nN]'){"sysupgrade -n /tmp/sysupgrade.itb"}else{"sysupgrade /tmp/sysupgrade.itb"}
        & scp -O @SshOpts (Join-Path $FirmwareDir $ItbFile) "root@${ip}:/tmp/sysupgrade.itb" | Out-Host
        if($LASTEXITCODE -eq 0 -and (Read-Host "Go YES de chay $c") -eq "YES"){ & ssh @SshOpts "root@$ip" $c | Out-Host }
      }; Pause-Enter
    }
    "7" { Test-FirmwareChecksums | Out-Null; Pause-Enter }
    "8" { $n=Select-EthernetAdapter; $m=Read-Host "[1] Tinh $StaticPCIP/24 | [2] DHCP"; if($m -eq "1"){Set-AdapterStaticIP $n | Out-Null}elseif($m -eq "2"){Set-AdapterDHCP $n}; Pause-Enter }
    "0" { return }
  }
}