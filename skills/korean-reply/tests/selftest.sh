#!/usr/bin/env bash
# selftest.sh — korean-reply 판정부 · 훅의 케이스 표. hook 을 고치기 전에 먼저 돌린다(hook 은 모든 세션에 바로 적용된다).
# 필요한 것: bash · jq · python3
#
# 사용: bash tests/selftest.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

HOOKS="hooks"
export HOOK_TRACE=/dev/null   # 케이스가 실제 판정 기록에 섞이지 않게 한다
pass=0; fail=0

ok()   { pass=$((pass+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  \033[31mFAIL\033[0m %s\n     %s\n' "$1" "$2"; }

echo "── 판정부 (_scan-language.py) ────────────────────────"
# 오차단은 코드 작업 답에서 난다 — 코드 · 명령 · 식별자 · 영어 고유명사가 많은 한국어 답을 PASS 로 고정한다.
kscan() {  # kscan <BLOCK|PASS> <라벨> <본문>
  local expect="$1" label="$2" text="$3" hit got
  hit="$(printf '%s' "$text" | python3 -I "$HOOKS/_scan-language.py")"
  [ -n "$hit" ] && got=BLOCK || got=PASS
  if [ "$got" = "$expect" ]; then ok "$label"
  else bad "$label" "기대 $expect / 실제 $got${hit:+ ($hit)}"; fi
}
kscan BLOCK '영어 보고'                        'The rebase went through with no conflicts. Before pushing, I am checking whether develop added any new Kafka config classes.'
kscan BLOCK '영어 설명 + 표'                   $'Both are now checked.\n\n| Server | Channels |\n|---|---|\n| api | 90 per task |\n\nThe catch is the image, which is built by another workflow.'
kscan BLOCK '한국어 인용이 섞인 영어 (한글 18%)'  'Now adding a test for the "결과가 비면 보정하지 않는다" case right after the basic polling test.'
kscan PASS  '짧은 영어 한 줄(40자 미만)'        'Done. Pushed to origin.'
kscan PASS  '띄어 쓴 영어 고유명사 (한글 29%)'   'Docker Desktop이 아니라 Rancher Desktop을 쓰고 계십니다. Rancher Desktop을 켜겠습니다.'
kscan PASS  '한국어 + 코드 블록'                $'설정 맵을 공통 부품에서 시작하게 바꿨습니다.\n\n```java\nMap<String, Object> props = kafkaClientProperties.base();\nprops.put(ProducerConfig.KEY_SERIALIZER_CLASS_CONFIG, StringSerializer.class);\n```\n\n나머지 줄은 원래 코드 그대로입니다.'
kscan PASS  '한국어 + 백틱 없는 클래스 · 파일 이름' '커밋 3263fb518e 를 push 했습니다. KafkaClientProperties 와 ConsumerLifecycleEventProducerConfig 를 고쳤고 build.gradle 에 aws-msk-iam-auth 를 넣었습니다.'
kscan PASS  '한국어 + 영어 고유명사 많은 표'    $'운영 브로커 현황입니다.\n\n| 항목 | 운영 | Amazon MQ |\n|---|---|---|\n| Channels | 4,415 | 500 |\n| Connections | 24 | 100 |\n\nRabbitMQ 와 Kafka 둘 다 task definition 환경변수로 덮었습니다.'
kscan PASS  '한국어 + 명령 · 로그 원문'         $'아래를 그대로 쳐 주세요.\n\n```\n! aws ecs update-service --cluster my-cluster --service api --task-definition my-app:56\n```\n\n로그에 `reply-code=530, NOT_ALLOWED - number of channels opened on node` 가 찍혔습니다.'
# 훅은 턴의 본문 조각을 NUL 로 이어 넘긴다 — bash 문자열엔 NUL 을 못 넣어 printf 로 만든다
khit="$(printf '%s\0%s' '배포를 시작했습니다. 끝나면 로그를 보겠습니다.' 'Meanwhile, let me check the boot logs of the tasks that have already started on the managed broker.' | python3 -I "$HOOKS/_scan-language.py")"
if [ -n "$khit" ]; then ok '조각 중 하나라도 영어면 잡는다'; else bad '조각 중 하나라도 영어면 잡는다' '기대 BLOCK / 실제 PASS'; fi

echo
echo "── korean-turn 훅 (매 턴 지시 주입) ──────────────────"
out="$(printf '{"prompt":"hi"}' | CLAUDE_CODE_ENTRYPOINT=cli bash "$HOOKS/korean-turn.sh" 2>/dev/null)"
if printf '%s' "$out" | jq -e '.hookSpecificOutput.hookEventName == "UserPromptSubmit" and (.hookSpecificOutput.additionalContext | test("한국어"))' >/dev/null 2>&1
then ok '대화형 세션 → 한국어 지시를 붙인다'; else bad '대화형 세션 → 한국어 지시를 붙인다' "출력: ${out:-없음}"; fi
out="$(printf '{"prompt":"hi"}' | CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$HOOKS/korean-turn.sh" 2>/dev/null)"
if [ -z "$out" ]; then ok 'claude -p → 붙이지 않는다'; else bad 'claude -p → 붙이지 않는다' "출력: $out"; fi

echo
echo "── korean-reply 훅 (턴 경계 · 통과 조건) ─────────────"
_K="$(mktemp -d)"
tx_user() { jq -nc --arg t "$1" '{type:"user", message:{role:"user", content:$t}}'; }
tx_text() { jq -nc --arg t "$1" '{type:"assistant", message:{role:"assistant", content:[{type:"text", text:$t}]}}'; }
EN='The rebase went through with no conflicts. Before pushing, I am checking whether develop added any new config classes.'
KO='충돌 없이 rebase 했습니다. push 하기 전에 develop 에 새 설정 클래스가 들어왔는지 확인하고 있습니다.'
# stopk <기대 exit> <라벨> <stop_hook_active> <entrypoint> <last_assistant_message> <transcript 줄들…>
stopk() {
  local expect="$1" label="$2" active="$3" ep="$4" last="$5" rc; shift 5
  printf '%s\n' "$@" > "$_K/t.jsonl"
  jq -nc --arg p "$_K/t.jsonl" --argjson a "$active" --arg m "$last" \
      '{transcript_path:$p, stop_hook_active:$a, cwd:"/tmp"} + (if $m == "" then {} else {last_assistant_message:$m} end)' \
    | CLAUDE_CODE_ENTRYPOINT="$ep" bash "$HOOKS/korean-reply.sh" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq "$expect" ]; then ok "$label (exit $rc)"; else bad "$label" "기대 exit $expect / 실제 $rc"; fi
}
stopk 2 '영어로 끝난 턴 → 돌려보냄'                    false cli ''  "$(tx_user '해줘')" "$(tx_text "$EN")"
stopk 0 '한국어로 끝난 턴 → 통과'                      false cli ''  "$(tx_user '해줘')" "$(tx_text "$KO")"
stopk 2 '중간 진행 문장이 영어 → 돌려보냄'              false cli ''  "$(tx_user '해줘')" "$(tx_text "$EN")" "$(tx_text "$KO")"
stopk 0 '지난 턴의 영어는 보지 않는다'                  false cli ''  "$(tx_user '해줘')" "$(tx_text "$EN")" "$(tx_user '한국어로')" "$(tx_text "$KO")"
stopk 2 '기록에 아직 없는 최종 답(last_assistant_message)' false cli "$EN" "$(tx_user '해줘')" "$(tx_text "$KO")"
stopk 0 '이미 한 번 돌려보냄(stop_hook_active)'         true  cli ''  "$(tx_user '해줘')" "$(tx_text "$EN")"
stopk 0 'claude -p 는 통과'                            false sdk-cli '' "$(tx_user '해줘')" "$(tx_text "$EN")"
rm -rf "$_K"

echo
echo "── 구문 검사 ─────────────────────────────────────────"
for f in "$HOOKS"/*.sh; do
  if bash -n "$f" 2>/dev/null; then ok "bash -n $(basename "$f")"; else bad "bash -n $(basename "$f")" "구문 오류"; fi
done
if python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$HOOKS/_scan-language.py" 2>/dev/null
then ok "python 구문 _scan-language.py"; else bad "python 구문 _scan-language.py" "구문 오류"; fi

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32mPASS\033[0m  %d건 통과\n' "$pass"; exit 0
else
  printf '\033[31mFAIL\033[0m  %d건 통과 / %d건 실패\n' "$pass" "$fail"; exit 1
fi
