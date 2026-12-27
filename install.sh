#!/bin/bash
# LM Studio 서버 로그 정리 LaunchAgent 설치 (sudo 불필요, 현재 사용자용)
#
# 사용법:
#   ./install.sh                        # 기본: 매일 자정만 실행 (RunAtLoad=false)
#   ./install.sh --run-at-load          # 로그인할 때마다도 즉시 실행 (RunAtLoad=true)
#   ./install.sh --no-run-at-load       # 명시적으로 끄기 (기본값과 동일)
#   RUN_AT_LOAD=1 ./install.sh          # 환경변수로도 켤 수 있다 (CLI 옵션이 우선)
#   ./install.sh --help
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

usage() {
    printf 'Usage: %s [--run-at-load | --no-run-at-load | --run-at-load=<bool>] [--help]\n' "$0"
    printf '\n'
    printf '  (기본)                  매일 자정만 실행 (RunAtLoad=false)\n'
    printf '  --run-at-load           로그인할 때마다도 즉시 실행 (RunAtLoad=true)\n'
    printf '                          설치 직후 부트스트랩 시에도 한 번 실행됩니다.\n'
    printf '  --no-run-at-load        명시적으로 끄기 (기본값과 동일)\n'
    printf '  --run-at-load=<bool>    true/1/yes/on 또는 false/0/no/off\n'
    printf '  RUN_AT_LOAD=<bool>      환경변수 (CLI 옵션이 우선)\n'
}

# RUN_AT_LOAD 환경변수를 기본값으로 읽고, CLI 옵션이 이를 덮어쓴다.
# (환경변수 값을 먼저 별도 변수에 보관해야 RUN_AT_LOAD=0 초기화가 덮어쓰지 않는다.)
RUN_AT_LOAD_ENV="${RUN_AT_LOAD:-}"
RUN_AT_LOAD=0
if [ -n "$RUN_AT_LOAD_ENV" ]; then
    case "$RUN_AT_LOAD_ENV" in
        1|true|TRUE|True|yes|YES|Yes|on|ON|On) RUN_AT_LOAD=1 ;;
        0|false|FALSE|False|no|NO|No|off|OFF|Off) RUN_AT_LOAD=0 ;;
        *) printf 'ERROR: RUN_AT_LOAD 값은 1/0, true/false, yes/no, on/off 중 하나여야 합니다: %s\n' "$RUN_AT_LOAD_ENV" >&2; exit 1 ;;
    esac
fi

while [ $# -gt 0 ]; do
    case "$1" in
        --run-at-load) RUN_AT_LOAD=1 ;;
        --no-run-at-load) RUN_AT_LOAD=0 ;;
        --run-at-load=*)
            case "${1#--run-at-load=}" in
                1|true|TRUE|True|yes|YES|Yes|on|ON|On) RUN_AT_LOAD=1 ;;
                0|false|FALSE|False|no|NO|No|off|OFF|Off) RUN_AT_LOAD=0 ;;
                *) printf 'ERROR: --run-at-load 값은 true/1/yes/on 또는 false/0/no/off여야 합니다: %s\n' "$1" >&2; exit 1 ;;
            esac
            ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'ERROR: 알 수 없는 인자: %s\n' "$1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done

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
printf 'RunAtLoad: %s\n' "$([ "$RUN_AT_LOAD" -eq 1 ] && printf 'true (로그인 시에도 즉시 실행)' || printf 'false (매일 자정만 실행)')"

mkdir -p "$HOME/Library/Scripts" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

# 1) 스크립트 설치 (현재 사용자 소유)
printf '스크립트 설치: %s\n' "$SCRIPT_DST"
cp "$SCRIPT_SRC" "$SCRIPT_DST"
chmod 755 "$SCRIPT_DST"

# 2) plist 설치: __HOME__과 __RUN_AT_LOAD__를 치환 후 검증
TMP_PLIST="$(/usr/bin/mktemp)"
trap 'rm -f "$TMP_PLIST"' EXIT
RUN_AT_LOAD_XML="<false/>"
[ "$RUN_AT_LOAD" -eq 1 ] && RUN_AT_LOAD_XML="<true/>"
/usr/bin/sed -e "s|__HOME__|$HOME|g" -e "s|__RUN_AT_LOAD__|$RUN_AT_LOAD_XML|g" "$PLIST_TEMPLATE" > "$TMP_PLIST"
grep -q '__HOME__\|__RUN_AT_LOAD__' "$TMP_PLIST" && { printf 'ERROR: plist 플레이스홀더 치환이 실패했습니다.\n' >&2; exit 1; }
plutil -lint "$TMP_PLIST"
printf 'plist 설치: %s (RunAtLoad=%s)\n' "$PLIST_DST" "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)"
cp "$TMP_PLIST" "$PLIST_DST"
chmod 644 "$PLIST_DST"

# 3) 기존 에이전트가 있으면 내리고, 새로 부트스트랩한다 (macOS 10.11+)
if [ "$RUN_AT_LOAD" -eq 1 ]; then
    printf '참고: RunAtLoad=true 이므로 부트스트랩 직후에도 한 번 실행됩니다.\n'
fi
launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || launchctl unload -w "$PLIST_DST" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST_DST" || launchctl load -w "$PLIST_DST"

# 설치된 plist의 RunAtLoad가 요청한 값과 일치하는지 확인한다.
INSTALLED_RUN_AT_LOAD="$(plutil -extract RunAtLoad raw "$PLIST_DST" 2>/dev/null || true)"
if [ "$INSTALLED_RUN_AT_LOAD" != "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)" ]; then
    printf 'WARN: 설치된 RunAtLoad(%s)가 요청 값(%s)과 다릅니다.\n' "${INSTALLED_RUN_AT_LOAD:-<없음>}" "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)" >&2
fi

printf '설치 완료. 상태 확인:\n'
launchctl print "${DOMAIN}/${LABEL}" 2>/dev/null | /usr/bin/head -n 20 || true
printf '\n수동 테스트(삭제 예정만 출력): %s --dry-run\n' "$SCRIPT_DST"
printf '지금 바로 한 번 실행: launchctl kickstart -k %s/%s\n' "$DOMAIN" "$LABEL"
printf '실행 로그: %s\n' "$HOME/Library/Logs/lmstudio-log-cleaner.log"
