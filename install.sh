#!/bin/bash
# LM Studio 서버 로그 정리 LaunchAgent 설치 (sudo 불필요, 현재 사용자용)
#
# 사용법:
#   ./install.sh                        # 기본: 매일 00:00 실행, 보관 1일 (RunAtLoad=false)
#   ./install.sh --run-at-load          # 로그인할 때마다도 즉시 실행 (RunAtLoad=true)
#   ./install.sh --no-run-at-load       # 명시적으로 끄기 (기본값과 동일)
#   ./install.sh --retention-days 7     # 보관 정책: 오늘 포함 최근 7일치만 남김 (기본 1)
#   ./install.sh --schedule 03:30       # 매일 실행 시각 지정 (기본 00:00)
#   RUN_AT_LOAD=1 ./install.sh          # 환경변수로도 켤 수 있다 (CLI 옵션이 우선)
#   ./install.sh --help
#
# 설치 위치:
#   ~/Library/Scripts/lmstudio-log-cleaner.sh
#   ~/Library/LaunchAgents/com.local.lmstudio-log-cleaner.plist
#   실행 로그: ~/Library/Logs/lmstudio-log-cleaner.log
#
# LaunchAgent는 gui/$(id -u) 도메인에 등록되며, 로그인한 사용자로 실행된다.

set -euo pipefail

LABEL="com.local.lmstudio-log-cleaner"
BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_SRC="$BASE_DIR/lmstudio-log-cleaner.sh"
PLIST_TEMPLATE="$BASE_DIR/com.local.lmstudio-log-cleaner.plist"
SCRIPT_DST="$HOME/Library/Scripts/lmstudio-log-cleaner.sh"
PLIST_DST="$HOME/Library/LaunchAgents/${LABEL}.plist"
DOMAIN="gui/$(id -u)"

usage() {
    printf 'Usage: %s [--run-at-load | --no-run-at-load | --run-at-load=<bool>] [--retention-days <days> | --retention-days=<days>] [--schedule <HH:MM> | --schedule=<HH:MM>] [--help]\n' "$0"
    printf '\n'
    printf '  (기본)                  매일 00:00만 실행 (RunAtLoad=false), 보관 1일\n'
    printf '  --run-at-load           로그인할 때마다도 즉시 실행 (RunAtLoad=true)\n'
    printf '                          설치 직후 부트스트랩 시에도 한 번 실행됩니다.\n'
    printf '  --no-run-at-load        명시적으로 끄기 (기본값과 동일)\n'
    printf '  --run-at-load=<bool>    true/1/yes/on 또는 false/0/no/off\n'
    printf '  --retention-days <N>    보관 일수(오늘 포함). 1=오늘만, 7=최근 7일치, 0=전부 삭제\n'
    printf '  --retention-days=<N>    위와 동일 (0 이상의 정수)\n'
    printf '  --schedule <HH:MM>      매일 실행 시각 (기본 00:00). 예: --schedule 03:30\n'
    printf '  --schedule=<HH:MM>      위와 동일 (00:00-23:59, 두 자리 필수)\n'
    printf '  RUN_AT_LOAD=<bool>      환경변수 (CLI 옵션이 우선)\n'
    printf '  RETENTION_DAYS=<N>      환경변수 (CLI 옵션이 우선)\n'
    printf '  SCHEDULE=<HH:MM>        환경변수 (CLI 옵션이 우선)\n'
}

