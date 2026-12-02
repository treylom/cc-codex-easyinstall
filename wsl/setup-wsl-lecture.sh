#!/bin/bash
# Tofukyung 강의용 — WSL(우분투) 자동 셋업 (수강생용)
# 윈도우 부트스트랩(bootstrap.ps1)이 재부팅 후 자동 호출한다. 직접 실행도 가능:
#   bash setup-wsl-lecture.sh [번들경로]
#
# 설치 항목 (전부 '이미 있으면 건너뛰기' = 환경점검 실시간):
#   - tmux · git · curl
#   - Claude Code (네이티브 — Node 불필요)
#   - Oh My Tmux (테마 + 마우스)
#   - Node.js (Codex 의존 → 강의에선 필수)
#   - Codex CLI (@openai/codex)
#   - 강의 번들 (~/.claude/{commands,skills})
#   - ai 런처 (tmux + Claude 한 번에) — setup-bashrc.sh 있으면
#
# 근거: claude-agent-teams-setup/scripts/setup-wsl.sh (루돌프 라이브 검증본)을 강의용으로 확장.
# 봇팀 오케스트레이션(agent-teams)은 Discord로 하므로 여기선 제외(재경님 2026-06-22).

set -euo pipefail

# 이 스크립트가 도는 동안만: 윈도우 쪽 PATH(/mnt/...)를 뺀다.
#  - nvm 이 «윈도우 npm 전역 모듈» 경고를 길게 찍는 것과
#  - 윈도우 codex/node shim 을 리눅스 것으로 오인하는 것을 막는다.
#  (사용자 셸·~/.bashrc 의 PATH 는 건드리지 않음)
_CLEAN_PATH=""
IFS=':' read -r -a _P <<< "$PATH"
for _d in "${_P[@]}"; do
    case "$_d" in /mnt/*) continue ;; esac
    _CLEAN_PATH="${_CLEAN_PATH:+$_CLEAN_PATH:}$_d"
done
[ -n "$_CLEAN_PATH" ] && export PATH="$_CLEAN_PATH"
unset _P _d _CLEAN_PATH

# 끝 검사용 실패 기록장 — 하나라도 쌓이면 끝에 «설치 미완료»로 끝낸다(끝 코드 1)
FAILS=()
add_fail() { FAILS+=("$1"); }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 번들 위치: 인자 > 스크립트 옆 ../bundle > 스크립트 옆 .claude
BUNDLE_DIR="${1:-}"
if [ -z "$BUNDLE_DIR" ]; then
    for c in "$SCRIPT_DIR/../bundle" "$SCRIPT_DIR/bundle" "$SCRIPT_DIR/.claude" "$SCRIPT_DIR/../.claude"; do
        [ -d "$c" ] && { BUNDLE_DIR="$c"; break; }
    done
fi

echo "========================================="
echo " Tofukyung 강의용 — WSL 자동 셋업"
echo "========================================="
echo ""

# ── 1. 시스템 패키지 업데이트 ───────────────────────────────
echo "[1/7] 시스템 패키지 업데이트..."
echo "  ※ 비밀번호를 물으면('[sudo: authenticate] Password:' 또는 '[sudo] password for 이름:') 우분투 비밀번호를 치고 Enter."
echo "    칠 때 별표(*)가 보일 수도, 아무것도 안 보일 수도 있습니다 — 둘 다 정상입니다."
echo "  (패키지를 받고 바꾸느라 몇 분 걸릴 수 있습니다. 글자가 많이 지나가도 정상입니다)"
sudo apt update
sudo apt upgrade -y

# ── 2. 기본 패키지 (tmux, git, curl) ────────────────────────
echo "[2/7] tmux · git · curl 설치..."
if command -v tmux >/dev/null 2>&1 && command -v git >/dev/null 2>&1 && command -v curl >/dev/null 2>&1; then
    echo "  → 이미 설치됨. 건너뜀."
else
    sudo apt install -y tmux git curl
fi
echo "  → tmux $(tmux -V 2>/dev/null || echo '미설치')"
# Node 26(nvm --lts)은 libatomic.so.1 이 있어야 뜬다 — Ubuntu 24.04 WSL 기본 이미지엔 없음(실측 11-28).
if ! dpkg -s libatomic1 >/dev/null 2>&1; then
    echo "  → libatomic1 설치(Node 가 뜨려면 필요)..."
    sudo apt install -y libatomic1 || add_fail "libatomic1 설치 실패 — 'sudo apt install -y libatomic1' 후 재실행"
fi

# ── 3. Claude Code (네이티브, Node 불필요) ──────────────────
echo "[3/7] Claude Code (네이티브) 설치..."
PATH_LINE='export PATH="$HOME/.local/bin:$PATH"'
if ! grep -qsF "$PATH_LINE" "$HOME/.bashrc"; then
    { echo ""; echo "# Claude Code (네이티브) — ~/.local/bin (setup-wsl-lecture.sh)"; echo "$PATH_LINE"; } >> "$HOME/.bashrc"
fi
export PATH="$HOME/.local/bin:$PATH"
if command -v claude >/dev/null 2>&1; then
    echo "  → 이미 설치됨. 건너뜀. ($(claude --version 2>/dev/null))"
else
    if ! curl -fsSL https://claude.ai/install.sh | bash; then
        echo "  ❌ Claude Code 설치 실패(다운로드/권한). 네트워크 확인 후 재실행." >&2; exit 1
    fi
    export PATH="$HOME/.local/bin:$PATH"
    command -v claude >/dev/null 2>&1 || { echo "  ❌ 설치는 끝났으나 'claude' 미발견. 새 터미널서 'claude --version' 확인." >&2; exit 1; }
    echo "  → 설치 완료 ($(claude --version 2>/dev/null || echo '버전은 새 터미널서'))"
fi

# ── 4. Node.js (Codex 의존 → 강의 필수) ─────────────────────
# Claude Code 자체는 Node 불필요하나, Codex(@openai/codex)가 npm 으로 깔리므로 Node 필요.
echo "[4/7] Node.js 설치 (Codex 의존)..."
ensure_node() {
    if command -v node >/dev/null 2>&1; then
        echo "  → Node 이미 설치됨. ($(node --version 2>/dev/null))"; return 0
    fi
    echo "  → nvm + Node LTS 설치..."
    if [ ! -d "$HOME/.nvm" ]; then
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.5/install.sh | bash || return 1
    fi
    ( set +u; export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh" && nvm install --lts ) || return 1
    # 현재 셸에 즉시 반영(아래 Codex 설치가 npm 을 보도록)
    ( set +u; export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh" ) || true
    export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && { set +u; . "$NVM_DIR/nvm.sh"; set -u; }
}
if ! ensure_node; then
    echo "  ❌ Node 설치 실패 — Codex 설치 불가. 새 터미널서 'nvm install --lts' 후 재실행." >&2; exit 1
fi
# «깔렸다»와 «뜬다»는 다르다 — 실제로 실행해 본다
if ! ( set +u; export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"; node --version >/dev/null 2>&1 ); then
    echo "  ❌ Node 가 설치됐지만 실행되지 않습니다. 'sudo apt install -y libatomic1' 후 재실행하세요." >&2
    add_fail "Node 실행 안 됨 (libatomic1 필요할 수 있음)"
fi

# ── 5. Codex CLI (@openai/codex) ────────────────────────────
echo "[5/7] Codex CLI 설치..."
# ⚠️ WSL interop 누수 대비: 윈도우 npm-global 의 codex shim 이 PATH(/mnt/...)에 잡히면
#    "이미 설치됨"으로 오판해 리눅스 네이티브 설치를 건너뛴다(루돌프 2026-06-22 실측).
#    → codex 경로가 /mnt/* 이거나 `codex --version` 이 비면 '미설치'로 간주하고 설치 강행.
CODEX_PATH="$(command -v codex 2>/dev/null || true)"
CODEX_VER="$(codex --version 2>/dev/null || true)"
if [ -n "$CODEX_PATH" ] && [ "${CODEX_PATH#/mnt/}" = "$CODEX_PATH" ] && [ -n "$CODEX_VER" ]; then
    echo "  → 이미 설치됨(리눅스 네이티브). 건너뜀. ($CODEX_VER)"
else
    [ -n "$CODEX_PATH" ] && [ "${CODEX_PATH#/mnt/}" != "$CODEX_PATH" ] && \
        echo "  → 윈도우 codex shim 감지($CODEX_PATH) — 무시하고 리눅스 네이티브 설치 진행."
    # npm 이 nvm 셸에서 잡히도록 한 번 더 로드
    ( set +u; export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"; npm install -g @openai/codex ) \
        || { echo "  ⚠️ Codex 설치 실패 — 'npm install -g @openai/codex' 를 새 터미널에서 다시 실행해 보세요." >&2; }
    # 설치 후 재확인 (nvm 셸 기준 — 윈도우 shim 아닌 리눅스 codex 확인)
    if ( set +u; export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
         NP="$(command -v codex 2>/dev/null || true)"
         [ -n "$NP" ] && [ "${NP#/mnt/}" = "$NP" ] && codex --version >/dev/null 2>&1 \
           && echo "  → Codex 설치 완료 ($(codex --version 2>/dev/null))" ); then
        :
    else
        add_fail "Codex 설치 안 됨 — 새 터미널에서 'npm install -g @openai/codex' 후 'codex --version' 으로 확인"
    fi
fi

# ── 6. Oh My Tmux (테마 + 마우스) ───────────────────────────
echo "[6/7] Oh My Tmux 설치..."
if [ -d "$HOME/.tmux" ]; then
    echo "  → ~/.tmux 존재. clone 건너뜀(설정만 점검)."
else
    git clone https://github.com/gpakosz/.tmux.git "$HOME/.tmux"
fi
ln -s -f "$HOME/.tmux/.tmux.conf" "$HOME/.tmux.conf"
[ -f "$HOME/.tmux.conf.local" ] || cp "$HOME/.tmux/.tmux.conf.local" "$HOME/"
if [ -f "$HOME/.tmux.conf.local" ]; then
    grep -q '^set -g mouse on' "$HOME/.tmux.conf.local" 2>/dev/null || \
        sed -i 's/#set -g mouse on/set -g mouse on/' "$HOME/.tmux.conf.local" 2>/dev/null || true
fi
echo "  → Oh My Tmux 점검 완료."

# ── 7. 강의 스킬(lesson-cc-codex) + 샘플 vault + 편의 설정 ──
echo "[7/7] 강의 스킬 + 샘플 vault + 편의 설정..."
mkdir -p "$HOME/.claude/skills"
# (a) lesson-cc-codex = 공개레포 install-time clone (최신 유지, 유지보수 중)
echo "  (a) 강의 스킬 lesson-cc-codex 받는 중..."
LESSON_DIR="$HOME/.claude/skills/lesson-cc-codex"
if [ -d "$LESSON_DIR/.git" ]; then
    echo "  → lesson-cc-codex 이미 있음 → 업데이트(pull)"
    git -C "$LESSON_DIR" pull --ff-only 2>/dev/null || echo "  ⚠ pull 실패(무시, 기존 유지)"
elif [ -d "$LESSON_DIR" ]; then
    echo "  → lesson-cc-codex 폴더 존재(비-git) → 건너뜀"
else
    git clone --depth 1 https://github.com/treylom/lesson-cc-codex.git "$LESSON_DIR" \
        && echo "  → lesson-cc-codex 설치 완료" \
        || echo "  ⚠ lesson-cc-codex clone 실패 — 수동: git clone https://github.com/treylom/lesson-cc-codex.git ~/.claude/skills/lesson-cc-codex"
fi
# (b) 샘플 vault → ~/lecture-sample-vault (실습용 — 강사 vault ❌, 샘플에서 실습)
# 윈도우 폴더(/mnt/c)에서 우분투로 파일 수백 개를 복사 → 화면에 아무것도 안 나온 채 몇 분 걸림(12-02 3회차 실측)
echo "  (b) 실습 폴더 복사 중 — 파일이 많아 몇 분 걸릴 수 있습니다. 화면이 멈춘 것처럼 보여도 창을 닫지 말고 기다리세요..."
SAMPLE_DEST="$HOME/lecture-sample-vault"
if [ -d "$SAMPLE_DEST" ]; then
    echo "  → 샘플 vault 이미 있음(보존). 건너뜀."
elif [ -n "$BUNDLE_DIR" ] && [ -d "$BUNDLE_DIR/sample-vault" ]; then
    cp -R "$BUNDLE_DIR/sample-vault" "$SAMPLE_DEST" && echo "  → 샘플 vault → $SAMPLE_DEST"
else
    echo "  → 샘플 vault 번들 못 찾음(건너뜀)."
fi
# (c) settings.local.json (강의 = MCP 자동 허용, agent-teams 미사용)
echo "  (c) 편의 설정..."
SETTINGS_LOCAL="$HOME/.claude/settings.local.json"
[ -f "$SETTINGS_LOCAL" ] || printf '{\n  "enableAllProjectMcpServers": true\n}\n' > "$SETTINGS_LOCAL"
# ai 런처 (있으면)
if [ -f "$SCRIPT_DIR/setup-bashrc.sh" ]; then
    if bash "$SCRIPT_DIR/setup-bashrc.sh" "$HOME" >/dev/null 2>&1; then echo "  → ai 명령(tmux + Claude Code 한 번에) 설정 완료"
    else echo "  → ai 런처 설정 건너뜀(선택)."; fi
fi

# ── 끝 검사: 말이 아니라 실제로 뜨는지 확인 ──────────────────
echo "  마지막 점검 중..."
export PATH="$HOME/.local/bin:$PATH"
command -v claude >/dev/null 2>&1 && claude --version >/dev/null 2>&1 \
    || add_fail "claude 가 실행되지 않음 — 새 터미널에서 'claude --version' 확인"
command -v tmux >/dev/null 2>&1 || add_fail "tmux 없음"
if [ "${#FAILS[@]}" -ne 0 ]; then
    echo ""
    echo "========================================="
    echo " ❌ 설치가 끝나지 않았습니다 — 아래를 해결한 뒤 같은 명령을 다시 실행하세요(이어서 진행됩니다)."
    for f in "${FAILS[@]}"; do echo "   - $f"; done
    echo "========================================="
    exit 1
fi
echo "  → 끝 검사 통과: claude $(claude --version 2>/dev/null | head -1) · $(tmux -V) · $( ( set +u; export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh" >/dev/null 2>&1; echo "node $(node --version) · $(codex --version 2>/dev/null | head -1)" ) )"

echo ""
echo "========================================="
echo " ✅ 설치가 모두 끝났습니다"
echo "========================================="
echo ""
echo " 다음 할 일:"
echo "   1. 시작 메뉴에서 'Ubuntu' 를 새로 엽니다."
echo "   2. claude 를 치고 Enter → 처음 질문에 답한 뒤, 브라우저가 열리면 Claude 구독 계정으로 로그인합니다."
echo "      브라우저에 나온 코드는 복사해서 우분투 창에 마우스 오른쪽 클릭으로 붙여 넣고 Enter."
echo "   3. Codex 로그인은 강의에서 함께 합니다(codex 를 치면 시작)."
echo ""
echo " 강의 도구: 스킬 lesson-cc-codex (Claude Code 에서 /lesson-cc-codex · Codex 에서 \$lesson-cc-codex)"
echo " 실습 폴더: ~/lecture-sample-vault"
echo "========================================="
