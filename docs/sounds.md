# Focus 的声音

白、粉红和棕色噪音由代码生成（`Noise.swift`）。其余六种是录音，都来自 Freesound，以 CC0（放弃版权，可自由使用和分发）发布，2026-12-28 核对过页面上的授权。

| 文件 | 录音 | 作者 |
| --- | --- | --- |
| `rain.caf` | [Rain (Heavy)_From open window.wav](https://freesound.org/people/KaleidacousticsAudio/sounds/630424/) | KaleidacousticsAudio |
| `waves.caf` | [Ocean Lake Sea Shore Waves.wav](https://freesound.org/people/GLM_KG/sounds/240645/) | GLM_KG |
| `stream.caf` | [stream2.wav](https://freesound.org/people/gluckose/sounds/333987/) | gluckose |
| `wind.caf` | [Wind Through Trees](https://freesound.org/people/Yoyodaman234/sounds/335889/) | Yoyodaman234 |
| `fire.caf` | [Crackling Fire](https://freesound.org/people/Sauron974/sounds/204348/) | Sauron974 |
| `crickets.caf` | [Night Woods](https://freesound.org/people/widgetstudios/sounds/532301/) | widgetstudios |

## 做过的处理

1. 截取 60 到 80 秒，去掉听不见的低频，两个声道调到一样响。
2. 音量统一到 -20 LUFS（响度单位），峰值限制在 0.7。
3. 结尾后的 4 秒淡入到开头，所以首尾能接上。
4. 存成 Opus（一种有损压缩格式），48 kHz，装在 CAF 文件里。细节少的录音用较低的码率：水声大的 `rain`、`waves` 为 108 kbps，`wind` 为 96 kbps，其余为 80 kbps。

换录音时用 ffmpeg 压缩，先把循环接上半秒，再装进 CAF（`L` 是 `Sound.loop` 加 0.5 秒）：

```
ffmpeg -stream_loop 1 -i loop.flac -t L -af aresample=48000:resampler=soxr -c:a libopus -b:a 96k -vbr on -application audio rain.opus
ffmpeg -i rain.opus -map_metadata -1 -c copy rain.caf
```

每个文件是一整段循环，再加上它开头的半秒。播放时从 0.2 秒开始，取正好一段循环的长度（`Sound.loop`）反复播放，这样编码器在文件两端加的空白不会被听到。换录音时，两者要一起改。
