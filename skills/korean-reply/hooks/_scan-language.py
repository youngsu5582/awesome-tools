"""응답 본문이 한국어인지 판정한다 — korean-reply.sh(Stop 훅)의 판정부.

stdin: 응답 본문 조각들(조각 사이는 NUL). stdout: 한국어가 아닌 조각이 있으면 첫 조각의 한 줄 요약, 없으면 아무것도 쓰지 않는다.

판정: 코드 블록 · 인라인 코드 · URL · 경로 · 식별자를 걷어 낸 뒤 남은 글자 중 한글 음절 비율이
THRESHOLD 미만이면 한국어가 아니다. 남은 글자가 MIN_LETTERS 미만인 조각(짧은 진행 문장)은 판정하지 않는다.
보정(한 세션 응답 171조각): 영어로 샌 조각 0~1%, 한국어 조각 최저 46%.
재보정(3주 운영, 돌려보낸 124건): 진짜 영어는 0~18%, 오탐 1건은 29%("Docker Desktop이 아니라 Rancher Desktop을 …"
— 띄어 쓴 영어 고유명사가 식별자 제거에 안 걸린다). 그래서 0.3 → 0.25.
"""
import re
import sys

THRESHOLD = 0.25
MIN_LETTERS = 40

HANGUL = re.compile(r'[가-힣]')
LATIN = re.compile(r'[A-Za-z]')


def prose(text: str) -> str:
    text = re.sub(r'```.*?```', ' ', text, flags=re.S)          # 코드 블록
    text = re.sub(r'`[^`\n]*`', ' ', text)                       # 인라인 코드
    text = re.sub(r'https?://\S+', ' ', text)                    # URL
    text = re.sub(r'(?<![\w가-힣])[\w.-]*/[\w./-]+', ' ', text)   # 경로
    text = re.sub(r'\b[a-z0-9]+(?:-[a-z0-9]+)+\b', ' ', text)    # kebab 식별자(aws-msk-iam-auth)
    text = re.sub(r'\b[a-z]+[A-Z]\w*\b', ' ', text)              # camelCase 식별자
    text = re.sub(r'\b[A-Z][a-z0-9]+[A-Z]\w*\b', ' ', text)      # PascalCase 클래스 이름(KafkaClientProperties)
    text = re.sub(r'\b\w+\.\w+\b', ' ', text)                    # 점 표기(build.gradle · spring.kafka)
    text = re.sub(r'\b[A-Z][A-Z0-9_]{2,}\b', ' ', text)          # 상수 · 약어(SASL_SSL · API)
    return text


def ratio(text: str) -> tuple[float, int]:
    body = prose(text)
    h = len(HANGUL.findall(body))
    l = len(LATIN.findall(body))
    total = h + l
    return (h / total if total else 1.0), total


def main() -> None:
    for chunk in sys.stdin.read().split('\0'):
        r, total = ratio(chunk)
        if total < MIN_LETTERS or r >= THRESHOLD:
            continue
        first = next((ln.strip() for ln in chunk.splitlines() if ln.strip()), '')[:80]
        print(f'한글 비율 {r:.0%} — «{first}»')
        return


if __name__ == '__main__':
    main()
