#!/usr/bin/env bash
# selftest.sh — hook 판정부의 케이스 표. hook 을 고치기 전에 먼저 돌린다(hook 은 모든 세션에 바로 적용된다).
# 필요한 것: bash · perl · jq · git
#
# 사용: bash tests/selftest.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

HOOKS="hooks"
export HOOK_TRACE=/dev/null   # 케이스가 실제 판정 기록에 섞이지 않게 한다
SCAN="$HOOKS/_scan-branch-switch.pl"
pass=0; fail=0

ok()   { pass=$((pass+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  \033[31mFAIL\033[0m %s\n     %s\n' "$1" "$2"; }

# scan <BLOCK|PASS> <라벨> <명령>
scan() {
  local expect="$1" label="$2" cmd="$3" hit rc got
  hit="$(printf '%s' "$cmd" | perl "$SCAN" 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && got=BLOCK || got=PASS
  if [ "$got" = "$expect" ]; then ok "$label"
  else bad "$label" "기대 $expect / 실제 $got${hit:+ (매치: $hit)}"; fi
}

echo "── guard-worktree 판정부 ──────────────────────────────"

# 차단해야 하는 것 — 브랜치 전환
scan BLOCK 'git checkout <branch>'          'git checkout develop'
scan BLOCK 'git switch <branch>'            'git switch main'
scan BLOCK '-f 플래그와 함께'                'git checkout -f feature/x'
scan BLOCK 'git -C <dir> 전역옵션 뒤'        'git -C /tmp/wt checkout develop'
scan BLOCK '앞에 다른 명령이 있어도'          'cd /x && git checkout develop'
scan BLOCK '뒤에 --가 있어도 (구버전 홀)'     'git checkout develop && git log --oneline'
scan BLOCK '이전 브랜치(-)'                  'git switch -'
scan BLOCK 'HEAD 분리'                      'git checkout --detach'
scan BLOCK '환경변수 대입 뒤'                'GIT_TRACE=1 git checkout develop'

# 통과해야 하는 것 — 파일 복원 · 새 브랜치 · 읽기 전용 · 문서 문장
scan PASS  '파일 복원 (-- path)'             'git checkout -- module-api/src/main/java/Foo.java'
scan PASS  '커밋 지정 파일 복원'              'git checkout HEAD -- docs/README.md'
scan PASS  '새 브랜치 생성 (-b)'              'git checkout -b feature/PROJ-999'
scan PASS  '새 브랜치 생성 (switch -c)'       'git switch -c feature/PROJ-999'
scan PASS  '부분 복원 (-p)'                  'git checkout -p'
scan PASS  '충돌 해결 --ours <파일> (실제 오차단)' 'git checkout --ours module-api/src/main/java/Foo.java'
scan PASS  '충돌 해결 --theirs <파일>'          'git checkout --theirs .claude/settings.json'
scan PASS  '커밋의 파일 꺼내기 (-- 없이)'        'git checkout develop module-api/build.gradle'
scan BLOCK '원격 추적 전환 (--track)'           'git checkout --track origin/feature/x'
scan BLOCK '변경 합치며 전환 (-m)'               'git checkout -m develop'
scan PASS  'worktree 조회'                   "git worktree list --porcelain | awk '/^worktree /{print \$2}'"
scan PASS  '읽기 전용 조합'                   'git status --porcelain && git log --oneline -3'
scan PASS  '인용 안의 문장'                   "echo 'git checkout develop 은 차단된다'"
scan PASS  'grep 패턴 안의 문장'              'grep -rn "git checkout" .claude/'
scan PASS  'heredoc 문서 문장 (실제 오차단)'   'python3 - <<PY
s = """
   git checkout 이 hook 으로 차단된다는 사실
"""
print(s)
PY'
scan PASS  'heredoc 인용 구분자'              "cat <<'EOF'
git switch develop
EOF"

echo
echo "── ask-via-tool 판정부 (_scan-question.pl) ────────────"
# 사용자 지시(2026-10-21): 글로 묻는 대부분의 형태를 AskUserQuestion 으로 유도한다.
# 오차단은 "인용·예시·기록" 자리에서 난다 — 그 자리를 PASS 케이스로 고정한다.
qscan() {  # qscan <BLOCK|PASS> <라벨> <본문>
  local expect="$1" label="$2" text="$3" hit got
  hit="$(printf '%s' "$text" | perl "$HOOKS/_scan-question.pl")"
  [ -n "$hit" ] && got=BLOCK || got=PASS
  if [ "$got" = "$expect" ]; then ok "$label"
  else bad "$label" "기대 $expect / 실제 $got${hit:+ (매치: $hit)}"; fi
}
qscan BLOCK '~할까요? 로 끝남'                 '1번 실측을 시작할까요?'
qscan BLOCK '~으세요? 존댓말 의문'              '이대로 진행해도 괜찮으세요?'
qscan BLOCK '입력 요청 (알려 주세요)'           '어느 쪽으로 할지 알려 주세요.'
qscan BLOCK '제안형 (원하시면 … 드릴게요)'      '원하시면 한 페이지로 정리해 드릴게요.'
qscan BLOCK '본문 중간의 질문'                  '설명이 있다. 이 방향이 맞나요? 설명이 이어진다.'
qscan BLOCK 'Uncertainty Map 앞의 질문'         $'정리했다.\n\n**0번을 시작해도 될까요?**\n\n## Uncertainty Map\n- 미확인'
qscan BLOCK '영어 질문'                         'Want me to run it now?'
qscan BLOCK '반말이라도 마지막 문단 물음표'     $'정리했다.\n\n이걸로 갈까?'
qscan PASS  '질문 없는 보고'                    '1번 실측을 시작했습니다.'
qscan PASS  '코드 블록 안의 물음표'             $'```\n할까요?\n```\n코드 안은 무시한다.'
qscan PASS  '인라인 코드 안의 물음표'           '`할까요?` 같은 형태를 잡는다.'
qscan PASS  '인용(>) 안의 사용자 질문'          $'> 무지성으로 만든 건 아닌가요?\n\n인용은 무시한다.'
qscan PASS  '제목의 물음표'                     $'## 왜 문서가 낡나?\n\n코드를 다시 적기 때문이다.'
qscan PASS  '표 안의 물음표'                    $'| 질문 | 결정 |\n|---|---|\n| 하네스 위치? | .harness |\n\n반영했다.'
qscan PASS  'Uncertainty Map 안의 열린 질문'    $'결과다.\n\n## Uncertainty Map\n- 클라우드에서 clone 이 되는가?'
# 2026-11-22: 따옴표 안 물음표는 옮겨 적은 말이다(차단 64건 중 7건 오탐). 확인 요청은 계속 질문으로 본다
qscan PASS  '따옴표 안의 면접 예상 질문'         '면접에서 "그래서 지금은 믿을 수 있나요?" 라고 물을 수 있다.'
qscan PASS  '둥근 따옴표 안의 도구 출력'         '설치 도구가 “다시 설치할까요?” 를 띄운다.'
qscan BLOCK '따옴표 밖의 질문은 그대로 잡는다'   '"설정" 값을 바꿔도 될까요?'
qscan BLOCK '조건부 확인 요청도 질문이다'        '그림이 안 보이면 알려 주세요.'

echo
echo "── ask-via-tool 훅 (턴 경계 · 통과 조건) ─────────────"
_Q="$(mktemp -d)"
tx_user() { jq -nc --arg t "$1" '{type:"user", message:{role:"user", content:$t}}'; }
tx_text() { jq -nc --arg t "$1" '{type:"assistant", message:{role:"assistant", content:[{type:"text", text:$t}]}}'; }
tx_ask()  { jq -nc '{type:"assistant", message:{role:"assistant", content:[{type:"tool_use", name:"AskUserQuestion", input:{}}]}}'; }
tx_res()  { jq -nc '{type:"user", message:{role:"user", content:[{type:"tool_result", content:"답"}]}}'; }
# stopq <기대 exit> <라벨> <stop_hook_active> <entrypoint> <transcript 줄들…>
stopq() {
  local expect="$1" label="$2" active="$3" ep="$4" rc; shift 4
  printf '%s\n' "$@" > "$_Q/t.jsonl"
  jq -nc --arg p "$_Q/t.jsonl" --argjson a "$active" '{transcript_path:$p, stop_hook_active:$a, cwd:"/tmp"}' \
    | CLAUDE_CODE_ENTRYPOINT="$ep" bash "$HOOKS/ask-via-tool.sh" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq "$expect" ]; then ok "$label (exit $rc)"; else bad "$label" "기대 exit $expect / 실제 $rc"; fi
}
stopq 2 '글로 묻고 끝난 턴 → 돌려보냄'            false cli "$(tx_user '하자')" "$(tx_text '1번부터 시작할까요?')"
stopq 0 '도구로 묻고 답 받은 뒤 보고 → 통과'       false cli "$(tx_user '하자')" "$(tx_text '아래에 답해 주세요.')" "$(tx_ask)" "$(tx_res)" "$(tx_text '답을 반영했습니다.')"
stopq 2 '답 받은 뒤 다시 글로 물음 → 돌려보냄'     false cli "$(tx_user '하자')" "$(tx_ask)" "$(tx_res)" "$(tx_text '그럼 2번도 할까요?')"
stopq 0 '질문 직전 안내 후 도구로 끝남 → 통과'     false cli "$(tx_user '하자')" "$(tx_text '아래에 답해 주세요.')" "$(tx_ask)"
stopq 0 '지난 턴의 질문은 보지 않는다'             false cli "$(tx_user '하자')" "$(tx_text '시작할까요?')" "$(tx_user '응')" "$(tx_text '완료했습니다.')"
stopq 0 '이미 한 번 돌려보냄(stop_hook_active)'    true  cli "$(tx_user '하자')" "$(tx_text '1번부터 시작할까요?')"
stopq 0 'claude -p 는 통과(도구를 못 쓴다)'        false sdk-cli "$(tx_user '하자')" "$(tx_text '1번부터 시작할까요?')"
rm -rf "$_Q"

echo
echo "── 판정 기록 칸 (session= · wt=) ─────────────────────"
# 입력에 세션 id · cwd 가 있으면 줄 끝에 붙고, 없으면 예전 형식 그대로다. 앞 칸 위치는 바뀌지 않는다.
# TMPDIR 을 바꾸는 이유 — _lib.sh 가 세션 id 를 $TMPDIR/claude-session-current 에 적는다. 실제 파일을 덮지 않게 한다
_TR="$(mktemp)"; _TD="$(mktemp -d)"
printf '{"session_id":"11111111-2222-3333-4444-555555555555","cwd":"/tmp/wt/feature-x","tool_name":"Bash","tool_input":{"command":"git status"}}' \
  | HOOK_TRACE="$_TR" TMPDIR="$_TD" bash "$HOOKS/guard-worktree.sh" >/dev/null 2>&1
line="$(tail -1 "$_TR")"
case "$line" in
  *$'\tguard-worktree\tpass\t\tstdin=yes\tagent=claude\tsession=11111111-2222-3333-4444-555555555555\twt=feature-x') ok '세션 id · cwd 가 있으면 줄 끝에 session= · wt=' ;;
  *) bad '세션 id · cwd 가 있으면 줄 끝에 session= · wt=' "$line" ;;
esac
printf '{"tool_name":"Bash","tool_input":{"command":"git status"}}' \
  | env -u CLAUDE_PROJECT_DIR HOOK_TRACE="$_TR" TMPDIR="$_TD" bash "$HOOKS/guard-worktree.sh" >/dev/null 2>&1
line="$(tail -1 "$_TR")"
case "$line" in
  *$'\tstdin=yes\tagent=claude') ok '  └ 없으면 예전 형식 그대로' ;;
  *) bad '  └ 없으면 예전 형식 그대로' "$line" ;;
