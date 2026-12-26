#!/bin/zsh
# Renders every App Store image and clip into Marketing/build. Needs ffmpeg.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product promo 2>&1 | tail -1
promo=.build/release/promo out=Marketing/build
mkdir -p $out
$promo stills $out

color=(-vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart)
# App previews: H.264 High 4.0, 1080p30, 10-12 Mb/s, with the stereo track App Store Connect expects (silent).
preview() {
  $promo video $1 | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgb0 -s 1920x1080 -r 30 -i - -f lavfi -i anullsrc=r=48000:cl=stereo \
    -shortest -c:v libx264 -profile:v high -level 4.0 -preset fast -b:v 11M -minrate 11M -maxrate 11M -bufsize 11M -x264-params nal-hrd=cbr:force-cfr=1 \
    $color -c:a aac -b:a 256k $out/$2
}
# Header and search clips: 30 frames a second, 12 seconds, no sound, last frame leads into the first.
loop() {
  $promo video $1 | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgb0 -s $2 -r 30 -i - -c:v libx264 -profile:v high -preset fast -crf 16 $color $out/$3
}
preview tour preview-1-tour.mp4 &
preview menubar preview-2-menu-bar.mp4 &
loop header 3840x1646 header-3840x1646.mp4 &
loop search 3840x2560 search-3840x2560.mp4 &
wait
# Half-size search clip, in case a tool refuses H.264 level 6.
ffmpeg -loglevel error -y -i $out/search-3840x2560.mp4 -c:v libx264 -profile:v high -crf 14 -vf "scale=1920:1280:flags=area" -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart $out/search-1920x1280.mp4
sips -s format png Marketing/src/icon-flat.svg --out $out/icon-1024.png >/dev/null
ffmpeg -loglevel error -y -i $out/icon-1024.png -pix_fmt rgb24 $out/icon-flat.png && mv $out/icon-flat.png $out/icon-1024.png
