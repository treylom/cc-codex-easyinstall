# Tofukyung 강의용 — 윈도우 종합 설치 부트스트랩
# 설치.bat 가 관리자 권한으로 이 파일을 호출한다. 직접 실행도 가능:
#   powershell -ExecutionPolicy Bypass -File bootstrap.ps1
#
# 흐름:
#   [Phase 1] WSL2 + 우분투 설치 (없을 때만) → 재부팅 후 자동재개 등록 → 재부팅
#   [Phase 2] (재부팅 후 자동) 우분투 준비 대기 → WSL 안에서 setup-wsl-lecture.sh 자동 실행
#
# (A) WSL 통일 환경. 재경님 2026-06-22 승인 설계(60-windows-installer-comprehensive-spec.md).

param(
    [int]$Phase = 1,
    [string]$Distro = "Ubuntu",
    [string]$KitHome = "C:\tofukyung-lecture",
    [switch]$Relocated   # 0번(옮겨 이어 가기)이 새 자리에서 부른 창 — 잠금은 부른 창이 쥐고 있다
)

# 콘솔 한글(UTF-8) 출력 — PowerShell 5.1 한국어 Windows mojibake 방지
try { chcp 65001 > $null; [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$ErrorActionPreference = "Stop"
# 오류로 멈추면 창이 바로 닫히지 않게 — 어디서 멈췄는지 화면에 남긴다
trap { Write-Host ""; Write-Host "  [오류] $($_.Exception.Message)"; Read-Host "`n창을 닫으려면 Enter"; exit 1 }
# 설치가 끝난 뒤 이 창의 끝 줄 — «다음 할 일»은 바로 위 우분투 쪽 완료 화면(setup-wsl-lecture.sh) 한 곳에만 적는다
$NextStep = "바로 위에 나온 «다음 할 일»을 따라 하세요."
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$TaskName  = "Tofukyung-Lecture-Install-Resume"

function Say($msg)  { Write-Host "  $msg" }
function Head($msg) { Write-Host ""; Write-Host "=== $msg ===" }

# ── 두 번 실행 막기(12-02 3회차: 옮기기 화면이 길어 설치.bat 이 한 번 더 눌림) ──
# 이름 붙은 잠금 = 이 창이 끝나면 윈도우가 저절로 풀어 준다(오류로 끝나도 다음 실행이 안 막힘).
# 0번 옮겨 이어 가기는 새 PowerShell 을 띄워 끝날 때까지 기다린다 → 잠금은 처음 창이 쥐고, 이어 받은 창(-Relocated)은 다시 잡지 않는다.
$LockFile = Join-Path $KitHome ".installing"
$script:HoldLock = $false
function Enter-InstallLock {
    $busy = $false
    try {
        $script:InstallMutex = New-Object System.Threading.Mutex($false, "Local\TofukyungLectureInstall")
        try { $script:HoldLock = $script:InstallMutex.WaitOne(0) }
        catch {
            # 앞 창이 풀지 않고 꺼졌으면(창 닫기 등) 잠금은 «버려진» 상태로 넘어온다 → 이 창이 쥔 것으로 본다
            $x = $_.Exception; while ($x -and -not ($x -is [System.Threading.AbandonedMutexException])) { $x = $x.InnerException }
            $script:HoldLock = [bool]$x
        }
        $busy = -not $script:HoldLock
    } catch {
        # 다른 관리자 창이 쥔 잠금은 권한이 달라 안 열릴 수 있다 → 진행 중으로 본다 · 그 밖의 오류는 막지 않고 진행
        $x = $_.Exception; while ($x -and -not ($x -is [System.UnauthorizedAccessException])) { $x = $x.InnerException }
        $busy = [bool]$x
    }
    if ($busy) {
        Head "이미 다른 창에서 설치가 진행 중입니다"
        Say "먼저 연 설치 창(파란 창)을 보세요. 이 창은 아무것도 바꾸지 않고 닫습니다."
        Read-Host "`n창을 닫으려면 Enter"
        exit 0
    }
    if ($script:HoldLock) {
        # 설치.bat 이 관리자 확인 창을 띄우기 전에 보는 표시(windows\precheck.ps1) = 이 창 번호와 시작 시각
        try {
            New-Item -ItemType Directory -Force -Path $KitHome | Out-Null
            $born = (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").CreationDate.ToString('yyyyMMddHHmmss')
            Set-Content -Path $LockFile -Value "$PID|$born" -Encoding ASCII
        } catch {}
    }
}
function Exit-Install([int]$code) {
    if ($script:HoldLock) {
        try { if ((Get-Content $LockFile -TotalCount 1 -ErrorAction Stop) -like "$PID|*") { Remove-Item $LockFile -Force -ErrorAction Stop } } catch {}
    }
    exit $code
}

function Test-WslReady {
    # 우분투에 일반 사용자가 만들어졌는지(첫 실행 완료) 확인
    try {
        $u = (wsl -d $Distro -- whoami) 2>$null
        return ($LASTEXITCODE -eq 0 -and $u -and $u.Trim() -ne "root")
    } catch { return $false }
}

function Get-WslDistros {
    # wsl.exe는 배포 목록을 UTF-16LE로 출력 → 인코딩 맞춰 읽고 정리
    # (스크립트 상단 chcp 65001 상태에서 그냥 읽으면 mojibake → 빈 목록 오판)
    $old = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
        return @(wsl.exe -l -q 2>$null | ForEach-Object { ($_ -replace "[^\x20-\x7E]", "").Trim() } | Where-Object { $_ -ne "" })
    } catch { return @() }
    finally { [Console]::OutputEncoding = $old }
}

function Register-Resume {
    # 재부팅 후 로그인 시 Phase 2 자동 실행 (RunOnce)
    $cmd = "powershell -ExecutionPolicy Bypass -NoProfile -File `"$ScriptDir\bootstrap.ps1`" -Phase 2"
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" `
        -Name $TaskName -Value $cmd
    Say "재부팅 후 자동 재개 등록 완료."
}

function Run-WslSetup {
    Head "WSL 안에서 강의 셋업 실행"
    # 우분투 준비될 때까지 대기 (사용자가 첫 실행에서 이름·비번 만들 시간)
    if (-not (Test-WslReady)) {
        Say "우분투 첫 실행 창에서 [사용자 이름]과 [비밀번호]를 설정해 주세요."
        Say "(비밀번호는 칠 때 화면에 글자도 별표(*)도 안 나옵니다. 고장이 아니니 그대로 치고 Enter — 같은 것을 두 번)"
        Say "(설정이 끝나면 자동으로 이어집니다. 우분투 창이 안 보이면 시작메뉴에서 'Ubuntu' 실행)"
        try { Start-Process $Distro } catch {}
        $tries = 0
        while (-not (Test-WslReady) -and $tries -lt 120) { Start-Sleep -Seconds 5; $tries++ }
    }
    if (-not (Test-WslReady)) {
        Say "우분투 사용자 설정이 확인되지 않습니다. 우분투 창에서 설정을 끝낸 뒤 설치.bat 를 다시 실행해 주세요."
        return $false
    }
    # 설치가 지금 이 창에서 돈다 → 재부팅 뒤 이어 하기 등록은 더 필요 없다.
    # 남겨 두면 다음 로그인 때 같은 설치가 한 번 더 뜬다(12-02 3회차: 재부팅 N → 설치.bat 다시 → 끝까지 갔는데 등록이 남음 · 18:35 실측).
    Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name $TaskName -ErrorAction SilentlyContinue
    # 윈도우 경로 → WSL 경로 변환 후, /mnt 에서 바로 실행 (복사 불필요)
    $winWslDir = (Resolve-Path (Join-Path $ScriptDir "..\wsl")).Path   # '..' 해소된 절대경로
    # ⚠️ wsl.exe 인자로 역슬래시 경로를 넘기면 \ 가 사라진다(wslpath 끝 코드 1) → 슬래시로 바꿔서 넘김
    $winWslDirFwd = ($winWslDir -replace '\\','/')
    $wslScriptDir = (wsl -d $Distro -- wslpath -a "$winWslDirFwd") 2>$null
    $wslScriptDir = ($wslScriptDir | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($wslScriptDir)) {
        Say "WSL 안에서 설치 폴더 경로를 찾지 못했습니다: $winWslDir"
        return $false
    }
    $wslScriptDir = $wslScriptDir.Trim()
    Say "WSL 셋업 스크립트: $wslScriptDir/setup-wsl-lecture.sh"
    Say ""
    Say ">> 설치 중 비밀번호를 물어보면, 방금 만든 '우분투 비밀번호'를 치고 Enter 하세요. <<"
    Say "   (물음 글자는 '[sudo: authenticate] Password:' 또는 '[sudo] password for 이름:' 입니다."
    Say "    칠 때 별표(*)가 보일 수도, 아무것도 안 보일 수도 있습니다. 둘 다 정상입니다)"
    Say ""
    # 이 콘솔 안에서 실행 → sudo 비밀번호 입력 프롬프트가 보입니다.
    # ⚠️ `| Out-Host` 필수: 없으면 설치 진행 글이 함수의 «반환값»으로 삼켜져 화면에 안 보이고,
    #    반환값이 배열이 돼 실패해도 «설치 완료!»가 뜬다(11-28 실측).
    wsl -d $Distro -- bash "$wslScriptDir/setup-wsl-lecture.sh" | Out-Host
    $rc = $LASTEXITCODE
    return ($rc -eq 0)
}

# Run-WslSetup 의 «마지막 값»(true/false)만 쓴다 — 중간 출력이 섞여도 안전
function Invoke-WslSetupOk { $r = @(Run-WslSetup); return ($r.Count -gt 0 -and $r[-1] -eq $true) }
function Show-SetupResult($ok, $after) {
    if ($ok) { Head "설치가 모두 끝났습니다"; Say $after }
    else {
        Head "설치가 끝나지 않았습니다"
        Say "위 화면의 ❌ 줄을 확인하고 해결한 뒤, 설치.bat 를 다시 실행해 주세요(이어서 진행됩니다)."
    }
}

if (-not $Relocated) { Enter-InstallLock }

# ── Phase 2 (재부팅 후 자동) ────────────────────────────────
if ($Phase -eq 2) {
    Head "Phase 2 — 재부팅 후 자동 이어서 설치"
    Say "이 창에서 나머지 도구(tmux·Claude Code·Node·Codex·강의 파일)를 설치합니다. 창을 닫지 말고 기다리세요."
    Show-SetupResult (Invoke-WslSetupOk) $NextStep
    Say "Enter 를 누르면 이 창이 닫힙니다."
    Read-Host "`n계속하려면 Enter를 누르세요"
    Exit-Install 0
}

# ── Phase 1 ─────────────────────────────────────────────────
# 0) 설치 파일을 늘 같은 자리($KitHome)로 옮겨 거기서 이어 간다.
#    ZIP 을 두 번 받아 생긴 «(1)» 폴더·사용자 이름과 상관없이 같은 자리 · 재부팅 뒤 이어 하기도 그 자리를 가리킨다.
#    복사만 한다(/MIR·/PURGE 없음 — 그 폴더에 있던 것은 지우지 않음).
$KitRoot = (Resolve-Path (Join-Path $ScriptDir "..")).Path
if ($KitRoot.TrimEnd('\') -ne $KitHome.TrimEnd('\')) {
    Head "설치 파일을 $KitHome 로 옮겨 이어 갑니다"
    Say "(받은 폴더는 그대로 둡니다. 이 창은 닫지 마세요)"
    Say "(1분쯤 걸릴 수 있습니다. 그동안 설치.bat 을 다시 누르지 마세요)"
    robocopy $KitRoot $KitHome /E /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) {
        Say "설치 파일을 $KitHome 로 옮기지 못했습니다(robocopy 종료코드 $LASTEXITCODE)."
        Read-Host "`n창을 닫으려면 Enter"
        Exit-Install 1
    }
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$KitHome\windows\bootstrap.ps1" -Phase 1 -Distro $Distro -KitHome $KitHome -Relocated
    Exit-Install $LASTEXITCODE
}

Head "Tofukyung 강의용 — 설치 시작 (Phase 1)"

# 1) WSL 설치 상태 점검 (기존 배포 견고 감지 — UTF-16 + 이름변형 대응)
$distros = Get-WslDistros
if ($distros -notcontains $Distro) {
    $alt = $distros | Where-Object { $_ -like "Ubuntu*" } | Select-Object -First 1
    if ($alt) { Say "기존 배포 '$alt' 사용(요청 '$Distro' 미발견)."; $Distro = $alt }
}
$hasDistro = ($distros -contains $Distro)

if ($hasDistro -and (Test-WslReady)) {
    Say "WSL + $Distro 이미 준비됨 → 재부팅 없이 바로 셋업합니다."
    Show-SetupResult (Invoke-WslSetupOk) $NextStep
    Say "Enter 를 누르면 이 창이 닫힙니다."
    Read-Host "`n계속하려면 Enter"
    Exit-Install 0
}

# 2) Windows Terminal (선택, winget 있으면)
if (Get-Command winget -ErrorAction SilentlyContinue) {
    Say "Windows Terminal 설치(있으면 건너뜀)..."
    Say "(몇 분 걸릴 수 있습니다. 노란 글씨가 나와도 정상이니 기다리세요)"
    try { winget install --id Microsoft.WindowsTerminal -e --source winget --accept-package-agreements --accept-source-agreements 2>$null } catch {}
}

# 3) WSL2 + 우분투 설치 → 재부팅 재개 등록 → 재부팅
Head "WSL2 + $Distro 설치"
Say "이 단계는 윈도우 기능을 켜고 우분투를 받습니다. PC 에 따라 끝난 뒤 재부팅을 물을 수 있습니다."
Register-Resume
Say ""
Say "WSL 과 우분투를 받는 데 몇 분 걸립니다(진행 막대가 나옵니다)."
Say ""
Say ">> PC에 따라 받은 뒤 우분투가 이 창 안에서 바로 시작됩니다. 그러면 이렇게 하세요: <<"
Say "   1) 'Create a default Unix user account:' → 사용자 이름(영어 소문자·숫자만 · 윈도우 이름과 달라도 됨 · 예: tofu) → Enter"
Say "   2) 'New password:' → 비밀번호 → Enter"
Say "      ※ 비밀번호는 칠 때 화면에 글자도 별표(*)도 안 나옵니다. 고장이 아니니 그대로 치고 Enter."
Say "   3) 'Retype new password:' → 같은 비밀번호 한 번 더 → Enter (이 비밀번호는 설치 중 sudo 때 또 씁니다 · 적어 두세요)"
Say "   4) 'Help improve Ubuntu! ... [Y/n/e]' 질문이 나오면 Y 또는 n → Enter"
Say "   5) '이름@PC이름:~$' 모양의 줄이 나오면 exit 치고 Enter → 이 창이 다음 단계로 넘어갑니다"
Say ""
wsl --install -d $Distro
$installExit = $LASTEXITCODE
if ($installExit -ne 0) {
    # ERROR_ALREADY_EXISTS 등 — 기존 배포가 있으면 재부팅 없이 셋업 시도
    Say "wsl --install 종료코드 $installExit — 기존 배포 확인 후 진행을 시도합니다."
    if (((Get-WslDistros) -contains $Distro) -and (Test-WslReady)) {
        Say "기존 $Distro 사용 가능 → 재부팅 없이 바로 셋업합니다."
        Show-SetupResult (Invoke-WslSetupOk) $NextStep
        Say "Enter 를 누르면 이 창이 닫힙니다."
        Read-Host "`n계속하려면 Enter"
        Exit-Install 0
    }
}
Head "재부팅이 필요합니다"
if (Test-WslReady) { Say "재부팅하면 남은 설치가 저절로 이어집니다." }
else { Say "재부팅하면 자동으로 이어서 설치합니다(우분투 이름·비밀번호만 직접 정합니다)." }
Say "  Y = 지금 재부팅 → 다시 로그인하면 이 설치가 저절로 이어집니다."
Say "  N = 나중에 직접 재부팅(재부팅 뒤 저절로 이어짐) · 안 이어지면 $KitHome 폴더의 설치.bat 를 다시 더블클릭"
$ans = Read-Host "지금 재부팅할까요? (Y/N)"
if ($ans -match '^[Yy]') { Restart-Computer -Force }
else { Say "나중에 재부팅하세요. 재부팅 후 자동으로 이어집니다(또는 설치.bat 다시 실행)." }
Exit-Install 0
