#!/bin/bash
# LM Studio 서버 로그 정리 LaunchAgent 설치 (sudo 불필요, 현재 사용자용)
#
# 사용법:
#   ./install.sh
#
# 설치 위치:
#   ~/Library/Scripts/lmstudio-log-cleaner.sh
#   ~/Library/LaunchAgents/com.local.lmstudio-log-cleaner.plist
#   실행 로그: ~/Library/Logs/lmstudio-log-cleaner.log
#
# LaunchAgent는 gui/$(id -u) 도메인에 등록되며, 로그인한 사용자로 실행된다.
# 이전 LaunchDaemon(/Library/LaunchDaemons에 설치된 것)이 남아 있으면
# README의 '이전 LaunchDaemon에서 마이그레이션' 절을 참고해 제거한다.

set -euo pipefail

LABEL="com.local.lmstudio-log-cleaner"
BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_SRC="$BASE_DIR/lmstudio-log-cleaner.sh"
PLIST_TEMPLATE="$BASE_DIR/com.local.lmstudio-log-cleaner.plist"
SCRIPT_DST="$HOME/Library/Scripts/lmstudio-log-cleaner.sh"
PLIST_DST="$HOME/Library/LaunchAgents/${LABEL}.plist"
DOMAIN="gui/$(id -u)"

[ "$(uname -s)" = "Darwin" ] || { printf 'ERROR: macOS에서만 설치할 수 있습니다.\n' >&2; exit 1; }
[ "$(id -u)" -ne 0 ] || { printf 'ERROR: sudo로 실행하지 마세요. LaunchAgent는 일반 사용자로 설치합니다.\n' >&2; exit 1; }
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || { printf 'ERROR: \$HOME이 설정되지 않았거나 디렉터리가 아닙니다.\n' >&2; exit 1; }
# sed 치환 문자열에 들어갈 수 있는 메타문자를 막는다.
case "$HOME" in
    *'&'*|*'|'*|*'\\'*) printf 'ERROR: HOME 경로에 치환에 사용할 수 없는 문자가 있습니다: %s\n' "$HOME" >&2; exit 1 ;;
esac
[ -f "$SCRIPT_SRC" ] || { printf 'ERROR: 스크립트를 찾을 수 없습니다: %s\n' "$SCRIPT_SRC" >&2; exit 1; }
[ -f "$PLIST_TEMPLATE" ] || { printf 'ERROR: plist 템플릿을 찾을 수 없습니다: %s\n' "$PLIST_TEMPLATE" >&2; exit 1; }

printf '== %s(%s) LaunchAgent 설치 ==\n' "${USER:-?}" "$DOMAIN"

mkdir -p "$HOME/Library/Scripts" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

# 1) 스크립트 설치 (현재 사용자 소유)
printf '스크립트 설치: %s\n' "$SCRIPT_DST"
cp "$SCRIPT_SRC" "$SCRIPT_DST"
chmod 755 "$SCRIPT_DST"

# 2) plist 설치: __HOME__을 실제 홈으로 치환 후 검증
TMP_PLIST="$(/usr/bin/mktemp)"
trap 'rm -f "$TMP_PLIST"' EXIT
/usr/bin/sed "s|__HOME__|$HOME|g" "$PLIST_TEMPLATE" > "$TMP_PLIST"
grep -q '__HOME__' "$TMP_PLIST" && { printf 'ERROR: __HOME__ 치환이 실패했습니다.\n' >&2; exit 1; }
plutil -lint "$TMP_PLIST"
printf 'plist 설치: %s\n' "$PLIST_DST"
cp "$TMP_PLIST" "$PLIST_DST"
chmod 644 "$PLIST_DST"

# 3) 기존 에이전트가 있으면 내리고, 새로 부트스트랩한다 (macOS 10.11+)
launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || launchctl unload -w "$PLIST_DST" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST_DST" || launchctl load -w "$PLIST_DST"

printf '설치 완료. 상태 확인:\n'
launchctl print "${DOMAIN}/${LABEL}" 2>/dev/null | /usr/bin/head -n 20 || true
printf '\n수동 테스트(삭제 예정만 출력): %s --dry-run\n' "$SCRIPT_DST"
printf '지금 바로 한 번 실행: launchctl kickstart -k %s/%s\n' "$DOMAIN" "$LABEL"
printf '실행 로그: %s\n' "$HOME/Library/Logs/lmstudio-log-cleaner.log"
