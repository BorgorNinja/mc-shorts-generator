#!/usr/bin/env bash
# ============================================================
#  ███╗   ███╗ ██████╗    ██████╗ ██████╗  █████╗ ██╗███╗  ██╗██████╗  ██████╗ ████████╗
#  ████╗ ████║██╔════╝    ██╔══██╗██╔══██╗██╔══██╗██║████╗ ██║██╔══██╗██╔═══██╗╚══██╔══╝
#  ██╔████╔██║██║         ██████╔╝██████╔╝███████║██║██╔██╗██║██████╔╝██║   ██║   ██║
#  ██║╚██╔╝██║██║         ██╔══██╗██╔══██╗██╔══██║██║██║╚████║██╔══██╗██║   ██║   ██║
#  ██║ ╚═╝ ██║╚██████╗    ██████╔╝██║  ██║██║  ██║██║██║ ╚███║██║  ██║╚██████╔╝   ██║
#  ╚═╝     ╚═╝ ╚═════╝    ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝╚═╝  ╚══╝╚═╝  ╚═╝ ╚═════╝    ╚═╝
#  Minecraft Brainrot YouTube Shorts Generator
#  Generates vertical 9:16 shorts with word-by-word subtitles + TTS voiceover
# ============================================================

set -euo pipefail

# ─────────────────────────────────────────────
#  CONFIGURATION
# ─────────────────────────────────────────────
VIDEOS_DIR="./videos"          # Minecraft gameplay background clips
SCRIPTS_DIR="./scripts"        # .txt subtitle/voiceover script files
VOICEOVER_DIR="./voiceover"    # Pre-generated TTS audio files (.mp3/.wav)
OUTPUT_DIR="./output"          # Final rendered videos land here

# ── Output resolution (YouTube Shorts: 1080x1920) ──
OUT_W=1080
OUT_H=1920

# ── Subtitle style ──
FONT_SIZE=90                   # Big and punchy
FONT_COLOR="white"
FONT_BORDER_COLOR="black"
FONT_BORDER_WIDTH=6
FONT_FILE=""                   # Leave empty to auto-detect, or set e.g. "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

# ── Word timing ──
WORDS_PER_MINUTE=280           # TTS reading speed estimate (used when no audio)
MIN_WORD_DURATION=0.18         # Minimum seconds per word
MAX_WORD_DURATION=0.55         # Maximum seconds per word
PADDING_BOTTOM=220             # Pixels from bottom for subtitle placement

# ── Video ──
FPS=30
CRF=23                         # Quality (lower = better, 18-28 range)
PRESET="fast"                  # ffmpeg encoding preset

