#!/bin/bash
# Builds the part of Ridgeline that converts sound and video: FFmpeg, under its LGPL license, with nothing outside itself but macOS.
set -e
v=8.0.1; out="$PWD/tools"; [ -x "$out/ffmpeg" ] && exit 0
brew list lame opus libvpx webp > /dev/null 2>&1 || brew install --quiet lame opus libvpx webp
work=$(mktemp -d); mkdir -p "$out" "$work/lib"; cd "$work"
for l in lame:libmp3lame opus:libopus libvpx:libvpx webp:libwebp webp:libsharpyuv webp:libwebpmux webp:libwebpdemux; do cp "$(brew --prefix "${l%%:*}")/lib/${l##*:}.a" lib/; done # only the static copies, so nothing needs Homebrew later
curl -sfL "https://ffmpeg.org/releases/ffmpeg-$v.tar.xz" | tar xJ; cd "ffmpeg-$v"
inc=$(for f in lame opus libvpx webp; do printf -- '-I%s/include ' "$(brew --prefix $f)"; done)
PKG_CONFIG_PATH="$(for f in opus libvpx webp; do printf '%s/lib/pkgconfig:' "$(brew --prefix $f)"; done)" ./configure --disable-everything --disable-doc --disable-network --disable-autodetect --disable-debug --disable-ffplay --disable-ffprobe \
  --enable-decoders --enable-demuxers --enable-parsers --enable-bsfs --enable-protocol=file,pipe --enable-filters --enable-swscale \
  --enable-muxers --enable-encoder=aac,flac,pcm_s16le,pcm_s16be,gif,mpeg4,png,h264_videotoolbox,libmp3lame,libopus,libvpx_vp9,libwebp \
  --enable-videotoolbox --enable-audiotoolbox --enable-zlib --enable-libmp3lame --enable-libopus --enable-libvpx --enable-libwebp \
  --extra-cflags="$inc -mmacosx-version-min=14.0" --extra-ldflags="-L$work/lib -mmacosx-version-min=14.0" --extra-libs="-lc++ -lsharpyuv" > configure.log 2>&1 || { tail -40 configure.log ffbuild/config.log; exit 1; }
make -j"$(sysctl -n hw.ncpu)" ffmpeg > make.log 2>&1 || { tail -40 make.log; exit 1; }
strip ffmpeg; cp ffmpeg "$out/"; cp COPYING.LGPLv2.1 "$out/ffmpeg-license.txt"
otool -L "$out/ffmpeg"; ls -lh "$out/ffmpeg"
