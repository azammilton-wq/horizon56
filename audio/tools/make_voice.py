"""Speaks the announcements and the crowd murmur with Kokoro-82M, a neural voice that runs offline.

python3 audio/tools/make_voice.py <folder with kokoro-v1.0.onnx and voices-v1.0.bin> [voice|crowd] [--check <faster-whisper model>] [--only <names>]

Needs kokoro-onnx, scipy, soundfile and ffmpeg. The model files are at
github.com/thewh1teagle/kokoro-onnx, release model-files-v1.0.
"""
import argparse

from kokoro_onnx import Kokoro

from synth import *

R = 24000
VOICE = "af_heart"
SPEED = 0.92

# Phonemes, so that the names sound as Dhaka people say them. Order as in data/route.json.
STATIONS = [
    ("Uttara North", "ˈʊttəɹˌɑ nˈɔɹθ"),
    ("Uttara Center", "ˈʊttəɹˌɑ sˈɛntəɹ"),
    ("Uttara South", "ˈʊttəɹˌɑ sˈWθ"),
    ("Pallabi", "pˈɔlˌɑbi"),
    ("Mirpur Eleven", "mˈiɹpuɹ ɪlˈɛvən"),
    ("Mirpur Ten", "mˈiɹpuɹ tˈɛn"),
    ("Kazipara", "kˈɑʤipˌɑɹə"),
    ("Shewrapara", "ʃˈAɔɹˌɑpˈɑɹə"),
    ("Agargaon", "ˌɑɡɑɹɡˈWn"),
]
NEXT = "ðə nˈɛkst stˈAʃən ɪz"
ARRIVE = "əɹˈIvɪŋ æt"
GAP = "plˈiz mˈInd ðə ɡˈæp."


def lines():
    """File name, words, phonemes. The numbers are places in STATIONS, for both ways."""
    last = len(STATIONS) - 1
    for i, (name, sound) in enumerate(STATIONS):
        if i < last:
            yield f"start_{i}", f"This is {name}. This train goes to {STATIONS[last][0]}.", f"ðɪs ɪz {sound}. ðɪs tɹˈAn ɡˈOz tə {STATIONS[last][1]}."
        if i > 0:
            yield f"next_{i}", f"The next station is {name}.", f"{NEXT} {sound}."
            if i < last:
                yield f"arrive_{i}", f"Arriving at {name}. Please mind the gap.", f"{ARRIVE} {sound}. {GAP}"
    yield f"arrive_{last}", f"Arriving at {STATIONS[last][0]}, the last stop. Thank you for travelling.", f"{ARRIVE} {STATIONS[last][1]}, ðə lˈæst stˈɑp. θˈæŋk ju fɔɹ tɹˈævəlɪŋ."
    for i in range(1, last + 1):
        name, sound = STATIONS[i]
        yield f"start_north_{i}", f"This is {name}. This train goes to {STATIONS[0][0]}.", f"ðɪs ɪz {sound}. ðɪs tɹˈAn ɡˈOz tə {STATIONS[0][1]}."
    yield "next_0", f"The next station is {STATIONS[0][0]}.", f"{NEXT} {STATIONS[0][1]}."
    yield "arrive_0", f"Arriving at {STATIONS[0][0]}, the last stop. Thank you for travelling.", f"{ARRIVE} {STATIONS[0][1]}, ðə lˈæst stˈɑp. θˈæŋk ju fɔɹ tɹˈævəlɪŋ."
    yield "ends_here", "This train ends here. Please leave the train.", "ðɪs tɹˈAn ˈɛndz hˈɪɹ. plˈiz lˈiv ðə tɹˈAn."
    yield "doors_closing", "Doors closing. Please stand clear.", "dˈɔɹz klˈOzɪŋ. plˈiz stˈænd klˈɪɹ."


def trim(x, start=0.03, end=0.12):
    level = np.sqrt(np.convolve(x ** 2, np.ones(240) / 240, "same"))
    loud = np.flatnonzero(level > 0.006 * level.max() + 1e-5)
    a, b = max(0, loud[0] - round(start * R)), min(len(x), loud[-1] + round(end * R))
    return fade(x[a:b], R, 0.01, 0.06)