esac
rm -rf "$_TR" "$_TD"

echo
echo "── flag-hedge 판정부 (_scan-hedge.pl) ─────────────────"
# 추측형 표현이 있으면 그 턴에 지시를 붙인다. HIT 케이스는 실제 사용자 입력의 말 모양을 따랐다.
# 오탐은 옮겨 붙인 자리 · 낱말 속에서 난다 — PASS 로 고정한다.
hscan() {  # hscan <HIT|PASS> <라벨> <입력>
  local expect="$1" label="$2" text="$3" hit got
  hit="$(printf '%s' "$text" | perl "$HOOKS/_scan-hedge.pl")"
  [ -n "$hit" ] && got=HIT || got=PASS
  if [ "$got" = "$expect" ]; then ok "$label"
  else bad "$label" "기대 $expect / 실제 $got${hit:+ (매치: $hit)}"; fi
}
hscan HIT  '~같고 … ~같아??? (계기가 된 말 모양)'   'ㅇㅇ 고쳐봐 + 애초에 목록은 그냥 서버가 정렬하는 게 맞는거 같고, 상세 화면 정렬이 잘 따라가는지가 중요할거 같아???'
hscan HIT  '~을듯 (붙여 씀)'                      '통합 테스트는 작성해도 ㄱㅊ을듯?'
hscan HIT  '메이비'                               '썸네일 비율 잘 유지되는지만 확인하면 될텐디 메이비'
hscan HIT  '아마 (사실 짐작)'                     '아마 어제 배치가 돌았을 때인디 저 시간대 조회해서 찾아봐.'
hscan HIT  '~거 아닌가?'                          '그냥 믿고 써도 되는거 아닌가?'
hscan HIT  '~않을까'                              'polling 때도 header 받는게 좋지 않을까'
hscan HIT  '영어 maybe'                           'maybe we can skip the cache here'
hscan PASS '추측 없는 지시'                       'ㅇㅇ 돌려봐 + 링크들 제공해줘봐'
hscan PASS '물음표 두 개만 (평범한 질문)'          '그거 해결한 커밋 배포 안되었나??'
hscan PASS '낱말 속 아마 (아마존)'                 '아마존 S3 버킷 정책 확인해줘'
hscan PASS '비유 ~듯이'                           '물 흐르듯이 정리해줘'
hscan PASS '하고 싶은데 (바람)'                   '이거 오늘 끝내고 싶은데 순서 정해줘'
hscan PASS '붙여 넣은 글 안의 추측형'              $'이 로그 봐줘\n<pasted_content id="1">\n아마 네트워크 문제인 것 같아\n</pasted_content id="1">'
hscan PASS '코드 블록 안의 추측형'                 $'```\n// 될거 같아\n```\n이 주석 지워줘'
hscan PASS '따옴표 안의 지난 말'                   '내가 "중요할거 같아???" 라고 했던 거 기억해?'
hscan PASS '인용(>) 안의 추측형'                   $'> 아마 캐시 때문일 듯\n이 의견 반박해줘'
# 범위를 줄이거나 미루는 말도 잡는다(scope). 추측형과 섞이면 scope 가 먼저다
kind_scan() {  # kind_scan <기대 종류> <라벨> <입력>
  local expect="$1" label="$2" text="$3" got
  got="$(printf '%s' "$text" | perl "$HOOKS/_scan-hedge.pl" | cut -f1)"
  if [ "$got" = "$expect" ]; then ok "$label"
  else bad "$label" "기대 $expect / 실제 ${got:-없음}"; fi
}
kind_scan scope '그냥 둬'                              '상세 화면은 그냥 둬'
kind_scan scope '~빼줘'                                '프론트 커밋 빼줘. 리뷰 꼬일거 같아.'
kind_scan scope '~만 확인하면 (추측형과 섞여도 scope)'   '썸네일 비율 잘 유지되는지만 확인하면 될텐디 메이비'
kind_scan scope '나중에 하자'                          '검색 페이지는 나중에 하자'
kind_scan scope '~만 고치면 (추측형과 섞여도 scope)'      '목록 화면만 고치면 될 거 같아'
kind_scan scope '~만 수정'                            '헤더만 수정해줘'
hscan PASS '그만 고쳐 (그만 오탐 방지)'                '이제 그만 고쳐도 돼'
kind_scan hedge '계기가 된 말은 추측형'                 '애초에 목록은 그냥 서버가 정렬하는 게 맞는거 같고 …???'
hscan PASS '그만해 (만해 오탐 방지)'                    '그만해 이제'
hscan PASS '그대로 둔다 (서술, 옮겨 붙인 커밋 본문)'      '기존 형식은 그대로 둔다 라고 커밋에 썼어'
hscan PASS '나중에 (설명 문장)'                        'ERROR 가 나중에 COMPLETE 로 바뀔 수 있어'

