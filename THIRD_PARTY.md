# رخص الأشياء الجاهزة اللي بيستخدمها التطبيق

| الإشي | شو بيعمل | الرخصة |
|---|---|---|
| [libtashkeel](https://github.com/mush42/libtashkeel) (`assets/voice/tashkeel.bin`، والكود منقول لـ Dart بملف `lib/voice/tashkeel.dart`) | بيحط الحركات | MIT، النص تحت |
| [lahgtna-omnivoice-v2](https://huggingface.co/oddadmix/lahgtna-omnivoice-v2) (على الكمبيوتر بس، والتطبيق فيه التسجيلات اللي طلعت منه: `assets/voice/said/`) | أصوات الحيطان، وعيّناتها المصمّمة بـ `tools/voices/samples/` (مش أصوات ناس حقيقيين) | **CC-BY-NC: مش تجاري بس** |
| [OmniVoice](https://huggingface.co/k2-fsa/OmniVoice) (على الكمبيوتر بس) | منه انعمل lahgtna | الكود Apache 2.0، والنموذج **CC-BY-NC** |
| [XFeat](https://github.com/verlab/accelerated_features) (الشبكة مكتوبة من جديد بـ `native/wallvision/eye.h`، وأوزانها جوّا `assets/walls/fountain.views`) | بيتعرّف عالنافورة والرسمات بأي ضو | Apache 2.0، النص بـ `native/wallvision/XFEAT_LICENSE` |
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | محرّك الصوت | Apache 2.0 |
| [llamadart](https://pub.dev/packages/llamadart) و [llama.cpp](https://github.com/ggml-org/llama.cpp) | محرّك النموذج | MIT |
| [Jais 3 0.9B](https://huggingface.co/IFM/Jais-3-0.9B-GGUF) (بينزل من التطبيق) | عقل الحيطان | Apache 2.0 |
| [Nabra-82M](https://huggingface.co/oddadmix/Nabra-82M-v0.1) (بينزل بـ `tools/get_voices.dart`) | صوت احتياطي | Apache 2.0 |
| [Depth Anything V2 small](https://huggingface.co/onnx-community/depth-anything-v2-small) (على الكمبيوتر بس، مش جوّا التطبيق) | بيقدّر عمق الرسمة بـ `tools/prepare_wall.py` | Apache 2.0 |
| kareem من [Piper](https://github.com/rhasspy/piper) (بينزل بـ `tools/get_voices.dart`) | صوت احتياطي | **مش واضحة** |

**عن أصوات الحيطان:** CC-BY-NC يعني مسموح للتجربة والعرض بلا ربح، مع ذكر المصدر. لدعاية أو تطبيق بيجيب مصاري، لازم إذن صاحب النموذج، أو تسجيل ناس حقيقيين (`assets/voice/real/`).

**عن صوت kareem:** بطاقته بتقول "الرخصة: شوف الرابط"، والرابط (بيانات التدريب) محذوف. وهو متدرّب فوق صوت إنجليزي اسمه lessac إله رخصته الخاصة. للتجربة والتصوير الداخلي تمام، بس قبل نشر التطبيق أو استخدامه بدعاية، خدوا موافقة أو بدّلوه بـ `nabra` أو بتسجيل حقيقي.

## libtashkeel

```
MIT License

Copyright (c) 2023 Musharraf

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

```
