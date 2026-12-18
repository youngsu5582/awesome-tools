# korean-reply

설정에 "한국어로 답하라" 를 적어도 Claude 는 영어로 샌다. 시스템 프롬프트 · 도구 설명 · 도구 결과가 거의 영어라서, 세션이 길어질수록 그리고 영어 출력을 읽은 직후일수록 응답이 따라간다.
이 플러그인은 지시를 매 턴 가장 가까운 자리에 두고, 그래도 영어로 끝난 턴은 한 번 돌려보낸다.

| hook | 언제 | 하는 일 |
|---|---|---|
| `korean-turn` | 사용자 입력마다 | 입력 옆에 한국어 응답 지시 한 줄을 붙인다. 막지 않는다 |
| `korean-reply` | 턴을 끝낼 때 | 이번 턴의 응답 본문(중간 진행 문장 포함)에 한국어가 아닌 조각이 있으면 한 번 돌려보내 다시 쓰게 한다 |

> 개인 하네스에서 쓰던 hook 을 옮겨 왔다. 앞으로는 이 폴더가 원본이다.

## 설치

```text
/plugin marketplace add youngsu5582/awesome-tools
/plugin install korean-reply@awesome-tools
```

필요한 것: `bash` · `jq` · `python3`

## 돌려보내는 모습

```
응답 본문이 한국어가 아니다: 한글 비율 0% — «The rebase went through with no conflicts. Before pushing, I am checking the new»
  → 같은 내용을 한국어로 다시 써라. 코드 · 명령 · 식별자 · 로그 원문은 그대로 둔다.
  → 영어 도구 출력(AWS · 문서 · 하위 에이전트 보고)을 읽은 직후에 특히 샌다. 그 뒤 첫 문장부터 한국어로 쓴다.
```

Stop hook 이 `exit 2` 로 끝나면 Claude Code 는 턴을 끝내지 않고 이 글을 Claude 에게 돌려준다.

## 판정

1. 코드 블록 · 인라인 코드 · URL · 경로 · 식별자(camelCase · PascalCase · kebab-case · 점 표기 · 상수)를 걷어 낸다
2. 남은 글자 중 한글 비율이 **25% 미만**이면 영어로 본다. 남은 글자가 40자 미만인 짧은 조각은 보지 않는다
3. 이번 턴(마지막 사람 입력 뒤)의 본문 조각을 전부 본다. 최종 답만 한국어이고 중간 진행 문장이 영어여도 잡는다

기준값 25% 는 3주 운영 기록에서 정했다. 돌려보낸 124건 중 121건이 한글 0~9% 였고, 진짜 영어의 최댓값은 18%, 유일한 오탐은 29% 였다.

## 통과하는 경우

- 이미 한 번 돌려보낸 턴(`stop_hook_active`) — 같은 턴을 계속 돌려보내지 않는다
- `claude -p` 같은 비대화형 실행(`CLAUDE_CODE_ENTRYPOINT` 가 `cli` 가 아닐 때)
- Codex(`HOOK_AGENT=codex`)

## 판정 기록

모든 판정을 한 줄씩 남긴다. 기본 위치는 `~/.harness-runs/hook-trace/<년-월>.log` 이고, `HOOK_TRACE` 로 바꿀 수 있다.

```
2026-12-18T11:05:02	korean-reply	BLOCK	한글 비율 0% — «The rebase went through …»	stdin=yes	agent=claude	session=…	wt=my-repo
2026-12-18T11:05:40	korean-reply	pass	한국어	stdin=yes	agent=claude	session=…	wt=my-repo
```

## 자가 테스트

hook 은 고치는 즉시 모든 세션에 적용된다. 고치기 전에 먼저 돌린다.

```bash
bash tests/selftest.sh
```

## 못 잡는 것

- 띄어 쓴 영어 고유명사가 아주 많은 한국어 문장은 한글 비율이 낮게 잡힌다. 실측 오탐(29%)은 통과하지만 그보다 낮으면 걸릴 수 있다
- 돌려보내는 것은 한 번뿐이다. 다시 영어로 끝나면 통과한다
- Stop 이 최종 답이 기록에 쓰이기 전에 돌 때가 있어 최대 1.5초 기다린다. 입력에 `last_assistant_message` 가 오면 그것도 함께 본다

## 라이선스

MIT
