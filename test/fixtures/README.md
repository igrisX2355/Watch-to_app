The Windows bundle smoke test uses two seconds of black 3840×2160 60 FPS VP9
video and a separate silent AAC track. Regenerate from this directory:

```sh
ffmpeg -f lavfi -i color=black:s=3840x2160:r=60:d=2 -c:v libvpx-vp9 -threads 2 -speed 5 -row-mt 1 -crf 40 -b:v 0 blank-2160p.webm
ffmpeg -f lavfi -i anullsrc=r=48000:cl=stereo -t 2 -c:a aac -movflags +faststart silence.m4a
```
