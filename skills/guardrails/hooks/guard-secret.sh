#!/usr/bin/env bash
# PreToolUse(Edit|Write · apply_patch): 저장소에 들어갈 파일에 시크릿을 쓰려 하면 **차단**한다.
#
# 무엇을 막나 — git 이 추적할 수 있는 자리만
#   저장소 밖(세션 scratchpad · /tmp · 홈의 설정 파일)과 gitignore 된 파일은 통과한다.
#   실측: 차단 16건 중 대부분이 세션 scratchpad 에 토큰을 저장하려던 것이었다. 토큰을 둬야 할 자리를 막고 있었다.
#   시크릿이 새는 길은 커밋이다 — 커밋될 수 있는 파일만 본다.
# 값은 절대 출력하지 않는다 — 판정 기록과 차단 문구에는 패턴 이름만 남긴다.
# 케이스 표는 tests/selftest.sh "guard-secret"
source "$(dirname "$0")/_lib.sh"

F="$(hook_targets | head -1)"
C="$(hook_new_text)"
[ -z "$C" ] && { hook_trace guard-secret skip "content 없음"; exit 0; }

# 대상이 커밋될 수 있는 파일인가 — 아직 없는 파일이면 있는 조상 폴더에서 묻는다
if [ -n "$F" ]; then
  d="$(dirname "$F")"
  while [ ! -d "$d" ] && [ "$d" != / ] && [ "$d" != . ]; do d="$(dirname "$d")"; done
  if ! git -C "$d" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    hook_trace guard-secret skip "저장소 밖"; exit 0
  fi
  if git -C "$d" check-ignore -q -- "$F" 2>/dev/null; then
    hook_trace guard-secret skip "gitignore"; exit 0
  fi
fi

hit=""
has() { grep -qE -- "$1" <<<"$C"; }
has 'AKIA[0-9A-Z]{16}'                                   && hit="AWS 액세스 키"
has '-----BEGIN [A-Z ]*PRIVATE KEY-----'                 && hit="개인키"
has 'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.'        && hit="JWT"
has '\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36}\b|\bgithub_pat_[A-Za-z0-9_]{22,}' && hit="GitHub 토큰"
has '\bxox[abposr]-[A-Za-z0-9-]{10,}'                    && hit="Slack 토큰"
has '\bATATT[A-Za-z0-9_=-]{20,}'                         && hit="Atlassian 토큰"
has '\bsk-ant-[A-Za-z0-9_-]{20,}'                        && hit="Anthropic 키"
has '\bsk-(proj-)?[A-Za-z0-9]{32,}'                      && hit="OpenAI 키"
has '\bAIza[0-9A-Za-z_-]{35}'                            && hit="Google API 키"
grep -iqE '^[A-Z0-9_]*(SECRET|PASSWORD|API_?KEY|ACCESS_?KEY|CLIENT_SECRET)[A-Z0-9_]*=[^$[:space:]<]{8,}' <<<"$C" && hit="시크릿 리터럴"

if [ -n "$hit" ]; then
  hook_trace guard-secret BLOCK "$hit"
  hook_block "차단: 저장소 파일에 ${hit} 모양의 값을 쓰려 한다 — ${F:-?}
  시크릿은 커밋될 수 있는 파일에 두지 않는다. 환경변수 · gitignore 된 파일 · 저장소 밖(세션 임시 폴더 등)에 두고, 문서에는 이름이나 경로만 남겨라.
  테스트 데이터라면 실제 값 모양이 아닌 가짜 값(예: \"test-token\")으로 바꿔라."
fi

hook_trace guard-secret pass "${F:-?}"
exit 0
