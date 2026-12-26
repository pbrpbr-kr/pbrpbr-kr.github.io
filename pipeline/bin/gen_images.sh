#!/bin/bash
# 글 이미지 생성: OpenAI Codex(ChatGPT 이미지 생성 기능)로 images.json의 이미지를 만들고
# assets/img/posts/<slug>/<id>.jpg 로 저장한다.
# 사용: gen_images.sh <work_dir> <slug>
#   images.json: [{"id":"hero","prompt":"영문 장면 묘사","alt":"대체 텍스트","caption":"캡션"}, ...]
#   - 그림체: "kind"가 photo면 사진·인물 계열, 없거나 diagram이면 도식 계열(hero는 기본 photo).
#     그림체는 pipeline/image_styles.json에서 글마다 돌아가며 자동으로 고른다. "style"로 직접 지정할 수도 있다.
#   - id "hero"는 제목 아래 대표 이미지, 나머지는 본문의 [[img:<id>]] 자리에 들어간다.
set -uo pipefail
WORK="$(cd "$1" && pwd)"; SLUG="$2"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CODEX="$(command -v codex || echo "$HOME/.local/bin/codex")"
OUTDIR="${IMG_OUT:-$ROOT/assets/img/posts}/$SLUG"
RAW="$WORK/img_raw"
mkdir -p "$OUTDIR" "$RAW"

LIST=$(/usr/bin/python3 - "$WORK/images.json" "$ROOT" "$SLUG" <<'PY'
import json, sys
from pathlib import Path
root, slug = Path(sys.argv[2]), sys.argv[3]
styles = json.load(open(root / "pipeline/image_styles.json", encoding="utf-8"))
# 이 글이 몇 번째 글인지로 고르므로, 바로 앞 글들과 그림체가 겹치지 않고 다시 만들어도 같다
names = [p.stem[11:] for p in sorted((root / "_posts").glob("*.md"))]
n = names.index(slug) if slug in names else len(names)
for im in json.load(open(sys.argv[1], encoding="utf-8")):
    kind = im.get("kind") or ("photo" if im["id"] == "hero" else "diagram")
    pool = styles[kind]
    st = next(s for s in pool if s["id"] == im["style"]) if im.get("style") else pool[n % len(pool)]
    print(f'- {im["id"]}.png\n  그림체: {st["text"]}\n  내용: {im["prompt"]}')
PY
) || { echo "IMAGES_INCOMPLETE (images.json 또는 그림체 오류)"; exit 1; }

PROMPT="이미지 생성 도구로 아래 이미지들을 하나씩 만들고, 각 파일을 이 디렉터리($RAW)에 지정한 파일명으로 저장하세요(도구가 다른 곳에 저장하면 여기로 복사).

공통: 피부과 의사가 자기 블로그에서 환자에게 설명할 때 쓰는 그림. 16:9 가로. 이미지마다 적힌 '그림체'를 분명하게 따르세요. '내용'에 photo나 배경색이 적혀 있어도 그림체가 우선입니다. 어떤 그림체든 증상은 과장하지 않고, 해부 구조와 층의 순서는 정확하게 그립니다.
반드시 지킬 것:
- 인물은 완전히 가상의 성인(약 29세 이상). 유명인이나 실존 인물을 닮지 않게
- 인물 사진의 전후 비교, 시술로 좋아진 모습 없음(도식에서 원리 두 가지를 나란히 그리는 것은 가능)
- 시술 장면, 병원 내부, 의료진, 로고, 브랜드명, 제품 없음
- 프롬프트에 적힌 한국어 라벨 외의 글자 없음. 라벨은 철자를 정확히

만들 이미지:
$LIST

끝나면 저장한 파일 경로와 픽셀 크기만 한 줄씩 답하세요."

"$CODEX" exec -s workspace-write --skip-git-repo-check --color never -C "$RAW" \
  -o "$WORK/images_codex.md" "$PROMPT" < /dev/null > "$WORK/images_codex.log" 2>&1
echo "codex_exit=$?"

/usr/bin/python3 - "$WORK/images.json" "$RAW" "$OUTDIR" <<'PY'
import json, subprocess, sys
from pathlib import Path
ims = json.load(open(sys.argv[1], encoding="utf-8")); raw = Path(sys.argv[2]); out = Path(sys.argv[3])
ok = True
for im in ims:
    src = raw / f'{im["id"]}.png'
    dst = out / f'{im["id"]}.jpg'
    if not src.exists():
        print(f'MISSING {im["id"]}'); ok = False; continue
    subprocess.run(["/usr/bin/sips", "-s", "format", "jpeg", "-s", "formatOptions", "82",
                    "--resampleWidth", "1600", str(src), "--out", str(dst)], capture_output=True)
    print(f'OK {im["id"]} -> {dst} ({dst.stat().st_size//1024} KB)')
print("IMAGES_OK" if ok else "IMAGES_INCOMPLETE")
PY