def speaker(x):
    """The voice through a small loudspeaker: limited range, evened level, a short room."""
    x = band(band(x, 170, None, R, 2), None, 7800, R, 1)
    level = np.sqrt(np.convolve(x ** 2, np.ones(1200) / 1200, "same")) + 1e-6
    ref = np.percentile(level, 90)
    x = x * np.clip((level / ref), 0.02, None) ** -0.3
    ir = room(R, 0.18, 5000)[:, 0]
    wet = signal.fftconvolve(np.concatenate([x, np.zeros(2400)]), ir)[: len(x) + 2400]
    return fade(np.concatenate([x, np.zeros(2400)]) + 0.10 * wet, R, 0.005, 0.08)


def speech(kokoro, check, only):
    heard = None
    if check:
        from faster_whisper import WhisperModel
        heard = WhisperModel(check, device="cpu", compute_type="int8", cpu_threads=4)
    for name, words, sound in lines():
        if only and name not in only.split(","):
            continue
        x, _ = kokoro.create(sound, voice=VOICE, speed=SPEED, lang="en-us", is_phonemes=True)
        save(f"voice/{name}", speaker(trim(x)), R, -16, 4, -1.5)
        if heard:
            y, rate = sf.read(AUDIO / f"voice/{name}.ogg")
            y = signal.resample_poly(np.pad(y, 12000), 16000, rate).astype("float32")
            text = " ".join(s.text.strip() for s in heard.transcribe(y, language="en", beam_size=5)[0])
            print(f"    text:  {words}\n    heard: {text}")


def crowd(kokoro):
    """A hall full of people: many voices saying made-up syllables, so no words can be made out."""
    s = 24.0
    x = np.zeros((round(s * R), 2))
    voices = ["hf_alpha", "hf_beta", "hm_omega", "hm_psi", "am_michael", "af_sarah", "bm_george", "af_kore", "am_puck", "bf_emma",
              "hm_omega", "hf_alpha", "am_fenrir", "af_nova", "hm_psi", "hf_beta"]
    first = list("kɡʧʤtdpbmnslhɹʃ")
    vowel = ["ɑ", "i", "u", "o", "e", "ɔ", "ə"]
    for k, voice in enumerate(voices * 2):
        words = []
        for _ in range(26):
            word = "".join(rng.choice(first) + rng.choice(vowel) for _ in range(rng.integers(1, 4)))
            words.append("ˈ" + word + rng.choice(["", "", "", ",", ".", "?"]))
        talk, _ = kokoro.create(" ".join(words), voice=voice, speed=rng.uniform(0.9, 1.25), lang="en-us", is_phonemes=True)
        talk = talk / (np.std(talk) + 1e-9)
        near = rng.uniform(0.25, 1.0)
        talk = band(talk, 130, 1100 + 2300 * near, R)
        for turn in range(2):
            add(x, stereo(talk, rng.uniform(-0.9, 0.9)), rng.uniform(0, s) * R, near * 0.5)
    for _ in range(150):  # footsteps
        t = times(0.09, R)
        hit = (np.sin(2 * np.pi * rng.uniform(140, 260) * t) + 0.6 * band(noise(len(t)), 400, 2600, R)) * np.exp(-t / 0.016)
        add(x, stereo(hit, rng.uniform(-0.8, 0.8)), rng.uniform(0, s) * R, rng.uniform(0.2, 0.9))
    x = loop_reverb(x, room(R, 1.8, 3200), 1.1, 0.35)
    save("city/crowd", x, R, -23, 3)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("models", type=Path)
    parser.add_argument("what", nargs="?", choices=["voice", "crowd"])
    parser.add_argument("--check")
    parser.add_argument("--only", help="names of some announcements, with commas between them")
    args = parser.parse_args()
    engine = Kokoro(str(args.models / "kokoro-v1.0.onnx"), str(args.models / "voices-v1.0.bin"))
    if args.what != "crowd":
        speech(engine, args.check, args.only)
    if args.what != "voice":
        crowd(engine)
