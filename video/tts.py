# -*- coding: utf-8 -*-
"""Narration for the localized intro video: one WAV per sentence per language, from Azure Speech (neural voices), free F0 tier.
The key is read from ~/.waad-speech-key (written by the owner; never printed, never committed); the region from
~/.waad-speech-region (default uaenorth). Output: video/public/vo-<lang>/<n>.wav + times.json (each sentence's length).

  python3 video/tts.py samples          one short sample per language (to choose the voices)
  python3 video/tts.py build [lang…]    the nine sentences of the narration for each language (from video/public/vo-xl.json)
"""
import json, os, sys, struct, urllib.request, wave
HERE = os.path.dirname(os.path.abspath(__file__))
KEY = open(os.path.expanduser('~/.waad-speech-key')).read().strip()
REGION = (open(os.path.expanduser('~/.waad-speech-region')).read().strip() if os.path.exists(os.path.expanduser('~/.waad-speech-region')) else 'uaenorth')
# deep, formal, calm male voices, the closest to the Arabic narrator's tone (owner: «نفس نبرة صوت بندر»)
VOICES = {'en': ('en-US', 'en-US-AndrewNeural'), 'ur': ('ur-PK', 'ur-PK-AsadNeural'), 'hi': ('hi-IN', 'hi-IN-MadhurNeural'),
          'tl': ('fil-PH', 'fil-PH-AngeloNeural'), 'bn': ('bn-BD', 'bn-BD-PradeepNeural'), 'zh': ('zh-CN', 'zh-CN-YunyangNeural')}
SAMPLE = {'en': 'Your whole company, in one system: Waad.', 'ur': 'آپ کی پوری کمپنی، ایک ہی نظام میں: Waad۔',
          'hi': 'आपकी पूरी कंपनी, एक ही सिस्टम में: Waad।', 'tl': 'Ang buong kumpanya mo, sa iisang sistema: Waad.',
          'bn': 'আপনার পুরো কোম্পানি, একটি সিস্টেমে: Waad।', 'zh': '您的整个公司，尽在一个系统：Waad。'}

def esc(t): return t.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
def speak(lang, text, out, rate='-6%'):
    loc, voice = VOICES[lang]
    ssml = ('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="%s"><voice name="%s"><prosody rate="%s" pitch="-4%%">%s</prosody></voice></speak>'
            % (loc, voice, rate, esc(text)))
    req = urllib.request.Request('https://%s.tts.speech.microsoft.com/cognitiveservices/v1' % REGION, data=ssml.encode('utf-8'), method='POST',
        headers={'Ocp-Apim-Subscription-Key': KEY, 'Content-Type': 'application/ssml+xml', 'X-Microsoft-OutputFormat': 'riff-48khz-16bit-mono-pcm', 'User-Agent': 'waad-video'})
    import time, http.client
    for i in range(6):   # the network drops now and then: retry the sentence
        try: data = urllib.request.urlopen(req, timeout=60).read(); break
        except (http.client.IncompleteRead, urllib.error.URLError, OSError) as e:
            if i == 5: raise
            time.sleep(4 + 4 * i)
    open(out, 'wb').write(data)
    with wave.open(out) as w: return w.getnframes() / w.getframerate()

# the owner's brand-intro line (the Arabic clip says: «في عالم تعتمد فيه القرارات على الدقة، تبقى الثقة هي الأساس. وعد: حلول دقيقة لوعد موثوق»)
INTRO = {'en': 'In a world where decisions depend on precision, trust remains the foundation. Waad: precise solutions, a promise you can trust.',
         'ur': 'ایک ایسی دنیا میں جہاں فیصلے درستگی پر منحصر ہیں، اعتماد ہی بنیاد ہے۔ Waad: درست حل، قابلِ اعتماد وعدہ۔',
         'hi': 'जहाँ फ़ैसले सटीकता पर टिके हों, वहाँ भरोसा ही नींव है। Waad: सटीक समाधान, भरोसेमंद वादा।',
         'tl': 'Sa mundong nakasalalay sa katumpakan ang bawat desisyon, tiwala pa rin ang pundasyon. Waad: tumpak na solusyon, maaasahang pangako.',
         'bn': 'যে পৃথিবীতে সিদ্ধান্ত নির্ভর করে নির্ভুলতার ওপর, সেখানে আস্থাই ভিত্তি। Waad: নির্ভুল সমাধান, বিশ্বস্ত প্রতিশ্রুতি।',
         'zh': '在决策依赖精准的世界里，信任始终是根本。Waad：精准的解决方案，值得信赖的承诺。'}

if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'samples'
    if cmd == 'samples':
        d = os.path.join(HERE, 'out', 'voice-samples'); os.makedirs(d, exist_ok=True)
        for l in VOICES: print(l, round(speak(l, SAMPLE[l], os.path.join(d, l + '.wav')), 2), 's')
    elif cmd == 'intro':
        # must end before the logo scene does (~9.4 s): speed up a little when a language runs long
        for l in (sys.argv[2:] or list(VOICES)):
            out = os.path.join(HERE, 'public', 'vo-' + l, 'intro.wav'); rate = -6
            while True:
                d = speak(l, INTRO[l], out, '%+d%%' % rate)
                if d <= 9.3 or rate >= 14: break
                rate += 4
            print(l, round(d, 2), 's at', rate, '%')
    elif cmd == 'build':
        src = json.load(open(os.path.join(HERE, 'public', 'vo-xl.json'), encoding='utf-8'))
        for l in (sys.argv[2:] or list(VOICES)):
            d = os.path.join(HERE, 'public', 'vo-' + l); os.makedirs(d, exist_ok=True)
            times = [round(speak(l, s, os.path.join(d, '%d.wav' % i)), 3) for i, s in enumerate(src[l]['narration'])]
            json.dump(times, open(os.path.join(d, 'times.json'), 'w')); print(l, times)
        # every language's sentence lengths for the composition (src/voXl.ts)
        allt = {}
        for l in VOICES:
            f = os.path.join(HERE, 'public', 'vo-' + l, 'times.json')
            if os.path.exists(f): allt[l] = json.load(open(f))
        open(os.path.join(HERE, 'src', 'voXl.ts'), 'w', encoding='utf-8').write(
            '// the length (seconds) of each narration sentence per language, written by video/tts.py build\n'
            'export const VO_XL: Record<string, number[]> = %s;\n' % json.dumps(allt))
