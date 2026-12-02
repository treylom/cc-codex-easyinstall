# 설치.bat 이 관리자 확인 창을 띄우기 전에 부르는 짧은 점검(관리자 권한 없이 돈다).
# 설치가 이미 다른 창에서 진행 중이면 알려 주고 끝 코드 3 · 그 밖에는 0(점검이 실패해도 설치를 막지 않음).
# 진짜 막기는 bootstrap.ps1 앞머리의 이름 붙은 잠금 — 여기는 «관리자 확인 창이 한 번 더 뜨는» 혼란만 줄인다.
# 표시 파일 = <KitHome>\.installing 한 줄 «창 번호|시작 시각» · 그 번호의 창이 살아 있고 이름이 powershell 이고 시작 시각까지 같을 때만 «진행 중»
param([string]$KitHome = "C:\tofukyung-lecture")
try { chcp 65001 > $null; [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try {
    $f = Join-Path $KitHome ".installing"
    if (Test-Path $f) {
        $id, $born = ((Get-Content $f -TotalCount 1) -split '\|')
        $p = Get-CimInstance Win32_Process -Filter ("ProcessId=" + [int]$id) -ErrorAction Stop
        if ($p -and $p.Name -like 'powershell*' -and $p.CreationDate.ToString('yyyyMMddHHmmss') -eq $born) {
            Write-Host ""
            Write-Host "  이미 다른 창에서 설치가 진행 중입니다."
            Write-Host "  이 창은 닫고, 먼저 연 설치 창(파란 창)을 보세요."
            Write-Host ""
            exit 3
        }
    }
} catch {}
exit 0
