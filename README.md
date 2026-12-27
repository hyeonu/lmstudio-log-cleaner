# LM Studio 서버 로그 매일 삭제 (macOS LaunchAgent)

매일 정해진 시각(기본 00:00)에 LM Studio의 **서버 로그만** 삭제하는 LaunchAgent입니다.
로그인한 사용자 세션에서만, 그 사용자로 실행됩니다. `sudo` 없이 설치하고
사용자 홈(`$HOME`) 기준으로 동작합니다.

> 이 머신에서 실제 확인한 경로 기준입니다 (LM Studio 0.3.x).
> `~/Library/Logs/LM Studio/main.log`는 앱 로그라 기본값으로 삭제하지 않습니다.

## 설치

```bash
./install.sh                        # 기본: 매일 00:00 실행, 보관 1일 (RunAtLoad=false)
./install.sh --run-at-load          # 로그인할 때마다도 즉시 실행 (RunAtLoad=true)
./install.sh --retention-days 7     # 보관 정책: 오늘 포함 최근 7일치만 남김
./install.sh --schedule 03:30       # 실행 시각 지정 (기본 00:00)
./install.sh --help                 # 옵션 설명
```

설치하면 다음이 됩니다.

- 스크립트 → `~/Library/Scripts/lmstudio-log-cleaner.sh` (755)
- plist → `~/Library/LaunchAgents/com.local.lmstudio-log-cleaner.plist` (644)
- `__HOME__`, `__RUN_AT_LOAD__`, `__RETENTION_DAYS__`, `__SCHEDULE_HOUR__`/`__SCHEDULE_MINUTE__`가 치환된 뒤
  `plutil -lint` 검증, 설치된 스케줄·`RunAtLoad`·`RETENTION_DAYS` 값도 확인
- 에이전트 부트스트랩: `launchctl bootstrap gui/$(id -u) ...`
- 실행 로그: `~/Library/Logs/lmstudio-log-cleaner.log`

### RunAtLoad 옵션

| 방법 | 동작 |
| --- | --- |
| `./install.sh` (기본) / `--no-run-at-load` | 매일 `--schedule` 시각만 실행 |
| `./install.sh --run-at-load` | 로그인할 때마다 즉시 실행 (설정한 시각에도 실행) |
| `./install.sh --run-at-load=true` / `--run-at-load=false` | 명시적 값 지정 |
| `RUN_AT_LOAD=1 ./install.sh` | 환경변수 지정 (CLI 옵션이 우선) |

### 스케줄 옵션

실행 시각은 설치 시 `--schedule`로 지정합니다. `StartCalendarInterval`의 `Hour`/`Minute`로
치환되며, 하루에 한 번 실행됩니다.

| 방법 | 동작 |
| --- | --- |
| `./install.sh` (기본) | 매일 00:00 실행 |
| `./install.sh --schedule 03:30` | 매일 03:30 실행 |
| `./install.sh --schedule=23:15` | 위와 동일 (`00:00`–`23:59`, 두 자리 필수) |
| `SCHEDULE=03:30 ./install.sh` | 환경변수 지정 (CLI 옵션이 우선) |

바꾸려면 해당 옵션으로 설치 스크립트를 다시 실행하세요. 예: `./install.sh --schedule 03:30`

`--run-at-load`로 설치하면 부트스트랩 직후에도 한 번 실행됩니다. 따라서
설치 시점에 `RETENTION_DAYS` 정책에 따라 그날은 아닌 오래된 로그가 즉시
삭제될 수 있습니다 (기본 `RETENTION_DAYS=1`이면 오늘 로그는 유지됨).
끄려면 `./install.sh`를 다시 실행하세요.

### 보관 정책 옵션

보관 일수는 설치 시 `--retention-days`로 지정합니다. plist를 직접 고칠 필요는 없습니다.

