# 🧱 MC BRAINROT SHORTS GENERATOR

Generates **YouTube Shorts (1080x1920)** with word-by-word flashing subtitles
over Minecraft gameplay footage — complete with TTS voiceover support.

---

## 📁 Folder Structure

```
generate_brainrot.sh   ← main script
videos/                ← drop your Minecraft gameplay .mp4/.mkv clips here
scripts/               ← .txt files, one per video (your brainrot text)
voiceover/             ← TTS audio files (same base name as scripts)
output/                ← rendered shorts appear here automatically
```

---

## 🚀 Quick Start

```bash
# Make executable
chmod +x generate_brainrot.sh

# Interactive menu
./generate_brainrot.sh

# Generate one specific short
./generate_brainrot.sh -s scripts/sigma_minecraft.txt

# Generate with a specific voiceover audio
./generate_brainrot.sh -s scripts/sigma_minecraft.txt -v voiceover/sigma_minecraft.mp3

# Generate ALL scripts in ./scripts/ at once
./generate_brainrot.sh -a
```

---

## 📝 Writing Scripts

Just drop a `.txt` file in `./scripts/`. Write your brainrot in plain text — 
one continuous stream of words (no need for line breaks):

```
bro woke up at 3am to mine diamonds absolute sigma mindset no sleep
only grind the creepers fear him he built a mansion out of pure dedication
```

Each word gets its own subtitle flash automatically.

---

## 🎙️ Voiceover (TTS)

Place your pre-generated TTS audio in `./voiceover/` with the **same filename**
as your script (different extension):

| Script | Voiceover |
|---|---|
| `scripts/sigma_minecraft.txt` | `voiceover/sigma_minecraft.mp3` |
| `scripts/episode2.txt` | `voiceover/episode2.wav` |

**Supported audio formats:** `.mp3` `.wav` `.ogg` `.m4a` `.aac` `.flac`

**Recommended free TTS tools:**
- [ElevenLabs](https://elevenlabs.io) — most natural voices
- [ttsmp3.com](https://ttsmp3.com) — free browser TTS
- `espeak` / `festival` — local Linux TTS
- `edge-tts` (Python) — Microsoft neural voices, free

**edge-tts example:**
```bash
pip install edge-tts
edge-tts --voice en-US-GuyNeural --text "$(cat scripts/sigma_minecraft.txt)" \
    --write-media voiceover/sigma_minecraft.mp3
```

---

## ⚙️ Configuration

Edit the top of `generate_brainrot.sh` to customize:

| Variable | Default | Description |
|---|---|---|
| `FONT_SIZE` | `90` | Subtitle font size |
| `FONT_COLOR` | `white` | Subtitle text color |
| `FONT_BORDER_WIDTH` | `6` | Black outline thickness |
| `PADDING_BOTTOM` | `220` | px from bottom of frame |
| `WORDS_PER_MINUTE` | `280` | TTS speed estimate (no audio) |
| `MIN_WORD_DURATION` | `0.18s` | Fastest a word can flash |
| `MAX_WORD_DURATION` | `0.55s` | Slowest a word can show |
| `FPS` | `30` | Output framerate |
| `CRF` | `23` | Quality (18=great, 28=smaller) |
| `OUT_W / OUT_H` | `1080x1920` | YouTube Shorts resolution |

---

## 🎮 Getting Minecraft Gameplay

- Record your own with OBS at 1920x1080 (landscape — script auto-crops to 9:16)
- Download from YouTube with `yt-dlp`:
  ```bash
  yt-dlp -f "bestvideo[ext=mp4]" "https://youtube.com/watch?v=..." -o "videos/mc1.mp4"
  ```
- Use parkour, speedrun, or sky block footage for max engagement

---

## 📦 Dependencies

| Tool | Install |
|---|---|
| `ffmpeg` | `sudo apt install ffmpeg` |
| `ffprobe` | included with ffmpeg |
| `bc` | `sudo apt install bc` |

---

## 💡 Tips

- **Multiple backgrounds:** Drop several clips in `./videos/` — a random one gets picked per render
- **Loops:** If the gameplay clip is shorter than your script, it auto-loops
- **Batch mode:** `./generate_brainrot.sh -a` renders everything in `./scripts/` at once
- **Silent mode:** If no voiceover is found, a muted video is rendered with estimated timing
