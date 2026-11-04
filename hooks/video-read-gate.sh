#!/bin/bash
# PreToolUse (Read): CLAUDE.md "Video Input" — Read cannot show video frames, so a Read of a video file is
# denied with the ffprobe/ffmpeg steps that turn it into PNG frames Read can view. No override: frames only.
set -u
. "$(dirname "$0")/hook-lib.sh"
FILE=$(jq -r '.tool_input.file_path // empty' 2>/dev/null)
EXT=$(tr '[:upper:]' '[:lower:]' <<< "${FILE##*.}")
case "$EXT" in mov|mp4|m4v|webm|mkv|avi|3gp|flv|wmv|mpg|mpeg) ;; *) exit 0 ;; esac

pretool_decision deny "CLAUDE.md Video Input: Read cannot view video ($FILE). Convert to frames with ffmpeg, then Read the PNGs in order:
1. Duration: ffprobe -v error -show_entries format=duration -of csv=p=0 '$FILE'
2. Frames into a NEW empty scratchpad dir: ffmpeg -v error -i '$FILE' -vf \"fps=<N>,scale='min(1280,iw)':-2\" <dir>/f_%03d.png
   fps: <=15s -> 2, longer -> 30/<duration> (keeps <=30 frames); UI-change hunt -> -vf \"select='gt(scene,0.1)',scale='min(1280,iw)':-2\" -fps_mode vfr -frames:v 30
3. Read the frames; report what happens per timestamp (frame index / fps).
ffmpeg missing -> brew install ffmpeg."
exit 0