| 방법 | 동작 |
| --- | --- |
| `./install.sh` (기본) | 보관 1일 (오늘만 남김) |
| `./install.sh --retention-days 7` | 오늘 포함 최근 7일치만 남김 |
| `./install.sh --retention-days=0` | 오늘 포함 전부 삭제 |
| `RETENTION_DAYS=7 ./install.sh` | 환경변수 지정 (CLI 옵션이 우선) |

바꾸려면 해당 옵션으로 설치 스크립트를 다시 실행하세요. 예: `./install.sh --retention-days 7`

## 동작

### 삭제 대상

| 대상 | 비고 |
| --- | --- |
| `~/.lmstudio/server-logs/YYYY-MM/YYYY-MM-DD.N.log` | 현재 버전, 날짜별 회전 로그 |
| `~/.lmstudio/logs/*.log` | 구 버전 |
| `lmstudio-server-log.txt` (`/tmp`, 사용자 `$TMPDIR`) | 구 버전, 단일 롤링 파일 |

모델, 설정(`settings.json`), 대화 기록 등은 건드리지 않습니다.
비어진 월별 디렉터리(`2026-08/` 등)만 정리하고, `server-logs/` 자체는 남깁니다.

### 보관 정책

`RETENTION_DAYS`는 오늘을 포함해 남길 일수입니다. 기본값 `1`이면 매일 실행 시
어제 로그부터 삭제됩니다. 서버가 실행 중이어도 파일 삭제(unlink)는 안전하며,
LM Studio가 다음 회전/재시작 시 새 파일을 만듭니다.

| `RETENTION_DAYS` | 동작 |
| --- | --- |
| `1` (기본) | 오늘 로그만 남김 |
| `7` | 오늘 포함 최근 7일치만 남김 |
| `0` | 오늘 포함 전부 삭제 (실행 중 서버의 열린 파일 핸들 주의) |

## 테스트 / 수동 실행

설치 전에, 실제 홈에는 손대지 않는 테스트를 먼저 실행할 수 있습니다.

```bash
./tests/test-cleaner.sh
```

설치 후:

```bash
# 삭제 예정만 출력 (실삭제 없음)
~/Library/Scripts/lmstudio-log-cleaner.sh --dry-run

# 지금 바로 한 번 실행
launchctl kickstart -k gui/$(id -u)/com.local.lmstudio-log-cleaner

# 상태 / 실행 로그 확인
launchctl print gui/$(id -u)/com.local.lmstudio-log-cleaner
tail -f ~/Library/Logs/lmstudio-log-cleaner.log
ls -lh ~/.lmstudio/server-logs/*/
```

## 제거

```bash
./uninstall.sh
```

에이전트와 스크립트만 제거되며, 이미 쌓인 LM Studio 로그 파일은 그대로 남습니다.

## 파일 구성

```
com.local.lmstudio-log-cleaner.plist  # LaunchAgent 정의 템플릿 (__HOME__/__RUN_AT_LOAD__/__RETENTION_DAYS__/__SCHEDULE_*__ 치환 대상)
lmstudio-log-cleaner.sh               # 실제 삭제 스크립트 (--dry-run 지원)
install.sh                            # 설치: ~/Library/Scripts + ~/Library/LaunchAgents
uninstall.sh                          # 제거 (로그 파일은 건드리지 않음)
tests/test-cleaner.sh                 # 가짜 홈에서 삭제/유지 정책 검증
```

## 주의사항

- LaunchAgent는 로그인한 세션에서만 실행됩니다. 실행 시각에 로그아웃 상태이면
  해당 실행은 다음 실행 시각까지 기다릴 수 있습니다. 로그인할 때마다 실행하려면
  `./install.sh --run-at-load`로 설치하세요.
- `RunAtLoad`는 기본값으로 꺼두었습니다. 정해진 시각 실행만으로 충분하므로,
  로그인 시 하루치 로그가 조기 삭제되는 일을 방지합니다.
- `TMPDIR`가 설정되지 않은 launchd 환경에서는 스크립트가 `/var/folders`를
  탐색해 구 버전 `lmstudio-server-log.txt`를 찾습니다.
  다른 사용자의 파일은 권한상 삭제되지 않습니다.
