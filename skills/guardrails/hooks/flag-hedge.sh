#!/usr/bin/env bash
# UserPromptSubmit: 사용자 말이 모호하면 — 범위를 줄이거나 미루는 말("그냥 둬" · "빼고" · "~만 확인하면") 또는
# 추측형 표현("~같아" · "~듯" · "아마" · "메이비") — 작업 전에 도메인을 다시 확인하고 물으라고 그 턴에 알린다. 막지 않는다.
#
# 왜 있는가
#   Claude 가 측정 결과를 보여준 직후, 사용자가 "그쪽은 그냥 그게 맞는 거 같고, 이쪽이 중요할 거 같아???" 라고 답했다.
#   Claude 는 이 말을 결정으로 받아 한쪽만 고쳤다. "그러면 다른 쪽은 지금 동작 그대로 남는다" 를 되짚지 않았고,
#   사용자 뜻은 그게 아니었다. 추측형 · 범위 축소 말은 결정이 아니라 확인을 바라는 말일 때가 많다.
#   ask-via-tool.sh(Stop)는 질문을 도구로 하게 만들고, 이 훅은 물어야 할 때 묻게 만든다.
#
# 걸리는 비율: 사람 입력 판정 2,898건 중 243건(8.4%, 실측). 대부분 부드러운 지시("~하면 될 거 같아")라
#   매번 묻게 하지 않는다 — 범위 축소 · 실측과 어긋남 · 두 갈래 해석일 때만 묻는다.
# 통과: Codex · claude -p (AskUserQuestion 을 쓸 수 없다)
# 판정부는 _scan-hedge.pl, 케이스 표는 tests/selftest.sh "flag-hedge 판정부"
source "$(dirname "$0")/_lib.sh"

[ "$HOOK_AGENT" = claude ] || { hook_trace flag-hedge skip "agent=$HOOK_AGENT"; exit 0; }
case "${CLAUDE_CODE_ENTRYPOINT:-cli}" in
  cli) ;;
  *) hook_trace flag-hedge skip "entrypoint=${CLAUDE_CODE_ENTRYPOINT}"; exit 0 ;;
esac

prompt="$(hook_field '.prompt' _HOOK_NONE)"
[ -n "$prompt" ] || { hook_trace flag-hedge skip "prompt 없음"; exit 0; }

found="$(printf '%s' "$prompt" | perl "$(dirname "$0")/_scan-hedge.pl")"
if [ -z "$found" ]; then
  hook_trace flag-hedge pass "모호한 말 없음"
  exit 0
fi
tab=$'\t'
kind="${found%%"$tab"*}"
hit="${found#*"$tab"}"
hook_trace flag-hedge HIT "${kind}: ${hit}"

if [ "$kind" = scope ]; then
  head="[모호성] 사용자 말이 범위를 줄이거나 미룬다: «${hit}»"
else
  head="[모호성] 사용자 말에 추측형 표현이 있다: «${hit}»"
fi
msg="${head}
작업에 들어가기 전에, 이 턴의 첫 행동으로:
1. 도메인 재확인 — 그 말이 건드리는 기능을 코드 · 데이터로 다시 확인하라. 무엇이 빠지거나 미뤄지고, 사용자에게 어떻게 보이는가.
   (예: \"목록 화면만 고치면 될 거 같아\" — 같은 정렬 함수를 상세 화면도 쓰는가)
2. 범위를 줄이거나 빼는 말 · 확인한 사실과 어긋나는 말 · 두 갈래로 읽히는 말이면
   → 그 결과를 한 줄로 되짚고(\"그러면 상세 화면은 예전 정렬 그대로 남습니다\") AskUserQuestion 으로 확인받은 뒤 진행하라.
3. 뜻이 분명하고 빠지는 것이 없으면 그대로 진행하라. 빠지는 것이 있으면 그 결과를 한 줄로 말하라.
4. 네 의견을 묻는 말이면 질문하지 말고 이유를 붙여 추천하라. 사실을 짐작한 말이면 조회로 확인하고 진행하라."

jq -n --arg c "$msg" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $c}}'
exit 0