# ─────────────────────────────────────────────
#  COLORS (ANSI)
# ─────────────────────────────────────────────
RED='\033[0;31m';  GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m';     RESET='\033[0m'

log_info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
log_ok()      { echo -e "${GREEN}[OK]${RESET}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${RESET} $*"; }
log_step()    { echo -e "\n${BOLD}${CYAN}══ $* ══${RESET}"; }

# ─────────────────────────────────────────────
#  DEPENDENCY CHECK
# ─────────────────────────────────────────────
# Subtitle renderer mode set by check_deps(): "libass" or "python"
SUBTITLE_RENDERER=""
PYTHON_BIN=""

check_deps() {
    log_step "Checking dependencies"
    local missing=0
    for cmd in ffmpeg ffprobe bc awk; do
        if command -v "$cmd" &>/dev/null; then
            log_ok "$cmd found → $(command -v $cmd)"
        else
            log_error "$cmd NOT found. Install it first."
            missing=1
        fi
    done

    if [[ $missing -eq 1 ]]; then
        log_error "Missing dependencies. Aborting."; exit 1
    fi

    # ── Pick subtitle renderer: prefer libass, fall back to Python+Pillow ──
    if ffmpeg -filters 2>/dev/null | grep -q "subtitles"; then
        log_ok "Subtitle renderer: ffmpeg libass (subtitles filter)"
        SUBTITLE_RENDERER="libass"
    else
        log_warn "ffmpeg subtitles filter (libass) not found — checking Python+Pillow fallback..."
        local py_ok=0
        for py in python3 python; do
            if command -v "$py" &>/dev/null; then
                if "$py" -c "from PIL import Image, ImageDraw, ImageFont" 2>/dev/null; then
                    log_ok "Subtitle renderer: Python+Pillow  ($(command -v $py))"
                    SUBTITLE_RENDERER="python"
                    PYTHON_BIN="$py"
                    py_ok=1
                    break
                fi
            fi
        done
        if [[ $py_ok -eq 0 ]]; then
            log_error "No subtitle renderer available."
            echo ""
            echo -e "  Fix A — install Pillow (fastest for Termux):"
            echo -e "    ${YELLOW}pip install pillow${RESET}"
            echo ""
            echo -e "  Fix B — get ffmpeg with libass via tur-repo:"
            echo -e "    ${YELLOW}pkg install tur-repo && pkg install ffmpeg${RESET}"
            echo ""
            exit 1
        fi
    fi
}

# ─────────────────────────────────────────────
#  DIRECTORY SETUP
# ─────────────────────────────────────────────
setup_dirs() {
    log_step "Setting up directories"
    for dir in "$VIDEOS_DIR" "$SCRIPTS_DIR" "$VOICEOVER_DIR" "$OUTPUT_DIR"; do
        mkdir -p "$dir"
        log_ok "Ready: $dir"
    done
}

# ─────────────────────────────────────────────
#  AUTO-DETECT FONT
# ─────────────────────────────────────────────
detect_font() {
    if [[ -n "$FONT_FILE" && -f "$FONT_FILE" ]]; then
        log_ok "Using configured font: $FONT_FILE"
        return
    fi
    local candidates=(
        # ── Termux (Android) ──
        "/data/data/com.termux/files/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"
        "/data/data/com.termux/files/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
        # ── Linux ──
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
        "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf"
        "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"
        # ── macOS ──
        "/System/Library/Fonts/Helvetica.ttc"
        "/Library/Fonts/Arial Bold.ttf"
        # ── Windows (WSL) ──
        "/Windows/Fonts/arialbd.ttf"
        "/mnt/c/Windows/Fonts/arialbd.ttf"
    )
    for f in "${candidates[@]}"; do
        if [[ -f "$f" ]]; then
            FONT_FILE="$f"
            log_ok "Auto-detected font: $FONT_FILE"
            return
        fi
    done
    # Last resort: find any bold .ttf on the system
    local search_roots="/usr/share/fonts /data/data/com.termux/files/usr/share/fonts /System/Library/Fonts /Library/Fonts"
    FONT_FILE=$(find $search_roots 2>/dev/null \
        -name "*.ttf" | grep -i "bold" | head -1 || true)
    if [[ -n "$FONT_FILE" ]]; then
        log_ok "Found font: $FONT_FILE"
    else
        # Subtitles will still render via libass with its built-in font
        log_warn "No font file found — libass will use its built-in fallback font."
        FONT_FILE=""
    fi
}

# ─────────────────────────────────────────────
#  GET AUDIO DURATION
# ─────────────────────────────────────────────
get_audio_duration() {
    local audio_file="$1"
    if [[ -f "$audio_file" ]]; then
        ffprobe -v error -show_entries format=duration \
            -of default=noprint_wrappers=1:nokey=1 "$audio_file" 2>/dev/null || echo "0"
    else
        echo "0"
    fi
}

# ─────────────────────────────────────────────
#  WORD TIMING ENGINE
#  Distributes word display times across total duration
# ─────────────────────────────────────────────
calculate_word_timings() {
    local script_file="$1"
    local total_duration="$2"   # seconds (float), 0 = estimate from WPM
    local output_file="$3"      # destination: one "START END WORD" per line

    # Read all words into array
    local raw_text
    raw_text=$(cat "$script_file" | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' | sed 's/^ //;s/ $//')
    read -ra WORDS <<< "$raw_text"
    local word_count=${#WORDS[@]}

    if [[ $word_count -eq 0 ]]; then
        log_error "Script file is empty: $script_file"
        return 1
    fi

    # If no audio duration provided, estimate from WPM
    if [[ $(echo "$total_duration <= 0" | bc -l) -eq 1 ]]; then
        total_duration=$(echo "scale=3; $word_count / ($WORDS_PER_MINUTE / 60)" | bc -l)
        log_warn "No audio — estimating duration: ${total_duration}s for $word_count words"
    fi

    log_info "Distributing $word_count words over ${total_duration}s"

    # ── Assign weights based on character length ──
    local -a weights=()
    local total_weight=0
    for word in "${WORDS[@]}"; do
        # Weight = char count + 1 (minimum 1 for short words)
        local w
        w=$(echo "${#word} + 1" | bc)
        weights+=("$w")
        total_weight=$(echo "$total_weight + $w" | bc)
    done

    # ── Write timing file ──
    > "$output_file"
    local current_time="0.000"
    for i in "${!WORDS[@]}"; do
        local word="${WORDS[$i]}"
        local weight="${weights[$i]}"

        # Duration proportional to weight
        local duration
        duration=$(echo "scale=4; ($weight / $total_weight) * $total_duration" | bc -l)

        # Clamp between min and max
        if (( $(echo "$duration < $MIN_WORD_DURATION" | bc -l) )); then
            duration="$MIN_WORD_DURATION"
        elif (( $(echo "$duration > $MAX_WORD_DURATION" | bc -l) )); then
            duration="$MAX_WORD_DURATION"
        fi

        local end_time
        end_time=$(echo "scale=4; $current_time + $duration" | bc -l)

        # Don't exceed total duration
        if (( $(echo "$end_time > $total_duration" | bc -l) )); then
            end_time="$total_duration"
        fi

        echo "$current_time $end_time $word" >> "$output_file"
        current_time="$end_time"

        # Break if we've used up all the time
        if (( $(echo "$current_time >= $total_duration" | bc -l) )); then
            break
        fi
    done

    log_ok "Word timings written: $output_file (${word_count} words)"
}

# ─────────────────────────────────────────────
#  BUILD ASS SUBTITLE FILE
#  Uses libass (subtitles filter) instead of drawtext.
#  Drawtext requires libfreetype which may not be present on Termux;
#  libass is almost always compiled in and produces better-looking text.
# ─────────────────────────────────────────────
build_ass_file() {
    local timing_file="$1"
    local ass_out="$2"   # output .ass file path

    # ── ASS colour format: &HAABBGGRR (alpha, blue, green, red) ──
    # White = &H00FFFFFF,  Black outline = &H00000000
    local primary_color="&H00FFFFFF"
    local outline_color="&H00000000"
    local shadow_color="&H80000000"

    # Font name: use detected font basename or fall back to "Arial"
    local font_name="Arial"
    if [[ -n "$FONT_FILE" ]]; then
        font_name=$(basename "$FONT_FILE" | sed 's/\.[^.]*$//' | sed 's/-Bold//;s/_Bold//')
    fi

    # ── Write ASS header ──
    cat > "$ass_out" << ASS_HEADER
[Script Info]
ScriptType: v4.00+
WrapStyle: 0
ScaledBorderAndShadow: yes
PlayResX: ${OUT_W}
PlayResY: ${OUT_H}

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,${font_name},${FONT_SIZE},${primary_color},&H000000FF,${outline_color},${shadow_color},-1,0,0,0,100,100,0,0,1,${FONT_BORDER_WIDTH},2,2,10,10,${PADDING_BOTTOM},1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
ASS_HEADER

    local count=0

    # ── One Dialogue line per word ──
    while IFS=' ' read -r start end word; do
        [[ -z "$word" ]] && continue

        # Convert decimal seconds → ASS time H:MM:SS.cc (centiseconds)
        local fmt_start fmt_end
        fmt_start=$(awk "BEGIN{
            t=$start
            h=int(t/3600); t-=h*3600
            m=int(t/60);   t-=m*60
            s=int(t);      cs=int((t-s)*100)
            printf \"%d:%02d:%02d.%02d\", h,m,s,cs
        }")
        fmt_end=$(awk "BEGIN{
            t=$end
            h=int(t/3600); t-=h*3600
            m=int(t/60);   t-=m*60
            s=int(t);      cs=int((t-s)*100)
            printf \"%d:%02d:%02d.%02d\", h,m,s,cs
        }")

        # Escape braces (ASS override tag delimiters)
        local safe_word
        safe_word=$(echo "$word" | sed 's/{/\\{/g; s/}/\\}/g')

        echo "Dialogue: 0,${fmt_start},${fmt_end},Default,,0,0,0,,${safe_word}" >> "$ass_out"
        (( count++ )) || true
    done < "$timing_file"

    if [[ $count -eq 0 ]]; then
        log_error "No subtitle entries generated from: $timing_file"
        return 1
    fi

    log_ok "ASS subtitle file built: $ass_out ($count words)"
}

# ─────────────────────────────────────────────
#  GET VIDEO DURATION
# ─────────────────────────────────────────────
get_video_duration() {
    local video="$1"
    ffprobe -v error -show_entries format=duration \
        -of default=noprint_wrappers=1:nokey=1 "$video" 2>/dev/null || echo "0"
}

# ─────────────────────────────────────────────
#  PICK RANDOM VIDEO FROM FOLDER
# ─────────────────────────────────────────────
pick_random_video() {
    local dir="$1"
    local -a vids=()
    while IFS= read -r -d '' f; do
        vids+=("$f")
    done < <(find "$dir" -maxdepth 1 \( -iname "*.mp4" -o -iname "*.mkv" \
        -o -iname "*.mov" -o -iname "*.webm" -o -iname "*.avi" \) -print0 2>/dev/null)

    if [[ ${#vids[@]} -eq 0 ]]; then
        log_error "No video files found in: $dir"
        echo ""
        return 1
    fi
    local idx=$(( RANDOM % ${#vids[@]} ))
    echo "${vids[$idx]}"
}

# ─────────────────────────────────────────────
#  FIND MATCHING VOICEOVER
#  Looks for audio file with same base name as script
# ─────────────────────────────────────────────
find_voiceover() {
    local script_base="$1"   # filename without extension
    for ext in mp3 wav ogg m4a aac flac; do
        local candidate="${VOICEOVER_DIR}/${script_base}.${ext}"
        if [[ -f "$candidate" ]]; then
            echo "$candidate"
            return
        fi
    done
    echo ""  # not found
}

# ─────────────────────────────────────────────
#  PYTHON+PILLOW SUBTITLE RENDERER
#  Writes a self-contained Python script to $tmpdir and calls it.
#  Works on any ffmpeg build — no libass/libfreetype needed.
#  Flow: ffmpeg decode → raw RGB24 frames → Python draws text → ffmpeg encode
# ─────────────────────────────────────────────
write_python_renderer() {
    local py_file="$1"
    cat > "$py_file" << 'PYEOF_RENDERER'
#!/usr/bin/env python3
"""
MC Brainrot subtitle renderer.
Pipes raw RGB24 frames from ffmpeg, draws word-by-word text with Pillow,
pipes back to a second ffmpeg for encoding. No libass/libfreetype needed.
"""
import subprocess, sys, os, argparse
from PIL import Image, ImageDraw, ImageFont

def load_timings(path):
    words = []
    with open(path) as f:
        for line in f:
            parts = line.strip().split(' ', 2)
            if len(parts) == 3:
                words.append((float(parts[0]), float(parts[1]), parts[2]))
    return words

def word_at(words, t):
    for s, e, w in words:
        if s <= t < e:
            return w
    return ""

def load_font(font_file, size):
    candidates = [
        font_file,
        "/data/data/com.termux/files/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
        "/data/data/com.termux/files/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
    ]
    for path in candidates:
        if path and os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    # Pillow built-in fallback (small but always works)
    try:
        return ImageFont.load_default(size=size)
    except Exception:
        return ImageFont.load_default()

def render(args):
    words    = load_timings(args.timing)
    font     = load_font(args.font_file, args.font_size)
    W, H     = args.width, args.height
    FPS      = args.fps
    DUR      = args.duration
    PAD      = args.padding_bottom
    OUTLINE  = args.border_width
    n_frames = int(DUR * FPS)
    fsize    = W * H * 3

    # ── Decode: ffmpeg → raw RGB24 ──
    dec_cmd = [
        'ffmpeg', '-loglevel', 'error',
        '-stream_loop', '-1', '-i', args.bg_video,
        '-t', str(DUR),
        '-vf', f'scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},setsar=1',
        '-r', str(FPS), '-f', 'rawvideo', '-pix_fmt', 'rgb24', 'pipe:1'
    ]

    # ── Encode: raw RGB24 → mp4 ──
    enc_cmd = [
        'ffmpeg', '-loglevel', 'error', '-y',
        '-f', 'rawvideo', '-pix_fmt', 'rgb24',
        '-s', f'{W}x{H}', '-r', str(FPS), '-i', 'pipe:0',
    ]
    if args.audio and os.path.exists(args.audio):
        enc_cmd += ['-i', args.audio, '-c:a', 'aac', '-b:a', '192k', '-shortest']
    else:
        enc_cmd += ['-an']
    enc_cmd += [
        '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', str(args.crf),
        '-pix_fmt', 'yuv420p', '-movflags', '+faststart', args.output
    ]

    dec = subprocess.Popen(dec_cmd, stdout=subprocess.PIPE)
    enc = subprocess.Popen(enc_cmd, stdin=subprocess.PIPE)

    try:
        for fn in range(n_frames):
            raw = dec.stdout.read(fsize)
            if len(raw) < fsize:
                break

            t    = fn / FPS
            word = word_at(words, t)
            img  = Image.frombytes('RGB', (W, H), raw)

            if word:
                draw = ImageDraw.Draw(img)
                try:
                    bbox = draw.textbbox((0, 0), word, font=font)
                    tw, th = bbox[2]-bbox[0], bbox[3]-bbox[1]
                except AttributeError:
                    tw, th = draw.textsize(word, font=font)
                x = (W - tw) // 2
                y = H - th - PAD

                # Black outline
                for dx in range(-OUTLINE, OUTLINE + 1):
                    for dy in range(-OUTLINE, OUTLINE + 1):
                        if dx*dx + dy*dy <= OUTLINE*OUTLINE + OUTLINE:
                            draw.text((x+dx, y+dy), word, font=font, fill=(0, 0, 0))
                # White fill
                draw.text((x, y), word, font=font, fill=(255, 255, 255))

            enc.stdin.write(img.tobytes())

            if fn % FPS == 0:
                pct = int(100 * fn / n_frames)
                print(f'\r  Rendering... {pct:3d}%  ({fn}/{n_frames} frames)', end='', flush=True)

        print(f'\r  Rendering... 100%  ({n_frames}/{n_frames} frames)')
    finally:
        dec.stdout.close()
        dec.wait()
        enc.stdin.close()
        enc.wait()

if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('--bg_video');   p.add_argument('--timing')
    p.add_argument('--output');     p.add_argument('--audio', default='')
    p.add_argument('--width',  type=int, default=1080)
    p.add_argument('--height', type=int, default=1920)
    p.add_argument('--fps',    type=int, default=30)
    p.add_argument('--duration',     type=float)
    p.add_argument('--font-size',    type=int, default=90)
    p.add_argument('--font-file',    default='')
    p.add_argument('--padding-bottom', type=int, default=220)
    p.add_argument('--border-width', type=int, default=6)
    p.add_argument('--crf',          type=int, default=23)
    render(p.parse_args())
PYEOF_RENDERER
    chmod +x "$py_file"
}

# ─────────────────────────────────────────────
#  CORE: GENERATE ONE SHORT
# ─────────────────────────────────────────────
generate_short() {
    local script_file="$1"
    local script_base
    script_base=$(basename "$script_file" | sed 's/\.[^.]*$//')

    log_step "Generating: $script_base"

    # ── Temp directory for this job (Termux-safe) ──
    local tmpdir
    tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/brainrot_XXXXXX")
    trap "rm -rf '$tmpdir'" RETURN

    # ── Find a background video ──
    local bg_video
    bg_video=$(pick_random_video "$VIDEOS_DIR")
    if [[ -z "$bg_video" ]]; then
        log_error "Cannot generate '$script_base' — no background videos."
        return 1
    fi
    log_info "Background: $(basename "$bg_video")"

    # ── Find voiceover ──
    local audio_file
    audio_file=$(find_voiceover "$script_base")
    local audio_duration=0
    if [[ -n "$audio_file" ]]; then
        audio_duration=$(get_audio_duration "$audio_file")
        log_info "Voiceover: $(basename "$audio_file") (${audio_duration}s)"
    else
        log_warn "No voiceover found for '$script_base'. Video will be muted."
    fi

    # ── Calculate word timings ──
    local timing_file="${tmpdir}/timings.txt"
    if ! calculate_word_timings "$script_file" "$audio_duration" "$timing_file"; then
        log_error "Failed to compute word timings."
        return 1
    fi

    # ── Determine final video duration ──
    local final_duration="$audio_duration"
    if (( $(echo "$final_duration <= 0" | bc -l) )); then
        # No audio: use total time from last word
        final_duration=$(tail -1 "$timing_file" | awk '{print $2}')
        # Add 0.5s padding at end
        final_duration=$(echo "$final_duration + 0.5" | bc -l)
    fi
    log_info "Final duration: ${final_duration}s"

    # ── Check if background is long enough; if not, loop it ──
    local bg_duration
    bg_duration=$(get_video_duration "$bg_video")
    local loop_flag=""
    if (( $(echo "$bg_duration < $final_duration" | bc -l) )); then
        log_warn "Background too short (${bg_duration}s), will loop."
        loop_flag="-stream_loop -1"
    fi

    # ── Output path ──
    local output_file="${OUTPUT_DIR}/${script_base}_$(date +%Y%m%d_%H%M%S).mp4"

    # ── Dispatch to correct subtitle renderer ──
    if [[ "$SUBTITLE_RENDERER" == "libass" ]]; then
        # libass path: burn ASS subtitles via ffmpeg subtitles= filter
        local ass_file="${tmpdir}/subtitles.ass"
        if ! build_ass_file "$timing_file" "$ass_file"; then return 1; fi
        local escaped_ass
        escaped_ass=$(echo "$ass_file" | sed 's/\\/\\\\/g' | sed 's/:/\\:/g')
        local vf="scale=${OUT_W}:${OUT_H}:force_original_aspect_ratio=increase,"
        vf+="crop=${OUT_W}:${OUT_H},setsar=1,subtitles='${escaped_ass}'"
        log_info "Rendering video (libass)..."
        if [[ -n "$audio_file" ]]; then
            ffmpeg -y $loop_flag -i "$bg_video" -i "$audio_file" -t "$final_duration" \
                -vf "$vf" -map 0:v:0 -map 1:a:0 \
                -c:v libx264 -preset ultrafast -crf "$CRF" -r "$FPS" \
                -c:a aac -b:a 192k -ar 44100 -shortest \
                -movflags +faststart -pix_fmt yuv420p "$output_file" 2>&1 | \
                grep -E "(Error|error|No such)" || true
        else
            ffmpeg -y $loop_flag -i "$bg_video" -t "$final_duration" \
                -vf "$vf" -map 0:v:0 -an \
                -c:v libx264 -preset ultrafast -crf "$CRF" -r "$FPS" \
                -movflags +faststart -pix_fmt yuv420p "$output_file" 2>&1 | \
                grep -E "(Error|error|No such)" || true
        fi

    elif [[ "$SUBTITLE_RENDERER" == "python" ]]; then
        # Python+Pillow path: draw subtitles frame-by-frame, zero filter deps
        local py_script="${tmpdir}/subtitle_render.py"
        write_python_renderer "$py_script"
        log_info "Rendering video (Python+Pillow — this may take a minute on mobile)..."
        "$PYTHON_BIN" "$py_script" \
            --bg             "$bg_video"        \
            --timing         "$timing_file"     \
            --output         "$output_file"     \
            --audio          "${audio_file:-}"  \
            --width          "$OUT_W"           \
            --height         "$OUT_H"           \
            --fps            "$FPS"             \
            --duration       "$final_duration"  \
            --font-size      "$FONT_SIZE"       \
            --font-file      "${FONT_FILE:-}"   \
            --padding-bottom "$PADDING_BOTTOM"  \
            --border-width   "$FONT_BORDER_WIDTH" \
            --crf            "$CRF"
        echo ""
    else
        log_error "SUBTITLE_RENDERER not set — run check_deps first."
        return 1
    fi

    if [[ -f "$output_file" ]]; then
        local size
        size=$(du -h "$output_file" | cut -f1)
        log_ok "Output: $output_file ($size)"
    else
        log_error "Failed to produce output file: $output_file"
        return 1
    fi
}

# ─────────────────────────────────────────────
#  INTERACTIVE MENU
# ─────────────────────────────────────────────
show_menu() {
    echo ""
    echo -e "${BOLD}${CYAN}"
    echo "  ╔══════════════════════════════════════╗"
    echo "  ║   MC BRAINROT GENERATOR  🧠 ⛏️        ║"
    echo "  ╚══════════════════════════════════════╝"
    echo -e "${RESET}"
    echo -e "  ${YELLOW}[1]${RESET} Generate from a specific script file"
    echo -e "  ${YELLOW}[2]${RESET} Generate from ALL scripts in ./scripts/"
    echo -e "  ${YELLOW}[3]${RESET} List available scripts"
    echo -e "  ${YELLOW}[4]${RESET} List available background videos"
    echo -e "  ${YELLOW}[5]${RESET} List available voiceovers"
    echo -e "  ${YELLOW}[6]${RESET} Show config"
    echo -e "  ${YELLOW}[q]${RESET} Quit"
    echo ""
    echo -n "  Choice: "
}

list_files() {
    local dir="$1"
    local label="$2"
    echo ""
    log_step "$label"
    local count=0
    while IFS= read -r -d '' f; do
        echo -e "  ${GREEN}▸${RESET} $(basename "$f")"
        (( count++ )) || true
    done < <(find "$dir" -maxdepth 1 -type f -print0 2>/dev/null | sort -z)
    [[ $count -eq 0 ]] && log_warn "No files found in $dir"
    echo ""
}

show_config() {
    echo ""
    log_step "Current Configuration"
    echo -e "  ${CYAN}Videos dir:${RESET}      $VIDEOS_DIR"
    echo -e "  ${CYAN}Scripts dir:${RESET}     $SCRIPTS_DIR"
    echo -e "  ${CYAN}Voiceover dir:${RESET}   $VOICEOVER_DIR"
    echo -e "  ${CYAN}Output dir:${RESET}      $OUTPUT_DIR"
    echo -e "  ${CYAN}Resolution:${RESET}      ${OUT_W}x${OUT_H}"
    echo -e "  ${CYAN}Font size:${RESET}       $FONT_SIZE"
    echo -e "  ${CYAN}Font file:${RESET}       ${FONT_FILE:-auto-detect}"
    echo -e "  ${CYAN}FPS:${RESET}             $FPS"
    echo -e "  ${CYAN}CRF:${RESET}             $CRF (quality)"
    echo -e "  ${CYAN}Preset:${RESET}          $PRESET"
    echo -e "  ${CYAN}WPM estimate:${RESET}    $WORDS_PER_MINUTE"
    echo ""
}

# ─────────────────────────────────────────────
#  ARGUMENT PARSING & ENTRYPOINT
# ─────────────────────────────────────────────
usage() {
    echo ""
    echo -e "${BOLD}Usage:${RESET}"
    echo "  $0                          → interactive menu"
    echo "  $0 -s <script_file>         → generate from specific script"
    echo "  $0 -a                       → generate from all scripts"
    echo "  $0 -s <script_file> -v <voiceover_file>  → with custom audio"
    echo ""
    echo -e "${BOLD}Folder structure expected:${RESET}"
    echo "  ./videos/     ← Minecraft .mp4/.mkv gameplay clips"
    echo "  ./scripts/    ← .txt files, one per video"
    echo "  ./voiceover/  ← .mp3/.wav TTS audio (same name as script)"
    echo "  ./output/     ← rendered shorts appear here"
    echo ""
    echo -e "${BOLD}Example script file (scripts/sigma_grind.txt):${RESET}"
    echo "  Every sigma knows that the grind never stops you wake up"
    echo "  you mine diamonds you build your empire nobody can stop"
    echo "  the minecraft grindset bro it is absolutely over for you"
    echo ""
}

main() {
    # ── Header ──
    echo ""
    echo -e "${BOLD}${GREEN}"
    echo "  ╔═══════════════════════════════════════════════╗"
    echo "  ║  🧱  MINECRAFT BRAINROT SHORTS GENERATOR  🧱  ║"
    echo "  ╚═══════════════════════════════════════════════╝"
    echo -e "${RESET}"

    check_deps
    setup_dirs
    detect_font

    # ── Handle CLI args ──
    local specific_script=""
    local custom_audio=""
    local generate_all=false

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -s|--script)    specific_script="$2"; shift 2 ;;
            -v|--voiceover) custom_audio="$2"; shift 2 ;;
            -a|--all)       generate_all=true; shift ;;
            -h|--help)      usage; exit 0 ;;
            *)              log_error "Unknown argument: $1"; usage; exit 1 ;;
        esac
    done

    # ── CLI mode: specific script ──
    if [[ -n "$specific_script" ]]; then
        if [[ ! -f "$specific_script" ]]; then
            log_error "Script not found: $specific_script"
            exit 1
        fi
        if [[ -n "$custom_audio" ]]; then
            # Temporarily symlink audio to voiceover dir with matching name
            local base
            base=$(basename "$specific_script" | sed 's/\.[^.]*$//')
            local ext="${custom_audio##*.}"
            local tmp_link="${VOICEOVER_DIR}/${base}.${ext}"
            ln -sf "$(realpath "$custom_audio")" "$tmp_link"
            generate_short "$specific_script"
            rm -f "$tmp_link"
        else
            generate_short "$specific_script"
        fi
        exit 0
    fi

    # ── CLI mode: all scripts ──
    if [[ "$generate_all" == true ]]; then
        local count=0
        while IFS= read -r -d '' f; do
            generate_short "$f" && (( count++ )) || true
        done < <(find "$SCRIPTS_DIR" -maxdepth 1 -iname "*.txt" -print0 2>/dev/null)
        echo ""
        log_ok "Done! Generated $count video(s) in $OUTPUT_DIR"
        exit 0
    fi

    # ── Interactive menu mode ──
    while true; do
        show_menu
        read -r choice
        case "$choice" in
            1)
                echo ""
                echo -n "  Enter path to script file: "
                read -r script_path
                if [[ -f "$script_path" ]]; then
                    generate_short "$script_path"
                else
                    log_error "File not found: $script_path"
                fi
                ;;
            2)
                local count=0
                while IFS= read -r -d '' f; do
                    generate_short "$f" && (( count++ )) || true
                done < <(find "$SCRIPTS_DIR" -maxdepth 1 -iname "*.txt" -print0 2>/dev/null)
                echo ""
                log_ok "Generated $count video(s) in $OUTPUT_DIR"
                ;;
            3) list_files "$SCRIPTS_DIR"   "Scripts in $SCRIPTS_DIR" ;;
            4) list_files "$VIDEOS_DIR"    "Videos in $VIDEOS_DIR" ;;
            5) list_files "$VOICEOVER_DIR" "Voiceovers in $VOICEOVER_DIR" ;;
            6) show_config ;;
            q|Q) echo ""; log_ok "Goodbye!"; exit 0 ;;
            *) log_warn "Invalid choice. Enter 1-6 or q." ;;
        esac
    done
}

main "$@"
