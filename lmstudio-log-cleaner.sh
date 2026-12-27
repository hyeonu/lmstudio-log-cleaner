#!/bin/bash
# LM Studio 서버 로그 정리 스크립트 (macOS LaunchAgent용, 로그인한 사용자로 실행)
#
# 정리 대상 (이 외 파일은 건드리지 않음):
#   1. ~/.lmstudio/server-logs/YYYY-MM/YYYY-MM-DD.N.log   (현재 버전, 날짜별)
#   2. ~/.lmstudio/logs/*.log                             (구 버전)
#   3. lmstudio-server-log.txt                            (구 버전, /tmp 및 사용자 $TMPDIR)
# ~/Library/Logs/LM Studio/main.log (앱 로그)는 서버 로그가 아니므로 기본값으로 삭제하지 않는다.
#
# 보관 정책: RETENTION_DAYS(기본 1) 일치면 "오늘"만 남기고 그보다 오래된 로그를 삭제한다.
#   - RETENTION_DAYS=1 (기본): 오늘 로그만 남김. 매일 00:00 실행 시 어제 로그가 지워짐.
#   - RETENTION_DAYS=7: 오늘을 포함해 최근 7일치만 남김.
#   - RETENTION_DAYS=0: 오늘 포함 모든 *.log 삭제 (실행 중 서버는 열린 파일 핸들을
#     유지하므로, 평소에는 1 이상 권장. 로테이션/재시작 전까지 새 로그가 안 쌓일 수 있음.)
#
# 실행 방법 (sudo 불필요. LaunchAgent가 현재 사용자로 실행하므로 $HOME 기준):
#   ~/Library/Scripts/lmstudio-log-cleaner.sh            # 실삭제
#   ~/Library/Scripts/lmstudio-log-cleaner.sh --dry-run  # 삭제 예정만 출력
#   LMSTUDIO_HOME=/Users/hyeonu/.lmstudio ./lmstudio-log-cleaner.sh --dry-run
#
# 사용자 이름 인자는 더 이상 받지 않는다. 다른 사용자의 홈을 정리하려면
# LMSTUDIO_HOME으로 해당 사용자의 ~/.lmstudio 경로를 명시한다.

set -u
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

DRY_RUN=0
RETENTION_DAYS="${RETENTION_DAYS:-1}"
LMSTUDIO_HOME="${LMSTUDIO_HOME:-}"

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help)
            printf 'Usage: %s [--dry-run]\n' "$0"
            exit 0 ;;
        *) printf 'ERROR: 알 수 없는 인자: %s (사용법: %s [--dry-run])\n' "$1" "$0" >&2; exit 1 ;;
    esac
    shift
done

