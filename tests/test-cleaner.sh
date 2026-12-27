#!/bin/bash
# lmstudio-log-cleaner.sh의 삭제/유지 정책을 가짜 홈에서 검증한다.
# 실제 ~/.lmstudio에는 손대지 않는다. 사용법: ./tests/test-cleaner.sh

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLEANER="$ROOT/lmstudio-log-cleaner.sh"
FAKE_HOME="$(/usr/bin/mktemp -d)"
LMSTUDIO_DIR="$FAKE_HOME/.lmstudio"
FAILURES=0

cleanup() { /bin/rm -rf "$FAKE_HOME"; }
trap cleanup EXIT

check_exists() {
    if [ -e "$1" ]; then printf 'PASS: 유지됨  %s\n' "$2"; else printf 'FAIL: 삭제됨(예상: 유지) %s\n' "$2"; FAILURES=$((FAILURES + 1)); fi
}
check_gone() {
    if [ -e "$1" ]; then printf 'FAIL: 남아 있음(예상: 삭제) %s\n' "$2"; FAILURES=$((FAILURES + 1)); else printf 'PASS: 삭제됨  %s\n' "$2"; fi
}

TODAY="$(/bin/date +%Y-%m-%d)"
YESTERDAY="$(/bin/date -v -1d +%Y-%m-%d)"
OLD="$(/bin/date -v -8d +%Y-%m-%d)"
OLD_MONTH="$(/bin/date -v -40d +%Y-%m-%d)"
TODAY_MONTH="$(/bin/date +%Y-%m)"
YESTERDAY_MONTH="$(/bin/date -v -1d +%Y-%m)"
OLD_MONTH_DIR="$(/bin/date -v -40d +%Y-%m)"

# 픽스처: 현재 버전 (날짜별 .log)
mkdir -p "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH" "$LMSTUDIO_DIR/server-logs/$YESTERDAY_MONTH" \
         "$LMSTUDIO_DIR/server-logs/$OLD_MONTH_DIR"
/usr/bin/touch "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.1.log" \
           "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.2.log" \
           "$LMSTUDIO_DIR/server-logs/$YESTERDAY_MONTH/$YESTERDAY.1.log" \
           "$LMSTUDIO_DIR/server-logs/$OLD_MONTH_DIR/$OLD_MONTH.1.log" \
           "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/keep.txt"
# 픽스처: 구 버전 ~/.lmstudio/logs (날짜 접두사 있음/없음, mtime으로 오래 만듦)
mkdir -p "$LMSTUDIO_DIR/logs"
/usr/bin/touch "$LMSTUDIO_DIR/logs/$TODAY.1.log" "$LMSTUDIO_DIR/logs/legacy.log"
# 픽스처: 모델/설정은 절대 건드리지 않아야 함
/usr/bin/touch "$LMSTUDIO_DIR/settings.json"

run() { # $1=RETENTION_DAYS, 나머지 인자는 스크립트에 그대로 전달
    local retention="$1"; shift
    RETENTION_DAYS="$retention" LMSTUDIO_HOME="$LMSTUDIO_DIR" bash "$CLEANER" "$@"
}

printf '== LaunchAgent 방식: LMSTUDIO_HOME 없이 HOME으로 홈을 찾음 ==\n'
HOME="$FAKE_HOME" RETENTION_DAYS=1 bash "$CLEANER" --dry-run > "$FAKE_HOME/home.log" 2>&1
grep -q "$YESTERDAY.1.log" "$FAKE_HOME/home.log" || { printf 'FAIL: HOME 폴백에서 어제 로그가 대상이 아님\n'; FAILURES=$((FAILURES + 1)); }
grep -q "LMSTUDIO_DIR=$LMSTUDIO_DIR" "$FAKE_HOME/home.log" || { printf 'FAIL: HOME 폴백에서 LMSTUDIO_DIR가 다름\n'; FAILURES=$((FAILURES + 1)); }

printf '== 기본값 RETENTION_DAYS=1 (오늘만 남김) ==\n'
run 1 --dry-run > "$FAKE_HOME/dry.log" 2>&1
grep -q "$YESTERDAY.1.log" "$FAKE_HOME/dry.log" || { printf 'FAIL: dry-run에서 어제 로그가 대상이 아님\n'; FAILURES=$((FAILURES + 1)); }
check_exists "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.1.log" "dry-run 후 오늘 로그 유지"

run 1 > /dev/null
check_exists "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.1.log" "오늘 로그"
check_exists "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.2.log" "오늘 로그(2회차)"
check_gone "$LMSTUDIO_DIR/server-logs/$YESTERDAY_MONTH/$YESTERDAY.1.log" "어제 로그"
check_gone "$LMSTUDIO_DIR/server-logs/$OLD_MONTH_DIR/$OLD_MONTH.1.log" "40일 전 로그"
check_exists "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/keep.txt" "비-log 파일"
check_exists "$LMSTUDIO_DIR/settings.json" "settings.json"
check_exists "$LMSTUDIO_DIR/server-logs" "server-logs 루트 디렉터리"
# 40일 전 월은 오늘과 반드시 다른 월이므로, 그 디렉터리가 비어 지워졌는지 확인한다.
# (어제와 오늘은 같은 월일 수 있어 그 월 디렉터리는 오늘 로그 때문에 남아야 한다.)
if [ ! -d "$LMSTUDIO_DIR/server-logs/$OLD_MONTH_DIR" ]; then
    printf 'PASS: 빈 월별 디렉터리 정리됨\n'
else
    printf 'FAIL: 빈 월별 디렉터리가 남아 있음: %s\n' "$OLD_MONTH_DIR"; FAILURES=$((FAILURES + 1))
fi

printf '== RETENTION_DAYS=0 (전부 삭제) ==\n'
run 0 > /dev/null
check_gone "$LMSTUDIO_DIR/server-logs/$TODAY_MONTH/$TODAY.1.log" "오늘 로그(0일 보관)"
check_gone "$LMSTUDIO_DIR/logs/$TODAY.1.log" "구 버전 오늘 로그(0일 보관)"
check_exists "$LMSTUDIO_DIR/settings.json" "settings.json(0일 보관에서도 유지)"

printf '== LaunchAgent는 사용자 이름 인자를 받지 않음 ==\n'
# 데몬 시절의 인자 방식(hyeonu)을 쓰면 거부되어야 한다.
if bash "$CLEANER" hyeonu > /dev/null 2>&1; then
    printf 'FAIL: 사용자 이름 인자가 허용됨\n'; FAILURES=$((FAILURES + 1))
else
    printf 'PASS: 사용자 이름 인자 거부됨\n'
fi
if bash "$CLEANER" --bogus > /dev/null 2>&1; then
    printf 'FAIL: 알 수 없는 옵션이 허용됨\n'; FAILURES=$((FAILURES + 1))
else
    printf 'PASS: 알 수 없는 옵션 거부됨\n'
fi

if [ "$FAILURES" -eq 0 ]; then
    printf '\n전체 통과\n'
else
    printf '\n%d개 실패\n' "$FAILURES"
    exit 1
fi