echo
echo "── guard-secret (저장소 파일만 · 패턴) ───────────────"
# 토큰 모양 문자열은 실행할 때 이어 붙여 만든다 — 이 파일 자체가 시크릿 검사(push protection 등)에 걸리지 않게
_S="$(mktemp -d)"; _OUT="$(mktemp -d)"
git -C "$_S" init -q && printf 'local.env\nsecrets/\n' > "$_S/.gitignore"
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+="$1"; done; printf '%s' "$s"; }
T_GH="gh""p_$(rep a 36)"
T_AWS="AK""IA$(rep B 16)"
T_SLACK="xo""xb-$(rep 1 12)-$(rep c 12)"
T_JWT="ey""J$(rep A 12).ey""J$(rep B 12).$(rep C 10)"
T_ANT="sk-""ant-$(rep d 24)"
# secret <BLOCK|PASS> <라벨> <대상 경로> <내용> [content|new_string]
secret() {
  local expect="$1" label="$2" path="$3" text="$4" field="${5:-content}" rc got
  jq -nc --arg p "$path" --arg c "$text" --arg f "$field" '{tool_name:"Write", tool_input:({file_path:$p} + {($f):$c})}' \
    | bash "$HOOKS/guard-secret.sh" >/dev/null 2>&1; rc=$?
  [ "$rc" -eq 2 ] && got=BLOCK || got=PASS
  if [ "$got" = "$expect" ]; then ok "$label"; else bad "$label" "기대 $expect / 실제 $got (exit $rc)"; fi
}
secret BLOCK 'GitHub 토큰 · 저장소 파일'               "$_S/config.yml"       "token: $T_GH"
secret BLOCK 'AWS 액세스 키 · 저장소 파일'              "$_S/config.yml"       "aws_key = $T_AWS"
secret BLOCK 'Slack 토큰'                            "$_S/notify.sh"        "curl -H 'Authorization: Bearer $T_SLACK'"
secret BLOCK 'JWT'                                   "$_S/fixture.json"     "{\"token\": \"$T_JWT\"}"
secret BLOCK 'Anthropic 키'                          "$_S/app.py"           "client = Anthropic(api_key=\"$T_ANT\")"
secret BLOCK '시크릿 리터럴(KEY=값)'                   "$_S/app.env"          'API_KEY=s3cr3tvalue123'
secret BLOCK 'Edit 의 new_string 도 본다'               "$_S/config.yml"       "token: $T_GH" new_string
secret BLOCK '아직 없는 하위 폴더 · 추적 대상'           "$_S/new/dir/app.env"  "token: $T_GH"
secret PASS  '저장소 밖(세션 임시 폴더)'                "$_OUT/k_access.txt"   "$T_JWT"
secret PASS  'gitignore 된 파일'                       "$_S/local.env"        "AWS_KEY=$T_AWS"
secret PASS  'gitignore 된 폴더 아래 아직 없는 파일'      "$_S/secrets/new/a.txt" "$T_JWT"
secret PASS  '환경변수 참조는 리터럴이 아니다'            "$_S/app.env"          'API_KEY=$API_KEY'
secret PASS  '시크릿 없는 내용'                         "$_S/README.md"        '설정은 환경변수 GITHUB_TOKEN 으로 넘긴다'
rm -rf "$_S" "$_OUT"

echo
echo "── 구문 검사 ─────────────────────────────────────────"
for f in "$HOOKS"/*.sh; do
  if bash -n "$f" 2>/dev/null; then ok "bash -n $(basename "$f")"; else bad "bash -n $(basename "$f")" "구문 오류"; fi
done
for f in "$HOOKS"/*.pl; do
  if perl -c "$f" >/dev/null 2>&1; then ok "perl -c $(basename "$f")"; else bad "perl -c $(basename "$f")" "구문 오류"; fi
done

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32mPASS\033[0m  %d건 통과\n' "$pass"; exit 0
else
  printf '\033[31mFAIL\033[0m  %d건 통과 / %d건 실패\n' "$pass" "$fail"; exit 1
fi
