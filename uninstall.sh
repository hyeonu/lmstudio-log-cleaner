#!/bin/bash
# LM Studio 서버 로그 정리 LaunchAgent 제거 (sudo 불필요, 로그 파일 자체는 삭제하지 않음)
# 사용법: ./uninstall.sh

set -euo pipefail

LABEL="com.local.lmstudio-log-cleaner"
PLIST_DST="$HOME/Library/LaunchAgents/${LABEL}.plist"
SCRIPT_DST="$HOME/Library/Scripts/lmstudio-log-cleaner.sh"
DOMAIN="gui/$(id -u)"

[ "$(id -u)" -ne 0 ] || { printf 'ERROR: sudo로 실행하지 마세요. LaunchAgent는 일반 사용자로 제거합니다.\n' >&2; exit 1; }
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || { printf 'ERROR: \$HOME이 설정되지 않았거나 디렉터리가 아닙니다.\n' >&2; exit 1; }

printf '== %s 제거 (%s) ==\n' "$LABEL" "$DOMAIN"

launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || launchctl unload -w "$PLIST_DST" 2>/dev/null || true
rm -f "$PLIST_DST" "$SCRIPT_DST"
printf '제거 완료. (기존 LM Studio 로그 파일은 그대로 남아 있습니다.)\n'

# 이전 버전의 LaunchDaemon이 남아 있으면 sudo로 직접 제거해야 한다.
if [ -f "/Library/LaunchDaemons/${LABEL}.plist" ] || [ -f "/Library/Scripts/lmstudio-log-cleaner.sh" ]; then
    printf 'WARN: 이전 LaunchDaemon 흔적이 남아 있습니다. 다음 명령으로 sudo 제거하세요:\n'
    printf '  sudo launchctl bootout system/%s\n' "$LABEL"
    printf '  sudo rm -f /Library/LaunchDaemons/%s.plist /Library/Scripts/lmstudio-log-cleaner.sh\n' "$LABEL"
fi
