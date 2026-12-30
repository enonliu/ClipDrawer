# Focus 的声音

白、粉红和棕色噪音由代码生成（`Noise.swift`）。其余六种是录音，都来自 Freesound，以 CC0（放弃版权，可自由使用和分发）发布，2026-12-28 核对过页面上的授权。

| 文件 | 录音 | 作者 |
| --- | --- | --- |
| `rain.m4a` | [Rain (Heavy)_From open window.wav](https://freesound.org/people/KaleidacousticsAudio/sounds/630424/) | KaleidacousticsAudio |
| `waves.m4a` | [Ocean Lake Sea Shore Waves.wav](https://freesound.org/people/GLM_KG/sounds/240645/) | GLM_KG |
| `stream.m4a` | [stream2.wav](https://freesound.org/people/gluckose/sounds/333987/) | gluckose |
| `wind.m4a` | [Wind Through Trees](https://freesound.org/people/Yoyodaman234/sounds/335889/) | Yoyodaman234 |
| `fire.m4a` | [Crackling Fire](https://freesound.org/people/Sauron974/sounds/204348/) | Sauron974 |
| `crickets.m4a` | [Night Woods](https://freesound.org/people/widgetstudios/sounds/532301/) | widgetstudios |

## 做过的处理

1. 截取 60 到 80 秒，去掉听不见的低频，两个声道调到一样响。
2. 音量统一到 -20 LUFS（响度单位），峰值限制在 0.7。
3. 结尾后的 4 秒淡入到开头，所以首尾能接上。
4. 存成 AAC（一种有损压缩格式），128 kbps。

每个文件是一整段循环，再加上它开头的半秒。播放时从 0.2 秒开始，取正好一段循环的长度（`Sound.loop`）反复播放，这样编码器在文件两端加的空白不会被听到。换录音时，两者要一起改。
