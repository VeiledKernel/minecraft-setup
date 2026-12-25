# Minecraft setup: checks what this PC already has, then installs only what is missing.
# Run it through install.bat, backup.bat or remove.bat.
param(
  [ValidateSet('install', 'backup', 'remove')][string]$Action = 'install',
  [string]$Dir = (Join-Path $env:USERPROFILE 'Games\PrismLauncher'),   # used when Prism has to be added
  [string]$Source,     # backup only: the instance folder to save
  [switch]$OwnCopy,    # install only: add a separate Prism even if the PC already has one
  [switch]$NoLaunch,   # install only: don't open Prism at the end
  [switch]$Yes         # remove only: skip the question
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# The MinGW build is used because it needs no Visual C++ runtime on the PC.
$PrismUrl  = 'https://github.com/PrismLauncher/PrismLauncher/releases/download/12.0.0/PrismLauncher-Windows-MinGW-w64-Portable-12.0.0.zip'
$PrismHash = '5bbcca31731ec5e267e8492899f51f983b4ee2ba79e220d1ba467c651073e593'
$PrismSize = 24776780
$Instance  = 'My Minecraft 1.21.1'
$Pack      = Join-Path $PSScriptRoot 'my-minecraft.mrpack'
$Waypoints = Join-Path $PSScriptRoot 'PRIVATE-my-waypoints.zip'
$Marker    = 'created-by-minecraft-setup.txt'
$Shortcut  = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Minecraft (Prism).lnk'
$Folders   = 'mods', 'resourcepacks', 'shaderpacks'

# ---------- small helpers ----------
function Stop-Setup($Message) { Write-Host "`n$Message" -ForegroundColor Red; exit 1 }
function Write-Text($Path, $Text) { [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false))) }
function Write-Row($Mark, $Text) {
  Write-Host ("  [{0,-4}] " -f $Mark) -NoNewline -ForegroundColor @{ ok = 'Green'; have = 'Green'; add = 'Yellow'; '!' = 'Red' }[$Mark]
  Write-Host $Text
}
function Read-ZipText($Zip, $Name) {
  $e = $Zip.GetEntry($Name); if (-not $e) { return $null }
  $r = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $r.ReadToEnd() } finally { $r.Dispose() }
}
function Test-Hash($Path, $Algorithm, $Hash) { (Test-Path -LiteralPath $Path) -and (Get-FileHash -LiteralPath $Path -Algorithm $Algorithm).Hash -eq $Hash }
# Turns a path from the pack into a full path, refusing anything outside the game folder.
function Resolve-Inside($Root, $Relative) {
  $full = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
  if (-not $full.StartsWith([IO.Path]::GetFullPath($Root).TrimEnd('\') + '\', 'OrdinalIgnoreCase')) { Stop-Setup "Unsafe path: $Relative" }
  $full
}
# Copies files out of a ZIP without ever overwriting what is already there.
function Expand-Missing($Zip, $Prefix, $Root) {
  $n = 0
  foreach ($e in $Zip.Entries | Where-Object { $_.Name -and $_.FullName.StartsWith($Prefix) }) {
    $dest = Resolve-Inside $Root $e.FullName.Substring($Prefix.Length)
    if (Test-Path -LiteralPath $dest) { continue }
    $null = New-Item -ItemType Directory -Force (Split-Path $dest)
    [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest); $n++
  }
  $n
}
# True if this Prism, or a Minecraft started from one of these folders, is running.
function Test-InUse($Exe, $Paths) {
  foreach ($p in Get-CimInstance Win32_Process -Filter "Name='prismlauncher.exe' OR Name='javaw.exe' OR Name='java.exe'") {
    if ($Exe -and $p.ExecutablePath -eq $Exe) { return $true }
    $text = "$($p.ExecutablePath) $($p.CommandLine)".Replace('/', '\')
    foreach ($f in $Paths) { if ($text.IndexOf($f.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true } }
  }
  $false
}
# Gives Minecraft roughly a third of the PC's memory (in MB), leaving the rest for Windows.
function Get-MemoryLimit($TotalGB) { if ($TotalGB -ge 15) { 5120 } elseif ($TotalGB -ge 11) { 4096 } elseif ($TotalGB -ge 7) { 3072 } else { 2048 } }

# ---------- finding what the PC has ----------
function Get-PrismInfo($Exe, $Own) {
  $home_ = Split-Path $Exe
  $data = if (Test-Path -LiteralPath "$home_\portable.txt") { $home_ } else { Join-Path $env:APPDATA 'PrismLauncher' }
  $where = 'instances'
  if (Test-Path -LiteralPath "$data\prismlauncher.cfg") {
    $line = Get-Content -LiteralPath "$data\prismlauncher.cfg" | Where-Object { $_ -match '^InstanceDir=(.+)$' } | Select-Object -First 1
    if ($line) { $where = $line.Substring(12).Trim('"') -replace '\\\\', '\' }
  }
  if (-not [IO.Path]::IsPathRooted($where)) { $where = Join-Path $data $where }
  $ver = try { [version](Get-Item -LiteralPath $Exe).VersionInfo.FileVersion } catch { [version]'0.0' }
  [pscustomobject]@{ Exe = $Exe; Data = $data; Instances = $where; Own = $Own; Version = $ver }
}
# A Prism already on the PC, plus the reason if it can't be used.
function Find-InstalledPrism {
  foreach ($r in "$env:LOCALAPPDATA\Programs", $env:ProgramFiles) {
    $exe = "$r\PrismLauncher\prismlauncher.exe"
    if (-not (Test-Path -LiteralPath $exe)) { continue }
    $p = Get-PrismInfo $exe $false
    $why = if ($p.Version -lt [version]'9.0') { 'too old' }
      elseif (-not (Test-Path -LiteralPath "$r\PrismLauncher\libstdc++-6.dll") -and
        @('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll' | Where-Object { -not (Test-Path -LiteralPath "$env:SystemRoot\System32\$_") }).Count) { 'missing the Visual C++ runtime' }
    $p | Add-Member NoteProperty Problem $why
    return $p
  }
}
function Get-InstanceRoots {
  $found = Find-InstalledPrism
  @((Join-Path $Dir 'instances'), (Join-Path $env:APPDATA 'PrismLauncher\instances'), $found.Instances) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Sort-Object -Unique
}
function Find-Java21($Data) {
  foreach ($r in "$Data\java", "$env:ProgramFiles\Java", "$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Microsoft", "$env:ProgramFiles\Zulu") {
    if (-not (Test-Path -LiteralPath $r)) { continue }
    foreach ($j in Get-ChildItem -LiteralPath $r -Directory) {
      if ((Test-Path -LiteralPath "$($j.FullName)\bin\javaw.exe") -and (Test-Path -LiteralPath "$($j.FullName)\release") -and
        (Select-String -LiteralPath "$($j.FullName)\release" -Pattern '^JAVA_VERSION="21' -Quiet)) { return $j.FullName }
    }
  }
}
# Marks every file: already in place, copyable from another Minecraft on this PC, or to download.
function Set-FileStatus($Items) {
  $bySize = @{}
  $places = @(Get-InstanceRoots | ForEach-Object { Get-ChildItem -LiteralPath $_ -Directory } | ForEach-Object { "$($_.FullName)\minecraft", "$($_.FullName)\.minecraft" }) + "$env:APPDATA\.minecraft"
  foreach ($p in $places) { foreach ($f in $Folders) {
    if (Test-Path -LiteralPath "$p\$f") { Get-ChildItem -LiteralPath "$p\$f" -File | ForEach-Object { $bySize[$_.Length] = @($bySize[$_.Length]) + $_.FullName } }
  } }
  foreach ($i in $Items) {
    $state = 'get'; $from = $null
    if (Test-Hash $i.Dest $i.Algorithm $i.Hash) { $state = 'have' } else {
      foreach ($c in $bySize[[long]$i.Size] | Where-Object { $_ }) { if (Test-Hash $c $i.Algorithm $i.Hash) { $state = 'copy'; $from = $c; break } }
    }
    $i | Add-Member -Force NoteProperty State $state; $i | Add-Member -Force NoteProperty From $from
  }
}

# ---------- downloading ----------
# Downloads one file, checks its hash, and only then puts it in place.
$Download = {
  param($Url, $Dest, $Algorithm, $Hash)
  function Test-Good($p) { (Test-Path -LiteralPath $p) -and (Get-FileHash -LiteralPath $p -Algorithm $Algorithm).Hash -eq $Hash }
  $null = New-Item -ItemType Directory -Force (Split-Path $Dest)
  $part = "$Dest.part"
  for ($try = 1; $try -le 5; $try++) {
    # A download stuck below 1 KB/s for 30 seconds is dropped and resumed on the next try.
    & curl.exe -fsSL --retry 2 --connect-timeout 20 --speed-limit 1024 --speed-time 30 -C - -o $part $Url 2>$null
    if (Test-Good $part) { Move-Item -LiteralPath $part -Destination $Dest -Force; return 'new' }
    # A complete but wrong file (0), or one the server can't resume (22, 33, 36), is
    # thrown away so the next try starts fresh; an unfinished one is resumed.
    if ($LASTEXITCODE -in 0, 22, 33, 36 -and (Test-Path -LiteralPath $part)) { Remove-Item -LiteralPath $part -Force }
  }
  'fail'
}
# Runs downloads four at a time with one live progress line. Returns the names that failed.
function Invoke-Downloads($Items) {
  $total = ($Items | Measure-Object Size -Sum).Sum
  $live = -not [Console]::IsOutputRedirected
  $pool = [runspacefactory]::CreateRunspacePool(1, 4); $pool.Open()
  foreach ($i in $Items) {
    $p = [powershell]::Create(); $p.RunspacePool = $pool
    $null = $p.AddScript($Download).AddArgument($i.Url).AddArgument($i.Dest).AddArgument($i.Algorithm).AddArgument($i.Hash)
    $i | Add-Member -Force NoteProperty P $p; $i | Add-Member -Force NoteProperty Result $null
    $i | Add-Member -Force NoteProperty H $p.BeginInvoke()
  }
  $clock = [Diagnostics.Stopwatch]::StartNew(); $start = $null
  do {
    Start-Sleep -Milliseconds 400
    $bytes = 0
    foreach ($i in $Items) {
      if ($null -eq $i.Result -and $i.H.IsCompleted) { $i.Result = try { "$($i.P.EndInvoke($i.H))" } catch { 'fail' }; $i.P.Dispose() }
      if ($i.Result) { $bytes += $i.Size }
      elseif ([IO.File]::Exists("$($i.Dest).part")) {
        try { $s = [IO.File]::Open("$($i.Dest).part", 'Open', 'Read', 'ReadWrite, Delete'); $bytes += [math]::Min($s.Length, $i.Size); $s.Dispose() } catch { }
      }
    }
    if ($null -eq $start -and $clock.ElapsedMilliseconds -gt 1500) { $start = $bytes; $clock.Restart() }
    if ($live) {
      $rate = if ($null -ne $start -and $clock.Elapsed.TotalSeconds -gt 1) { ($bytes - $start) / $clock.Elapsed.TotalSeconds } else { 0 }
      $eta = if ($rate -gt 1024) { $left = ($total - $bytes) / $rate; if ($left -ge 90) { ", about $([math]::Ceiling($left / 60)) min left" } else { ', under 2 min left' } } else { '' }
      Write-Host ("`r  {0,3:N0}%  {1:N1} of {2:N1} MB{3}" -f (100 * $bytes / $total), ($bytes / 1MB), ($total / 1MB), $eta).PadRight(70) -NoNewline
    }
  } while (@($Items | Where-Object { $null -eq $_.Result }).Count)
  $pool.Close()
  if ($live) { Write-Host '' }
  @($Items | Where-Object Result -eq 'fail' | ForEach-Object { $_.Name })
}

# ---------- install ----------
function Install-Setup {
  if (-not (Test-Path -LiteralPath $Pack)) { Stop-Setup 'my-minecraft.mrpack is missing. Extract the whole ZIP first, then run install.bat again.' }
  $z = [IO.Compression.ZipFile]::OpenRead($Pack)
  try {
    $index = Read-ZipText $z 'modrinth.index.json' | ConvertFrom-Json
    $mc = $index.dependencies.minecraft

    Write-Host "Checking this PC`n"
    if (-not [Environment]::Is64BitOperatingSystem -or -not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { Write-Row '!' 'Windows'; Stop-Setup 'This needs 64-bit Windows 10 or 11.' }
    $ram = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB; $mem = Get-MemoryLimit $ram
    Write-Row 'ok' "$((Get-CimInstance Win32_OperatingSystem).Caption -replace '^Microsoft ', ''), 64-bit"
    Write-Row $(if ($ram -ge 7) { 'ok' } else { '!' }) ("Memory: {0:N0} GB, Minecraft may use {1:N0} MB{2}" -f $ram, $mem, $(if ($ram -lt 7) { ' (low, expect lag with shaders)' }))

    # Prism: this installer's own copy, then one already on the PC, then a new one.
    $exe = Join-Path $Dir 'prismlauncher.exe'; $needPrism = $false
    $made = Test-Path -LiteralPath (Join-Path $Dir $Marker); $other = Find-InstalledPrism
    if ($made -and (Test-Path -LiteralPath $exe)) { $prism = Get-PrismInfo $exe $true; Write-Row 'have' "Prism Launcher $($prism.Version.ToString(3)), added earlier by this installer" }
    elseif ($other -and -not $other.Problem -and -not $OwnCopy -and -not $made) { $prism = $other; Write-Row 'have' "Prism Launcher $($prism.Version.ToString(3)), already on this PC" }
    else {
      $needPrism = $true
      $prism = [pscustomobject]@{ Exe = $exe; Data = $Dir; Instances = Join-Path $Dir 'instances'; Own = $true; Version = $null }
      Write-Row 'add' "Prism Launcher$(if ($other.Problem) { " (the one on this PC is $($other.Problem))" })"
    }
    if ($prism.Own -and -not $made -and (Test-Path -LiteralPath $Dir) -and (Get-ChildItem -LiteralPath $Dir -Force | Select-Object -First 1)) {
      Stop-Setup "$Dir already has other files in it, so nothing was changed. Rename or move that folder, then run this again."
    }
    $inst = Join-Path $prism.Instances $Instance; $game = Join-Path $inst 'minecraft'
    if ((Test-Path -LiteralPath $inst) -and -not (Test-Path -LiteralPath (Join-Path $inst $Marker)) -and -not $made) {
      Stop-Setup "Prism already has an instance named `"$Instance`" that this installer did not make, so nothing was changed. Rename it in Prism, then run this again."
    }

    $java = Find-Java21 $prism.Data
    $client = Test-Path -LiteralPath "$($prism.Data)\libraries\com\mojang\minecraft\$mc\minecraft-$mc-client.jar"
    Write-Row $(if ($java) { 'have' } else { 'add' }) "Java 21$(if (-not $java) { ', Prism adds it on the first launch' })"
    Write-Row $(if ($client) { 'have' } else { 'add' }) "Minecraft $mc$(if (-not $client) { ', Prism adds it on the first launch' })"

    $items = @(foreach ($f in $index.files) {
      if (([uri]$f.downloads[0]).Scheme -ne 'https' -or ([uri]$f.downloads[0]).Host -ne 'cdn.modrinth.com') { Stop-Setup "Unexpected download address for $($f.path)" }
      [pscustomobject]@{ Name = Split-Path $f.path -Leaf; Url = $f.downloads[0]; Dest = Resolve-Inside $game $f.path; Algorithm = 'SHA512'; Hash = $f.hashes.sha512; Size = $f.fileSize }
    })
    Set-FileStatus $items
    $copy = @($items | Where-Object State -eq 'copy'); $get = @($items | Where-Object State -eq 'get'); $have = $items.Count - $copy.Count - $get.Count
    if ($have) { Write-Row 'have' "$have of $($items.Count) mods and packs, already in place" }
    if ($copy) { Write-Row 'have' "$($copy.Count) of $($items.Count) mods and packs, copied from another Minecraft on this PC" }
    if ($get) { Write-Row 'add' "$($get.Count) of $($items.Count) mods and packs" }

    $work = Join-Path $Dir '_setup'; $zip = Join-Path $work 'prism.zip'
    if ($needPrism -and -not (Test-Hash $zip 'SHA256' $PrismHash)) {
      $get = @([pscustomobject]@{ Name = 'Prism Launcher'; Url = $PrismUrl; Dest = $zip; Algorithm = 'SHA256'; Hash = $PrismHash; Size = $PrismSize }) + $get
    }
    $size = ($get | Measure-Object Size -Sum).Sum / 1MB
    $need = ($size * 2 + ($copy | Measure-Object Size -Sum).Sum / 1MB + $(if (-not $client) { 1200 }) + 200) / 1024
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($inst)))).AvailableFreeSpace / 1GB
    if ($free -lt $need) { Write-Row '!' ('Disk space: {0:N1} GB free' -f $free); Stop-Setup ('Not enough space: about {0:N1} GB is needed.' -f $need) }
    Write-Row 'ok' ('Disk space: {0:N0} GB free, about {1:N1} GB needed' -f $free, $need)
    if ($get) {
      $null = & curl.exe -sI --max-time 15 https://cdn.modrinth.com 2>$null
      if ($LASTEXITCODE) { Write-Row '!' 'Internet: not reachable'; Stop-Setup 'Check the internet connection, then run install.bat again. Nothing was changed.' }
      Write-Row 'ok' 'Internet: working'
    }
    if (Test-InUse $prism.Exe @($prism.Data, $prism.Instances)) {
      Stop-Setup 'Close Minecraft and Prism Launcher first, then run install.bat again. Nothing was changed.'
    }

    # From here on the PC is changed.
    if ($prism.Own) { $null = New-Item -ItemType Directory -Force $Dir; Write-Text (Join-Path $Dir $Marker) "Made by minecraft-setup. remove.bat deletes this whole folder.`r`n" }
    $null = New-Item -ItemType Directory -Force $game
    Write-Text (Join-Path $inst $Marker) "Made by minecraft-setup. remove.bat deletes this instance.`r`n"

    Write-Host ''
    if ($get) {
      Write-Host ('Downloading {0:N0} MB' -f [math]::Max(1, $size))
      $failed = @(Invoke-Downloads $get)
      if ($failed.Count -eq $get.Count) { Stop-Setup 'Nothing could be downloaded. Check the internet connection, then run install.bat again.' }
      if ($failed) { Stop-Setup "Not finished. These did not download: $($failed -join ', ')`nRun install.bat again; it continues where it stopped." }
    } else { Write-Host 'Nothing to download' }

    Write-Host 'Setting up'
    foreach ($i in $copy) { $null = New-Item -ItemType Directory -Force (Split-Path $i.Dest); Copy-Item -LiteralPath $i.From -Destination $i.Dest -Force }
    if ($needPrism) {
      $un = Join-Path $work 'prism'
      if (Test-Path -LiteralPath $un) { Remove-Item -LiteralPath $un -Recurse -Force }
      [IO.Compression.ZipFile]::ExtractToDirectory($zip, $un)
      $found = Get-ChildItem -LiteralPath $un -Recurse -Filter prismlauncher.exe | Select-Object -First 1
      if (-not $found) { Stop-Setup 'The Prism Launcher download was not in the expected format.' }
      Get-ChildItem -LiteralPath $found.DirectoryName -Force | Copy-Item -Destination $Dir -Recurse -Force
      Remove-Item -LiteralPath $work -Recurse -Force
      # Portable mode keeps everything, including the login, inside this one folder.
      if (-not (Test-Path -LiteralPath "$Dir\portable.txt")) { Write-Text "$Dir\portable.txt" '' }
      if (-not (Test-Path -LiteralPath "$Dir\prismlauncher.cfg")) {
        Write-Text "$Dir\prismlauncher.cfg" "[General]`r`nLanguage=en_US`r`nApplicationTheme=dark`r`nIconTheme=flat_white`r`nAutomaticJavaDownload=true`r`nAutomaticJavaSwitch=true`r`nMaxMemAlloc=$mem`r`nMinMemAlloc=1024`r`n"
      }
    }

    # Mods this installer added earlier that are no longer in the pack would clash with newer versions.
    $listFile = Join-Path $inst 'setup-files.txt'
    if (Test-Path -LiteralPath $listFile) {
      foreach ($old in [IO.File]::ReadAllLines($listFile) | Where-Object { $_ -and $_ -notin $index.files.path }) {
        $p = Resolve-Inside $game $old
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Write-Host "  removed old version: $(Split-Path $old -Leaf)" }
      }
    }
    Write-Text $listFile (($index.files.path -join "`r`n") + "`r`n")
    Write-Host "  $(Expand-Missing $z 'overrides/' $game) settings files restored"
  } finally { $z.Dispose() }

  if (Test-Path -LiteralPath $Waypoints) {
    $w = [IO.Compression.ZipFile]::OpenRead($Waypoints)
    try { Write-Host "  $(Expand-Missing $w 'minimap/' (Join-Path $game 'xaero\minimap')) waypoint files restored" } finally { $w.Dispose() }
  }
  if (-not (Test-Path -LiteralPath "$inst\mmc-pack.json")) {
    Write-Text "$inst\mmc-pack.json" (@{ formatVersion = 1; components = @(
          @{ uid = 'net.minecraft'; version = $mc; important = $true },
          @{ uid = 'net.neoforged'; version = $index.dependencies.neoforge }) } | ConvertTo-Json -Depth 4)
  }
  if (-not (Test-Path -LiteralPath "$inst\instance.cfg")) {
    Write-Text "$inst\instance.cfg" "[General]`r`nConfigVersion=1.3`r`nInstanceType=OneSix`r`nname=$Instance`r`niconKey=default`r`nOverrideMemory=true`r`nMaxMemAlloc=$mem`r`nMinMemAlloc=1024`r`n"
  }
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut); $l.TargetPath = $prism.Exe; $l.WorkingDirectory = Split-Path $prism.Exe; $l.Save()
  Write-Host "`nDone. In Prism: sign in if asked, pick `"$Instance`" and press Launch." -ForegroundColor Green
  if (-not $client) { Write-Host 'The first launch also downloads Minecraft itself, so it takes a while.' }
  Write-Host 'Shared PC? Run remove.bat before you leave.'
  if (-not $NoLaunch) { Start-Process -FilePath $prism.Exe -WorkingDirectory (Split-Path $prism.Exe) }
}

# ---------- backup ----------
function Backup-Setup {
  if ($Source) { $pick = Get-Item -LiteralPath $Source } else {
    # The instance whose settings changed most recently, from this setup or a normal Prism install.
    $pick = Get-InstanceRoots | ForEach-Object { Get-ChildItem -LiteralPath $_ -Directory } | Where-Object { Test-Path -LiteralPath "$($_.FullName)\minecraft\options.txt" } |
      Sort-Object { (Get-Item -LiteralPath "$($_.FullName)\minecraft\options.txt").LastWriteTime } -Descending | Select-Object -First 1
  }
  if (-not $pick) { Stop-Setup 'No Minecraft setup was found to back up. Play it at least once first.' }
  $game = Join-Path $pick.FullName 'minecraft'
  Write-Host "Saving: $($pick.FullName)"
  if (Get-Process javaw -ErrorAction SilentlyContinue) { Write-Host '  Minecraft is open. Close it first if you want your latest settings saved.' -ForegroundColor Yellow }
  $parts = (Get-Content -LiteralPath "$($pick.FullName)\mmc-pack.json" -Raw | ConvertFrom-Json).components
  $mc = ($parts | Where-Object uid -eq 'net.minecraft').version; $neo = ($parts | Where-Object uid -eq 'net.neoforged').version
  if (-not $mc -or -not $neo) { Stop-Setup 'This backup only supports Minecraft with NeoForge.' }

  $files = @(foreach ($d in $Folders) {
    if (Test-Path -LiteralPath "$game\$d") { Get-ChildItem -LiteralPath "$game\$d" -File | Where-Object { $_.Extension -in '.jar', '.zip' } | ForEach-Object {
      [pscustomobject]@{ Path = "$d/$($_.Name)"; Size = $_.Length
        Sha1 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA1).Hash.ToLower(); Sha512 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA512).Hash.ToLower() } } }
  })
  if (-not $files) { Stop-Setup 'No mods were found, so the old backup was left alone.' }
  try {
    $known = Invoke-RestMethod 'https://api.modrinth.com/v2/version_files' -Method Post -ContentType 'application/json' -UserAgent 'minecraft-setup/2.0' -TimeoutSec 30 `
      -Body (@{ hashes = @($files.Sha512); algorithm = 'sha512' } | ConvertTo-Json -Compress)
  } catch { Stop-Setup 'Could not reach Modrinth, so the old backup was left alone. Check the internet connection and try again.' }
  $unknown = @(); $index = @(foreach ($f in $files) {
    $m = @($known.($f.Sha512).files | Where-Object { $_.hashes.sha512 -eq $f.Sha512 -and ([uri]$_.url).Host -eq 'cdn.modrinth.com' })[0]
    if (-not $m) { $unknown += $f.Path; continue }
    [ordered]@{ path = $f.Path; hashes = [ordered]@{ sha1 = $f.Sha1; sha512 = $f.Sha512 }
      env = [ordered]@{ client = 'required'; server = 'unsupported' }; downloads = @($m.url); fileSize = $f.Size }
  })
  if (-not $index) { Stop-Setup 'None of the mods are on Modrinth, so the old backup was left alone.' }

  # Left out on purpose: logs, chat, command history, map data and files tied to one PC.
  $skip = 'sodium-fingerprint.json', 'etf_warnings.json', 'xaeropatreon.txt', 'iris-excluded.json'
  $over = @('options.txt', 'servers.dat' | ForEach-Object { "$game\$_" } | Where-Object { Test-Path -LiteralPath $_ } | Get-Item)
  if (Test-Path -LiteralPath "$game\config") { $over += Get-ChildItem -LiteralPath "$game\config" -Recurse -File | Where-Object { $_.Name -notin $skip } }
  if (Test-Path -LiteralPath "$game\shaderpacks") { $over += Get-ChildItem -LiteralPath "$game\shaderpacks" -File -Filter *.txt }

  # Written to a temporary file first, so a failed backup never damages the old one.
  $tmp = "$Pack.new"; if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
  $zip = [IO.Compression.ZipFile]::Open($tmp, 'Create')
  try {
    $w = New-Object IO.StreamWriter($zip.CreateEntry('modrinth.index.json').Open(), (New-Object Text.UTF8Encoding($false)))
    $w.Write(([ordered]@{ formatVersion = 1; game = 'minecraft'; versionId = (Get-Date -Format 'yyyy.MM.dd'); name = "My Minecraft $mc"
          summary = 'Personal client setup: mods, resource packs, shaders and settings.'; files = $index
          dependencies = [ordered]@{ minecraft = $mc; neoforge = $neo } } | ConvertTo-Json -Depth 8)); $w.Dispose()
    foreach ($f in $over) { $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, 'overrides/' + $f.FullName.Substring($game.Length + 1).Replace('\', '/')) }
  } finally { $zip.Dispose() }
  Move-Item -LiteralPath $tmp -Destination $Pack -Force
  Write-Host "  my-minecraft.mrpack: $(@($index).Count) mods and packs, $($over.Count) settings files"

  $way = Join-Path $game 'xaero\minimap'
  $points = @(if (Test-Path -LiteralPath $way) { Get-ChildItem -LiteralPath $way -Recurse -File })
  if ($points) {
    if (Test-Path -LiteralPath $Waypoints) { Remove-Item -LiteralPath $Waypoints -Force }
    $zip = [IO.Compression.ZipFile]::Open($Waypoints, 'Create')
    try { foreach ($f in $points) { $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, 'minimap/' + $f.FullName.Substring($way.Length + 1).Replace('\', '/')) } } finally { $zip.Dispose() }
    Write-Host '  PRIVATE-my-waypoints.zip: your minimap waypoints'
  }
  if ($unknown) { Write-Host "`nNot saved, because they are not on Modrinth: $($unknown -join ', ')`nKeep your own copy of these." -ForegroundColor Yellow }
  $risky = @($over | Where-Object { [IO.File]::ReadAllText($_.FullName) -match '(?i)"?(access_?token|password|secret|api_?key)"?\s*[:=]\s*"?[^\s",}]{6,}' })
  if ($risky) { Write-Host "`nCheck these before uploading, they may hold a password or key: $($risky.Name -join ', ')" -ForegroundColor Yellow }
  Write-Host "`nDone. Upload my-minecraft.mrpack to GitHub to replace the old one." -ForegroundColor Green
  if (Test-Path -LiteralPath $Waypoints) { Write-Host 'Do NOT upload PRIVATE-my-waypoints.zip: it shows where your bases are. Keep it on a USB drive or in your own cloud storage.' -ForegroundColor Yellow }
}

# ---------- remove ----------
function Remove-Setup {
  # Only ever deletes folders that carry this installer's marker file.
  $targets = @()
  if (Test-Path -LiteralPath (Join-Path $Dir $Marker)) { $targets += [pscustomobject]@{ Path = (Resolve-Path -LiteralPath $Dir).ProviderPath.TrimEnd('\'); Whole = $true } }
  $inPrism = @(Get-InstanceRoots | ForEach-Object { Join-Path $_ $Instance } | Where-Object { Test-Path -LiteralPath (Join-Path $_ $Marker) })
  foreach ($i in $inPrism) { if (-not ($targets | Where-Object { $i -like "$($_.Path)\*" })) { $targets += [pscustomobject]@{ Path = $i; Whole = $false } } }
  if (-not $targets) { Write-Host 'Nothing to remove: no Minecraft setup made by this installer was found.'; return }
  $shared = if ($targets | Where-Object { -not $_.Whole }) { (Find-InstalledPrism).Exe }
  if (Test-InUse $shared $targets.Path) {
    Stop-Setup 'Close Minecraft and Prism Launcher first, then run this again. Nothing was deleted.'
  }
  Write-Host 'This permanently deletes:'
  foreach ($t in $targets) {
    $games = if ($t.Whole) { Get-ChildItem -LiteralPath "$($t.Path)\instances" -Directory -ErrorAction SilentlyContinue | ForEach-Object { "$($_.FullName)\minecraft" } } else { "$($t.Path)\minecraft" }
    $worlds = @($games | ForEach-Object { Get-ChildItem -LiteralPath "$_\saves" -Directory -ErrorAction SilentlyContinue }).Count
    $shots = @($games | ForEach-Object { Get-ChildItem -LiteralPath "$_\screenshots" -File -ErrorAction SilentlyContinue }).Count
    Write-Host "  $($t.Path)"
    Write-Host "    $(if ($t.Whole) { 'Prism Launcher, your mods and your saved login' } else { 'your mods and settings; this PC''s own Prism stays' }), $worlds single-player worlds, $shots screenshots"
  }
  Write-Host 'Run backup.bat first if you changed any mods, settings or waypoints.'
  if (-not $Yes -and (Read-Host "`nType YES to delete") -cne 'YES') { Write-Host 'Cancelled. Nothing was deleted.'; return }
  foreach ($t in $targets) { Remove-Item -LiteralPath $t.Path -Recurse -Force }
  if (Test-Path -LiteralPath $Shortcut) {
    # Only the shortcut this installer made, not one that opens something else.
    $to = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut).TargetPath
    if ($to -eq $shared -or ($targets | Where-Object { $to -like "$($_.Path)\*" })) { Remove-Item -LiteralPath $Shortcut -Force }
  }
  Write-Host "`nRemoved." -ForegroundColor Green
  if ($targets | Where-Object { -not $_.Whole }) {
    Write-Host 'Your login is still saved in this PC''s Prism. To remove it: open Prism, click the account menu at the top right, choose Manage Accounts, select yours and click Remove.' -ForegroundColor Yellow
  }
}

switch ($Action) { 'install' { Install-Setup } 'backup' { Backup-Setup } 'remove' { Remove-Setup } }
