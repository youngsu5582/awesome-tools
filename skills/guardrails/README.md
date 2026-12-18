# guardrails

말로 한 규칙은 잊힌다. `CLAUDE.md` 에 "브랜치 바꾸지 마라", "물을 땐 질문 도구로 물어라" 라고 적어도 Claude 는 가끔 잊는다.
이 플러그인은 그중 네 가지를 hook 으로 지키게 한다. 둘은 막고, 하나는 돌려보내고, 하나는 알린다.

| hook | 언제 | 하는 일 |
|---|---|---|
| `guard-worktree` | Bash 실행 전 | `git checkout <브랜치>` · `git switch <브랜치>` 를 막고 worktree 를 쓰라고 돌려준다. 파일 복원(`--`) · 새 브랜치(`-b`) · 충돌 해결(`--ours`)은 통과 |
| `guard-secret` | 파일 쓰기 전 | 저장소에 들어갈 파일에 토큰 · 키(AWS · GitHub · Slack · Atlassian · Anthropic · OpenAI · Google · JWT · 개인키 · `KEY=값`)를 쓰면 막는다. 저장소 밖 · gitignore 된 파일은 통과 |
| `flag-hedge` | 사용자 입력마다 | 말이 모호하면("~같아" · "아마" · "그냥 둬" · "~만 고치면") 작업 전에 도메인을 다시 확인하고, 범위가 줄거나 두 갈래로 읽히면 질문 도구로 확인하라고 그 턴에 알린다. 막지 않는다 |
| `ask-via-tool` | 턴을 끝낼 때 | 응답이 글로 묻고 끝나면("…할까요?", "…알려 주세요") 한 번 돌려보내 AskUserQuestion 으로 다시 묻게 한다 |

> 개인 하네스에서 쓰던 hook 을 옮겨 왔다. 0.2.0 부터는 이 폴더가 원본이다. 버전과 날짜는 `SNAPSHOT` 에 있다.

## 설치

```text
/plugin marketplace add youngsu5582/awesome-tools
/plugin install guardrails@awesome-tools
```

필요한 것: `bash` · `perl` · `jq` · `git` (macOS 기본 bash 3.2 에서도 돈다)

## 동작 모습

### guard-worktree

```
$ echo '{"tool_input":{"command":"git checkout develop && git log --oneline -3"}}' | bash hooks/guard-worktree.sh; echo "exit $?"
차단: 브랜치 전환 대신 worktree 를 쓴다 — `git checkout develop`
  git worktree add ../{name} {branch}
  파일 복원 목적이면 'git checkout -- <path>' 형태로 쓰라 (통과한다).
exit 2
```

`exit 2` 로 끝나면 Claude Code 는 그 도구를 실행하지 않고, stderr 를 Claude 에게 돌려준다. Claude 는 그걸 읽고 다른 방법을 찾는다.

판정은 정규식 한 줄로 하지 않는다.

1. heredoc 본문과 따옴표 안의 글자를 지운다 — 문서 문장이나 커밋 메시지 속 `git checkout` 을 명령으로 읽지 않는다
2. `;` `&&` `|` 로 명령을 조각내고, 조각의 첫 단어가 `git` 이고 다음이 `checkout` · `switch` 인 것만 본다
3. 브랜치를 안 바꾸는 경우는 통과시킨다 — 파일 복원(`--`), 충돌 해결(`--ours`), 커밋의 파일 꺼내기, 새 브랜치 만들기(`-b`)

### guard-secret

```
차단: 저장소 파일에 GitHub 토큰 모양의 값을 쓰려 한다 — ~/my-repo/config.yml
  시크릿은 커밋될 수 있는 파일에 두지 않는다. 환경변수 · gitignore 된 파일 · 저장소 밖(세션 임시 폴더 등)에 두고, 문서에는 이름이나 경로만 남겨라.
  테스트 데이터라면 실제 값 모양이 아닌 가짜 값(예: "test-token")으로 바꿔라.
```

