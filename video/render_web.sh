#!/bin/bash
# The website's introduction video in the seven languages (wide, and -m for phones) (the posters, the closing scene, did not change):  bash video/render_web.sh [lang…]
# Output: site/img/intro-<lang>[-m].mp4. One render at a time (memory). About 3 minutes a video.
cd "$(dirname "$0")" || exit 1; mkdir -p out/web
for l in ${@:-ar en ur hi tl bn zh}; do
  C="$(echo "${l:0:1}" | tr a-z A-Z)${l:1}"
  for k in Wide Tall; do
    s=$([ $k = Tall ] && echo -m); f=out/web/intro-$l$s
    npx --no-install remotion render IntroVo$k$C $f.mp4 --crf=${CRF:-26} --log=error || { echo "FAIL $l$s"; exit 1; }
    cp $f.mp4 ../site/img/intro-$l$s.mp4; echo "$l$s $(stat -f %z $f.mp4)"
  done
done
echo done
