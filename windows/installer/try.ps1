# Installs it like a person would, updates it while it's running, and takes it off again.
# Not -Wait: that also waits for the app the installer opens.
function Run($what, $with) { $r = Start-Process $what $with -PassThru; if (!$r.WaitForExit(180000)) { "WRONG  $what never finished"; $script:bad++; $r.Kill() } }
$bad = 0; function Is($what, $ok) { if ($ok) { "  ok   $what" } else { "WRONG  $what"; $script:bad++ } }
$app = "$env:LOCALAPPDATA\Programs\iMutter"; $data = "$env:LOCALAPPDATA\iMutter"; $setup = "$pwd\out\iMutter-Setup.exe"
Run $setup '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
Is "installs" (Test-Path "$app\iMutter.exe"); Is "is in the Start menu" (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\iMutter.lnk"); Is "brings its engine" (Test-Path "$app\engine\llama-server.exe"); Is "doesn't open by itself" (!(Get-Process iMutter -ErrorAction SilentlyContinue))
Start-Process "$app\iMutter.exe"; Start-Sleep 8
$p = Get-Process iMutter -ErrorAction SilentlyContinue; Is "opens" ($p -ne $null); Is "shows the setup window" ($p.MainWindowTitle -eq 'Set up iMutter'); "       $($p.MainWindowTitle), $([math]::Round($p.PrivateMemorySize64 / 1MB)) MB"
Start-Process "$app\iMutter.exe"; Start-Sleep 3; Is "only one at a time" (@(Get-Process iMutter -ErrorAction SilentlyContinue).Count -eq 1)
Run $setup '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /REOPEN=1'; Start-Sleep 6
$n = Get-Process iMutter -ErrorAction SilentlyContinue; Is "updates while it's open, and opens again" ($n -ne $null -and $n.Id -ne $p.Id)
New-Item -ItemType Directory -Force "$data\Models\Speech" | Out-Null; "x" | Out-File "$data\Models\Speech\x.txt"; if (!(Test-Path "$data\settings.json")) { "{}" | Out-File "$data\settings.json" }
Run "$app\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'; Start-Sleep 5
Is "uninstalls" (!(Test-Path "$app\iMutter.exe")); Is "closes first" (!(Get-Process iMutter -ErrorAction SilentlyContinue)); Is "takes its models away" (!(Test-Path "$data\Models")); Is "keeps the settings" (Test-Path "$data\settings.json")
Is "doesn't try to start with Windows any more" (!((Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Run).iMutter))
if (Test-Path "$data\problems.txt") { "PROBLEMS:"; Get-Content "$data\problems.txt"; $bad++ }
exit [int]($bad -gt 0)