# RETENTION_DAYS가 숫자가 아니면 기본값 1로 되돌린다.
# 10# 접두사로 앞에 0이 붙은 값(예: 007, 08)을 10진수로 정규화한다.
case "$RETENTION_DAYS" in
    ''|*[!0-9]*) RETENTION_DAYS=1 ;;
    *) RETENTION_DAYS=$((10#$RETENTION_DAYS)) ;;
esac

log() {
    printf '[%s] %s\n' "$(/bin/date '+%Y-%m-%d %H:%M:%S')" "$*"
}

# --- 홈 디렉터리 결정 -------------------------------------------------------
if [ -n "$LMSTUDIO_HOME" ]; then
    case "$LMSTUDIO_HOME" in
        /*) LMSTUDIO_DIR="$LMSTUDIO_HOME" ;;
        *) log "ERROR: LMSTUDIO_HOME은 절대 경로여야 합니다: $LMSTUDIO_HOME"; exit 1 ;;
    esac
    HOME_DIR="${LMSTUDIO_DIR%/.lmstudio}"
    [ "$HOME_DIR" = "$LMSTUDIO_DIR" ] && HOME_DIR="$(/usr/bin/dirname "$LMSTUDIO_DIR")"
elif [ -n "${HOME:-}" ] && [ -d "$HOME" ]; then
    HOME_DIR="$HOME"
    LMSTUDIO_DIR="$HOME/.lmstudio"
else
    # $HOME이 없거나 디렉터리가 아닌 경우(일부 launchd 환경 대비):
    # 현재 uid의 홈을 조회하고, 실패하면 /Users/$USER로 폴백한다.
    HOME_DIR=""
    if command -v python3 >/dev/null 2>&1; then
        HOME_DIR="$(python3 -c "import pwd,sys; print(pwd.getpwuid(int(sys.argv[1])).pw_dir)" "$(id -u)" 2>/dev/null || true)"
    fi
    [ -n "$HOME_DIR" ] || HOME_DIR="/Users/${USER:-}"
    [ -d "$HOME_DIR" ] || { log "ERROR: 홈 디렉터리를 찾을 수 없습니다 (HOME=${HOME:-<unset>}, USER=${USER:-<unset>})."; exit 1; }
    LMSTUDIO_DIR="$HOME_DIR/.lmstudio"
fi

case "$LMSTUDIO_DIR" in
    /*) ;;
    *) log "ERROR: LMSTUDIO_DIR이 절대 경로가 아닙니다: $LMSTUDIO_DIR"; exit 1 ;;
esac

if [ ! -d "$LMSTUDIO_DIR" ]; then
    log "SKIP: $LMSTUDIO_DIR 디렉터리가 없어 정리할 것이 없습니다."
    exit 0
fi

# --- 보관 기준 날짜 ---------------------------------------------------------
# RETENTION_DAYS=1이면 CUTOFF=오늘 (오늘보다 오래된 파일만 삭제).
# RETENTION_DAYS=7이면 CUTOFF=6일 전 (오늘 포함 7일치 유지).
# RETENTION_DAYS=0이면 날짜 비교 없이 전부 삭제.
TODAY="$(/bin/date +%Y-%m-%d)"
CUTOFF=""
if [ "$RETENTION_DAYS" -ne 0 ]; then
    CUTOFF="$(/bin/date -v -$((RETENTION_DAYS - 1))d +%Y-%m-%d)"
fi
log "Start: LMSTUDIO_DIR=$LMSTUDIO_DIR RETENTION_DAYS=$RETENTION_DAYS CUTOFF=${CUTOFF:-all} DRY_RUN=$DRY_RUN"

DELETED=0

delete_file() {
    if [ "$DRY_RUN" -eq 1 ]; then
        log "[dry-run] 삭제 예정: $1"
    else
        log "삭제: $1"
        /bin/rm -f -- "$1" || log "WARN: 삭제 실패: $1"
    fi
    DELETED=$((DELETED + 1))
}

# 파일명의 YYYY-MM-DD 부분(처음 10자)으로 보관 여부를 판단한다.
# 날짜 형식이 아닌 파일은 mtime(RETENTION_DAYS-1일보다 오래됨)으로 판단한다.
#   RETENTION_DAYS=1 -> mtime +0 (24시간보다 오래됨)
#   RETENTION_DAYS=7 -> mtime +6 (6일보다 오래됨)
should_delete() {
    local file="$1" date_part
    date_part="$(/usr/bin/basename "$file")"
    date_part="${date_part:0:10}"
    case "$date_part" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
            if [ "$RETENTION_DAYS" -eq 0 ]; then
                return 0
            fi
            [ "$date_part" \< "$CUTOFF" ]
            return $?
            ;;
    esac
    # 날짜 접두사가 없는 파일: mtime 기준
    if [ "$RETENTION_DAYS" -eq 0 ]; then
        return 0
    fi
    [ -n "$(/usr/bin/find "$file" -mtime +"$((RETENTION_DAYS - 1))" -print 2>/dev/null)" ]
}

clean_log_dir() {
    local dir="$1"
    [ -d "$dir" ] || return 0
    # 프로세스 치환(< <(...))을 써야 while 루프가 서브쉘에서 돌지 않아
    # DELETED 카운터가 유지된다. (파이프 | while 로 하면 카운터가 유실됨)
    while IFS= read -r file; do
        if should_delete "$file"; then
            delete_file "$file"
        fi
    done < <(/usr/bin/find "$dir" -type f -name '*.log' -print 2>/dev/null || true)
    # 비어진 월별 서브디렉터리만 정리. $dir 자체는 삭제하지 않는다.
    if [ "$DRY_RUN" -eq 0 ]; then
        /usr/bin/find "$dir" -mindepth 1 -type d -empty -delete 2>/dev/null || true
    else
        /usr/bin/find "$dir" -mindepth 1 -type d -empty -print 2>/dev/null | \
        while IFS= read -r dir; do
            log "[dry-run] 빈 디렉터리 삭제 예정: $dir"
        done
    fi
}

# --- 1) 현재 버전 서버 로그 --------------------------------------------------
clean_log_dir "$LMSTUDIO_DIR/server-logs"

# --- 2) 구 버전 ~/.lmstudio/logs/*.log ---------------------------------------
clean_log_dir "$LMSTUDIO_DIR/logs"

# --- 3) 구 버전 lmstudio-server-log.txt (단일 롤링 파일) --------------------
# 날짜가 파일명에 없으므로 mtime 기준만 적용한다.
legacy_tmp_files=()
[ -f "/tmp/lmstudio-server-log.txt" ] && legacy_tmp_files+=("/tmp/lmstudio-server-log.txt")
if [ -n "${TMPDIR:-}" ]; then
    [ -f "${TMPDIR}lmstudio-server-log.txt" ] && legacy_tmp_files+=("${TMPDIR}lmstudio-server-log.txt")
else
    # LaunchAgent 환경에서는 TMPDIR가 설정되지 않을 수 있으므로,
    # /var/folders를 탐색한다. (다른 사용자의 파일은 권한상 삭제되지 않음)
    while IFS= read -r file; do
        legacy_tmp_files+=("$file")
    done <<EOF
$(/usr/bin/find /var/folders -maxdepth 5 -type f -name 'lmstudio-server-log.txt' -print 2>/dev/null || true)
EOF
fi

# macOS 기본 bash 3.2에서는 빈 배열을 "${arr[@]}"로 전개하면 set -u와 충돌하므로
# 길이를 먼저 검사한다.
if [ "${#legacy_tmp_files[@]}" -gt 0 ]; then
    for file in "${legacy_tmp_files[@]}"; do
        if should_delete "$file"; then
            delete_file "$file"
        fi
    done
fi

log "Done: 삭제 ${DELETED}개 (dry-run=${DRY_RUN})"
exit 0