시크릿이 새는 길은 커밋이다. 그래서 **커밋될 수 있는 파일만** 본다. 대상 파일이 git 저장소 밖이거나 gitignore 에 걸리면 내용을 보지 않고 통과시킨다.
처음 판은 모든 파일을 봤는데, 실측 차단 16건 중 대부분이 세션 임시 폴더에 토큰을 저장하려던 것이었다. 토큰을 둬야 할 자리를 막고 있었다.
값은 어디에도 출력하지 않는다. 차단 문구와 판정 기록에는 패턴 이름만 남는다.

### flag-hedge

```
[모호성] 사용자 말에 추측형 표현이 있다: «목록 화면만 고치면 될 거 같아»
작업에 들어가기 전에, 이 턴의 첫 행동으로:
1. 도메인 재확인 — 그 말이 건드리는 기능을 코드 · 데이터로 다시 확인하라. …
2. 범위를 줄이거나 빼는 말 · 확인한 사실과 어긋나는 말 · 두 갈래로 읽히는 말이면
   → 그 결과를 한 줄로 되짚고 AskUserQuestion 으로 확인받은 뒤 진행하라.
3. 뜻이 분명하고 빠지는 것이 없으면 그대로 진행하라. …
4. 네 의견을 묻는 말이면 질문하지 말고 이유를 붙여 추천하라. …
```

추측형 · 범위 축소 말은 결정이 아니라 확인을 바라는 말일 때가 많다. 계기는 "그쪽은 그냥 그게 맞는 거 같고, 이쪽이 중요할 거 같아???" 를 결정으로 받아 한쪽만 고친 일이다.
사람 입력의 8% 남짓에서 걸린다. 대부분 부드러운 지시라 매번 묻게 하지 않고, 범위가 줄거나 사실과 어긋나거나 두 갈래로 읽힐 때만 묻게 한다.
붙여 넣은 글 · 코드 블록 · 인라인 코드 · 따옴표 · 인용(`>`) 안의 말은 지금 하는 말이 아니라서 보지 않는다.

## 판정 기록

모든 판정을 한 줄씩 남긴다. 기본 위치는 `~/.harness-runs/hook-trace/<년-월>.log` 이고, `HOOK_TRACE` 로 바꿀 수 있다.

```
2026-11-22T16:44:31	guard-worktree	pass		stdin=yes	agent=claude	session=…	wt=my-repo
2026-11-22T16:45:12	guard-worktree	BLOCK	git checkout develop	stdin=yes	agent=claude	session=…	wt=my-repo
```

- `stdin=yes` — hook 이 입력을 실제로 받았는지. 입력을 못 읽고 조용히 `exit 0` 하는 hook 은 있어도 없는 것이다
- `session=` · `wt=` — 어느 대화 · 어느 작업 폴더의 판정인지 (입력에 있을 때만)
- 차단 횟수를 효과로 읽지는 않는다. 같은 시도의 반복과 잘못 막은 것이 섞여 있다

## 자가 테스트

hook 은 고치는 즉시 모든 세션에 적용된다. 고치기 전에 먼저 돌린다.

```bash
bash tests/selftest.sh
```

## 못 잡는 것

- `bash -c "git checkout develop"` — 따옴표 안을 지우는 단계에서 같이 지워진다
- `echo $(git checkout develop)` — `$( )` 는 조각을 나누는 기준에 없다
- `ask-via-tool` 은 한 번만 돌려보낸다. Claude 가 안내를 무시하고 다시 끝내면 통과한다
- `guard-secret` 은 Edit · Write 만 본다. Bash 로 파일을 쓰면(`echo … > file`) 보지 못한다. 커밋 전 검사(pre-commit · push protection)와 함께 쓴다
- `guard-secret` 은 gitignore 된 파일을 믿는다. 나중에 `git add -f` 로 넣으면 막지 못한다
- `flag-hedge` 는 알리기만 한다. 질문할지는 Claude 가 정한다

## 라이선스

MIT
