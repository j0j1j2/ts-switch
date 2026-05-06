# ts-switch

macOS에서 **Tailscale ↔ Headscale 프로필 사이를 OAuth 재인증 없이** 빠르게 전환하기 위한 작은 CLI.

## 무엇을 해결하나

Tailscale 공식 macsys (System Extension) 빌드는 두 개 이상의 프로필을 동시에
keychain에 저장해 둔다. 그래서 `tailscale switch <id>` 한 번이면 컨트롤 서버가
다른 프로필(예: 개인 `controlplane.tailscale.com` ↔ 회사 `headscale.your.co`)
간에도 자격증명은 유지된 채로 전환되어야 한다.

문제는 macsys 시스템 확장이 **실행 중에는 직전 프로필의 control URL/DNS/route 상태를 메모리에 그대로 들고 있다**는 점이다.
그래서 `tailscale switch` 후에도 연결이 끊기거나 잘못된 컨트롤 서버에 매달려 있는 일이 생긴다.
사용자 입장에선 어쩔 수 없이 `tailscale login --force-reauth` 로 다시 OAuth를 밟게 되고,
그러면 다른 프로필의 자격증명도 같이 무효화되어 양쪽 모두 처음부터 인증을 다시 해야 한다.

`ts-switch`는 다음을 한 번에 해서 이 문제를 우회한다:

1. `tailscale switch <id>` — keychain의 활성 프로필 포인터 변경
2. Tailscale GUI 종료 (`osascript`)
3. 시스템 확장(`io.tailscale.ipn.macsys.network-extension`)에 SIGTERM
4. `open -a Tailscale` 로 다시 띄움 → 시스템 확장이 새 프로필로 콜드 스타트

자격증명은 keychain에 그대로 남아 있어서 두 프로필을 무한히 왕복할 수 있고,
어느 쪽도 OAuth/auth-key를 다시 입력할 필요가 없다.

## 동작 환경

- macOS, Apple 표준판 Tailscale.app (macsys 빌드 — 다운로드: <https://tailscale.com/download>)
- `tailscale` CLI (`/usr/local/bin/tailscale` 보통 설치됨)
- `sudo` (시스템 확장 재시작 시 한 번 비밀번호)

> Homebrew tailscaled 데몬이나 Mac App Store sandbox 빌드에선 검증하지 않았다.
> 다만 `bounce_daemon` 부분만 자기 환경에 맞게 고치면 똑같이 쓸 수 있을 거다.

## 설치

```sh
git clone <this-repo> ts-switch && cd ts-switch
./install.sh           # ~/.local/bin (또는 /opt/homebrew/bin)에 symlink
ts-switch help
```

또는 그냥 PATH 어딘가에 심볼릭 링크 거는 것도 괜찮다.

## 사용법

### 1) 기존 프로필을 한 번 둘러보고 별칭 붙이기

```sh
$ ts-switch list
  ALIAS   ID    TAILNET                ACCOUNT
* —       abcd  you@example.com        you@example.com
  —       1234  headscale.example.com  your-username

$ ts-switch alias personal abcd
✓ alias 'personal' → abcd

$ ts-switch alias work 1234
✓ alias 'work' → 1234
```

또는 `ts-switch init` 으로 휴리스틱 자동 추천을 받을 수도 있다.

### 2) 전환

```sh
$ ts-switch use work
• tailscale switch → 1234
• quitting Tailscale GUI…
• stopping system extension (pid 12345)…
• launching Tailscale.app …
✓ system extension is back up

work  (1234)  headscale.example.com — your-username
(verify with: tailscale status)
```

원본 ID(`1234`), 별칭(`work`), 또는 tailnet 부분 문자열(`headscale`) 중 어느 걸로 호출해도 된다.

### 3) 두 프로필 추가하기 (처음 한 번)

이미 두 프로필이 keychain에 등록되어 있다면 이 단계는 건너뛰어도 된다.
없다면 처음 한 번씩만 평소처럼 로그인하면 끝:

```sh
# 개인 Tailscale (이미 로그인 되어 있다면 패스)
tailscale up

# 회사 Headscale 프로필 추가 — 한 번만 OAuth/사전등록키
tailscale login --login-server=https://headscale.your.company --force-reauth=false
```

> `--force-reauth=false` 가 핵심. 단순히 새 컨트롤 서버를 사용하는 추가 프로필을 만들 뿐
> 기존 프로필 자격증명은 손대지 않는다.

이후로는 영원히 `ts-switch use personal` / `ts-switch use work` 만 쓰면 된다.

## 명령 한눈에 보기

| 명령 | 설명 |
| --- | --- |
| `ts-switch list` | 모든 프로필 표시 (별칭, * = 활성) |
| `ts-switch use <name\|id>` | 프로필 전환 + 데몬 재시작 |
| `ts-switch current` | 현재 활성 프로필 |
| `ts-switch alias <name> <id>` | 별칭 설정 |
| `ts-switch unalias <name>` | 별칭 제거 |
| `ts-switch reload` | 프로필은 그대로 두고 데몬만 재시작 |
| `ts-switch init` | 기존 프로필 기준 별칭 자동 제안 |
| `ts-switch doctor` | 진단 정보 (CLI 경로, 프로세스 상태, 프로필 목록) |

## 동작 메커니즘 (자세히)

`security dump-keychain /Library/Keychains/System.keychain | grep tailscale` 해 보면 다음이 보인다:

```
"acct"="tailscale-machinekey"
"acct"="tailscale-profiles"
"acct"="tailscale-current-profile"
"acct"="tailscale-id-profile-abcd"
"acct"="tailscale-id-profile-1234"
```

- `tailscale-id-profile-XXXX` : 각 프로필의 전체 state (control URL, node key, prefs, …)
- `tailscale-profiles` : 등록된 프로필 ID 리스트
- `tailscale-current-profile` : 활성 프로필 포인터

`tailscale switch <id>` 는 마지막 항목만 갱신한다. 이건 LocalAPI 호출이 됐든 뭐든
시스템 확장에 그대로 반영되지 않을 때가 있다. 그래서 시스템 확장을 한 번 죽이는 게
가장 확실한 방법이고, 이 도구가 하는 게 정확히 그 일이다.

## 안전성

- keychain은 건드리지 않는다. (백업/복원 X, 직접 수정 X)
- 파일 시스템에 쓰는 건 `~/.config/ts-switch/aliases` (단순 `name=id` 라인) 뿐.
- root 권한은 시스템 확장에 SIGTERM 보낼 때만 쓰인다.
- 무엇이 잘못되어도 `open -a Tailscale` 한 줄로 원상복구된다.

## 라이선스

[MIT](./LICENSE)
