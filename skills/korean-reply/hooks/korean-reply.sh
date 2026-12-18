#!/usr/bin/env bash
# Stop: 이번 턴의 응답 본문이 한국어가 아니면 한 번 돌려보내 한국어로 다시 쓰게 한다.
#
# 왜 있는가
#   설정(language: Korean) · CLAUDE.md · 메모리만으로는 지켜지지 않았다.
#   한 세션에서 영어 응답 15턴 · 사용자 "한글로 설명" 요청 10회 안팎 — 영어 도구 출력을 읽은 직후에 샌다.
#   그래서 말로 한 지시 대신 Stop 훅으로 기계 판정한다. 실측: 돌려보낸 124건 중 121건이 한글 비율 0~9%(진짜 영어).
#
# 판정 대상 = 이번 턴(마지막 사람 입력 뒤)의 assistant 본문 조각 전부 — 중간 진행 문장도 본다.
# 통과: stop_hook_active(이미 한 번 돌려보냈다) · Codex · claude -p
# 판정부는 _scan-language.py, 케이스 표는 tests/selftest.sh
source "$(dirname "$0")/_lib.sh"

[ "$HOOK_AGENT" = claude ] || { hook_trace korean-reply skip "agent=$HOOK_AGENT"; exit 0; }
case "${CLAUDE_CODE_ENTRYPOINT:-cli}" in
  cli) ;;
  *) hook_trace korean-reply skip "entrypoint=${CLAUDE_CODE_ENTRYPOINT}"; exit 0 ;;
esac
if [ "$(hook_field '.stop_hook_active' _HOOK_NONE)" = true ]; then
  hook_trace korean-reply skip "재진입"; exit 0
fi
[ -f "$HOOK_TRANSCRIPT" ] || { hook_trace korean-reply skip "transcript 없음"; exit 0; }

# 마지막 사람 입력(u) 뒤의 본문 조각(t)만 모은다
read_chunks() {
  tail -n 1500 "$HOOK_TRANSCRIPT" | jq -c '
    if .type == "user" and ((.isMeta // false) | not)
       and (.message.content | if type == "string" then true
                               elif type == "array" then any(.[]; .type == "text") else false end)
    then {k: "u"}
    elif .type == "assistant" and (.message.content | type) == "array"
    then .message.content[] | if .type == "text" then {k: "t", x: .text} else empty end
    else empty end' 2>/dev/null \
    | jq -s -c 'reduce .[] as $r ([]; if $r.k == "t" then . + [$r.x] else [] end)' 2>/dev/null
}

# 기록이 내 본문으로 끝나는가 — 마지막 user/assistant 항목이 text 를 가진 assistant 면 예
ends_with_text() {
  tail -n 40 "$HOOK_TRANSCRIPT" | jq -s -r '
    map(select(.type == "user" or .type == "assistant")) | last
    | if .type == "assistant" and ((.message.content | type) == "array")
         and any(.message.content[]; .type == "text") then "yes" else "no" end' 2>/dev/null
}

# 실측 2026-11-30: Stop 훅이 최종 답이 기록에 쓰이기 전에 돌아 직전 조각만 보고 통과시켰다.
# 입력에 최종 답(last_assistant_message)이 있으면 그것을 함께 보고, 기록은 본문으로 끝날 때까지 잠깐 기다린다
last_msg="$(hook_field '.last_assistant_message' _HOOK_NONE)"
hook_trace korean-reply input "keys=$(printf '%s' "$_HOOK_INPUT" | jq -r 'keys | join(",")' 2>/dev/null) last_msg=${#last_msg}자 ends=$(ends_with_text)"
for _ in 1 2 3 4 5 6; do
  [ "$(ends_with_text)" = yes ] && break
  sleep 0.25
done
chunks="$(read_chunks)"

[ -n "$chunks" ] || [ -n "$last_msg" ] || { hook_trace korean-reply skip "턴 해석 실패"; exit 0; }

hit="$({ printf '%s' "${chunks:-[]}" | jq -j 'join("\u0000")'; [ -n "$last_msg" ] && printf '\0%s' "$last_msg"; } \
  | python3 -I "$(dirname "$0")/_scan-language.py")"
if [ -n "$hit" ]; then
  hook_trace korean-reply BLOCK "$hit"
  hook_block "응답 본문이 한국어가 아니다: ${hit}
  → 같은 내용을 한국어로 다시 써라. 코드 · 명령 · 식별자 · 로그 원문은 그대로 둔다.
  → 영어 도구 출력(AWS · 문서 · 하위 에이전트 보고)을 읽은 직후에 특히 샌다. 그 뒤 첫 문장부터 한국어로 쓴다."
fi
hook_trace korean-reply pass "한국어"
exit 0