# 보관 일수를 검증하고 RETENTION_DAYS에 정규화된 10진수로 저장한다.
# $1=값, $2=오류 메시지에 표시할 출처(--retention-days / RETENTION_DAYS)
set_retention_days() {
    case "$1" in
        ''|*[!0-9]*) printf 'ERROR: %s 값은 0 이상의 정수여야 합니다: %s\n' "$2" "$1" >&2; exit 1 ;;
    esac
    RETENTION_DAYS=$((10#$1))
}

# 실행 시각을 검증하고 SCHEDULE_HOUR/SCHEDULE_MINUTE에 저장한다.
# $1=값(HH:MM), $2=오류 메시지에 표시할 출처(--schedule / SCHEDULE)
set_schedule() {
    case "$1" in
        [0-1][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;;
        *) printf 'ERROR: %s 값은 HH:MM 형식의 00:00-23:59여야 합니다: %s\n' "$2" "$1" >&2; exit 1 ;;
    esac
    SCHEDULE_HOUR=$((10#${1%%:*}))
    SCHEDULE_MINUTE=$((10#${1##*:}))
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

# RETENTION_DAYS 환경변수를 기본값으로 읽고, CLI 옵션이 이를 덮어쓴다.
RETENTION_DAYS_ENV="${RETENTION_DAYS:-}"
RETENTION_DAYS=1
if [ -n "$RETENTION_DAYS_ENV" ]; then
    set_retention_days "$RETENTION_DAYS_ENV" "RETENTION_DAYS"
fi

# SCHEDULE 환경변수를 기본값으로 읽고, CLI 옵션이 이를 덮어쓴다.
SCHEDULE_ENV="${SCHEDULE:-}"
SCHEDULE_HOUR=0
SCHEDULE_MINUTE=0
if [ -n "$SCHEDULE_ENV" ]; then
    set_schedule "$SCHEDULE_ENV" "SCHEDULE"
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
        --retention-days)
            if [ $# -lt 2 ]; then
                printf 'ERROR: --retention-days 뒤에 일수를 지정하세요. 예: --retention-days 7\n' >&2
                exit 1
            fi
            shift
            set_retention_days "$1" "--retention-days"
            ;;
        --retention-days=*) set_retention_days "${1#--retention-days=}" "--retention-days" ;;
        --schedule)
            if [ $# -lt 2 ]; then
                printf 'ERROR: --schedule 뒤에 실행 시각을 지정하세요. 예: --schedule 03:30\n' >&2
                exit 1
            fi
            shift
            set_schedule "$1" "--schedule"
            ;;
        --schedule=*) set_schedule "${1#--schedule=}" "--schedule" ;;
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
printf '스케줄: 매일 %02d:%02d 실행\n' "$SCHEDULE_HOUR" "$SCHEDULE_MINUTE"
if [ "$RUN_AT_LOAD" -eq 1 ]; then
    printf 'RunAtLoad: true (로그인 시에도 즉시 실행)\n'
else
    printf 'RunAtLoad: false (매일 %02d:%02d만 실행)\n' "$SCHEDULE_HOUR" "$SCHEDULE_MINUTE"
fi
case "$RETENTION_DAYS" in
    0) printf '보관 정책: RETENTION_DAYS=0 (오늘 포함 전부 삭제)\n' ;;
    1) printf '보관 정책: RETENTION_DAYS=1 (오늘만 남김)\n' ;;
    *) printf '보관 정책: RETENTION_DAYS=%s (오늘 포함 최근 %s일치)\n' "$RETENTION_DAYS" "$RETENTION_DAYS" ;;
esac

mkdir -p "$HOME/Library/Scripts" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

# 1) 스크립트 설치 (현재 사용자 소유)
printf '스크립트 설치: %s\n' "$SCRIPT_DST"
cp "$SCRIPT_SRC" "$SCRIPT_DST"
chmod 755 "$SCRIPT_DST"

# 2) plist 설치: __HOME__, __RUN_AT_LOAD__, __RETENTION_DAYS__, __SCHEDULE_*__를 치환 후 검증
TMP_PLIST="$(/usr/bin/mktemp)"
trap 'rm -f "$TMP_PLIST"' EXIT
RUN_AT_LOAD_XML="<false/>"
[ "$RUN_AT_LOAD" -eq 1 ] && RUN_AT_LOAD_XML="<true/>"
/usr/bin/sed -e "s|__HOME__|$HOME|g" -e "s|__RUN_AT_LOAD__|$RUN_AT_LOAD_XML|g" -e "s|__RETENTION_DAYS__|$RETENTION_DAYS|g" -e "s|__SCHEDULE_HOUR__|$SCHEDULE_HOUR|g" -e "s|__SCHEDULE_MINUTE__|$SCHEDULE_MINUTE|g" "$PLIST_TEMPLATE" > "$TMP_PLIST"
grep -q '__HOME__\|__RUN_AT_LOAD__\|__RETENTION_DAYS__\|__SCHEDULE_HOUR__\|__SCHEDULE_MINUTE__' "$TMP_PLIST" && { printf 'ERROR: plist 플레이스홀더 치환이 실패했습니다.\n' >&2; exit 1; }
plutil -lint "$TMP_PLIST"
printf 'plist 설치: %s (schedule=%02d:%02d, RunAtLoad=%s, RETENTION_DAYS=%s)\n' "$PLIST_DST" "$SCHEDULE_HOUR" "$SCHEDULE_MINUTE" "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)" "$RETENTION_DAYS"
cp "$TMP_PLIST" "$PLIST_DST"
chmod 644 "$PLIST_DST"

# 3) 기존 에이전트가 있으면 내리고, 새로 부트스트랩한다 (macOS 10.11+)
if [ "$RUN_AT_LOAD" -eq 1 ]; then
    printf '참고: RunAtLoad=true 이므로 부트스트랩 직후에도 한 번 실행됩니다.\n'
fi
launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || launchctl unload -w "$PLIST_DST" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST_DST" || launchctl load -w "$PLIST_DST"

# 설치된 plist의 스케줄, RunAtLoad와 RETENTION_DAYS가 요청한 값과 일치하는지 확인한다.
INSTALLED_SCHEDULE_HOUR="$(plutil -extract StartCalendarInterval.0.Hour raw "$PLIST_DST" 2>/dev/null || true)"
INSTALLED_SCHEDULE_MINUTE="$(plutil -extract StartCalendarInterval.0.Minute raw "$PLIST_DST" 2>/dev/null || true)"
if [ "$INSTALLED_SCHEDULE_HOUR" != "$SCHEDULE_HOUR" ] || [ "$INSTALLED_SCHEDULE_MINUTE" != "$SCHEDULE_MINUTE" ]; then
    printf 'WARN: 설치된 스케줄(%s:%s)가 요청 값(%02d:%02d)과 다릅니다.\n' "${INSTALLED_SCHEDULE_HOUR:-<없음>}" "${INSTALLED_SCHEDULE_MINUTE:-<없음>}" "$SCHEDULE_HOUR" "$SCHEDULE_MINUTE" >&2
fi
INSTALLED_RUN_AT_LOAD="$(plutil -extract RunAtLoad raw "$PLIST_DST" 2>/dev/null || true)"
if [ "$INSTALLED_RUN_AT_LOAD" != "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)" ]; then
    printf 'WARN: 설치된 RunAtLoad(%s)가 요청 값(%s)과 다릅니다.\n' "${INSTALLED_RUN_AT_LOAD:-<없음>}" "$([ "$RUN_AT_LOAD" -eq 1 ] && printf true || printf false)" >&2
fi
INSTALLED_RETENTION_DAYS="$(plutil -extract EnvironmentVariables.RETENTION_DAYS raw "$PLIST_DST" 2>/dev/null || true)"
if [ "$INSTALLED_RETENTION_DAYS" != "$RETENTION_DAYS" ]; then
    printf 'WARN: 설치된 RETENTION_DAYS(%s)가 요청 값(%s)과 다릅니다.\n' "${INSTALLED_RETENTION_DAYS:-<없음>}" "$RETENTION_DAYS" >&2
fi

printf '설치 완료. 상태 확인:\n'
launchctl print "${DOMAIN}/${LABEL}" 2>/dev/null | /usr/bin/head -n 20 || true
printf '\n수동 테스트(삭제 예정만 출력): %s --dry-run\n' "$SCRIPT_DST"
printf '지금 바로 한 번 실행: launchctl kickstart -k %s/%s\n' "$DOMAIN" "$LABEL"
printf '실행 로그: %s\n' "$HOME/Library/Logs/lmstudio-log-cleaner.log"
