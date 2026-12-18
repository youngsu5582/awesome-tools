#!/usr/bin/env bash
# UserPromptSubmit: 매 턴 사용자 입력 옆에 한국어 응답 지시 한 줄을 붙인다. 막지 않는다.
#
# 왜 있는가
#   한국어 지시(CLAUDE.md · 메모리)는 세션 맨 앞에 한 번 들어오고, 시스템 프롬프트 · 도구 설명 · 도구 결과는 거의 영어다.
#   세션이 길어질수록 지시가 멀어져 응답이 영어로 샌다(한 세션 실측: 첫 23턴 0건 → 이후 137턴 중 26턴).
#   korean-reply.sh(Stop)는 나간 답을 검사해 돌려보내고, 이 훅은 지시를 가장 가까운 자리에 둬 처음부터 한국어로 쓰게 한다.
# 통과: Codex · claude -p
source "$(dirname "$0")/_lib.sh"

[ "$HOOK_AGENT" = claude ] || { hook_trace korean-turn skip "agent=$HOOK_AGENT"; exit 0; }
case "${CLAUDE_CODE_ENTRYPOINT:-cli}" in
  cli) ;;
  *) hook_trace korean-turn skip "entrypoint=${CLAUDE_CODE_ENTRYPOINT}"; exit 0 ;;
esac

hook_trace korean-turn add "한국어 지시"
jq -n --arg c "[언어] 이번 턴의 진행 문장 · 최종 답 · AskUserQuestion 문구는 모두 한국어로 쓴다. 영어 도구 출력 · 알림을 읽은 직후에도 첫 문장부터 한국어다. 코드 · 명령 · 식별자 · 로그 원문만 그대로 둔다." \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $c}}'
exit 0
