# HANDOFF: xlite_gro r10.2 (فرع `xlite-gro-r10`)

اقرأ هذا الملف أول. المهمة الأصلية: بناء وفحص xlite_gro r10.1 (حزمة v2) على GitHub Actions/QEMU فقط.
آخر تحديث: 2026-12-22 حوالي 23:25 UTC. قسم "الحالة الحالية" يتحدّث مع النتائج.

## الحالة الحالية

- **الفحوص خلصت. الحكم: r10.2 مو جاهز للراوتر.** التقرير الكامل: `g5/G5-REPORT-r10.md` (هو الأحدث، وإذا اختلف وية الجداول تحت فهو الصح).
- **G0:** نجح، [51199075440](https://github.com/espesp549-coder/openwrt/actions/runs/51199075440)، بنفس الـ sha256.
- **الفحص الكامل الأخير:** [51203943541](https://github.com/espesp549-coder/openwrt/actions/runs/51203943541). 21 من 29 مجموعة نجحت، وفشلت A وMZ وMY وMA..ME.
- **المشكلة المفتوحة:** النظام يعلّق ببداية 50 تحميل بالتوازي والموديول شغّال على `mg=0`: r10.2 مرتين من 6، وr8 مرة من 4. ما طلع بـ `mg=1` (0 من 8) ولا والموديول مطفي (0 من 4). عينات المراقب ما بيها `xlite_gro`، والسبب مو معروف.
- **الموديول:** آخر تغيير بالسورس commit `338e6ae`.

| الشي | القيمة |
|---|---|
| `xlite_gro.ko` للجهاز (sha256) | `a68ac321e31a3f31c034cab1f5b3714d0d458cf7a238f2884408d763b8da4e85` |
| `xlite_gro/xlite_gro.c` | `3e35543ce8152ad34821891aae258b7bd6325852bb7a037ea3825ecddcade376` |
| `xlite_gro/xlite_gro_fp.h` (نفس مال الحزمة) | `7a14d8f54e05a03bef218e6b816e0b14ab382f5e6bcc0109ecc78188cbbf4c39` |
| موديول اختبار QEMU r10.2 | `68804ca7160ed8ce0d108ca759a41873b13ebcd7001bdf26bb6ea300c364d495` |
| موديول اختبار QEMU r8 (للمقارنة) | `27f73e314bb2a1c0ba07b419de6faf8a98be0c21a729698932bda445911599d9` |

## الباقي (بس إذا المستخدم طلب)

1. سبب التعليق: مقارنة أكثر بين الموديول مطفي وشغّال ببداية الـ 50 تحميل، ونفس الشي بنواة بدون `SLUB_DEBUG_ON`.
2. الـ trip مال `max_poll_us` يطفي الموديول وقت الـ 50 تحميل بـ QEMU، بـ r8 هم.
3. دورات الإصلاح: 7 من 8 مستعملة.

## قواعد ما تنكسر

- ممنوع أي اتصال براوتر حقيقي. كل شي بـ CI/QEMU.
- ممنوع `rmmod -f` و`module_exit` والتحميل بالقوة.
- ما ينضعف أي أمان: جدول العناوين R13 وفحص uname، رفض `enabled=1` وقت insmod، الـ lease، والـ trips.
- ما ينرخى أي اختبار إلا إذا ثبت إنه غلط، ويتسجل السبب.
- أي sha256 ما يطابق وبيه بايتات حقيقية: وقف وافحص.
- ما ينقال "يشتغل" إلا إذا انشاف بتشغيل. وكل خروج عن المطلوب ينكتب.
- ما ينلمس الفرع `main` ولا الـ releases ولا workflows مال XLite/Zaboor. ماكو PR إلا إذا طلبه.
- الجواب للمستخدم بالعراقي ومختصر.

## نتائج الفحوص

**G4 (بناء الجهاز بـ gcc 4.9.2): PASS.** صفر تحذيرات بـ `xlite_gro.c`، البناء مرتين يطلع نفس الـ sha، `rmnet layout: same`، vermagic `3.18.31 preempt mod_unload ARMv7 p2v8`.
**G0 الكامل: ما اشتغل بعد على هذا السورس.**
**harness (ASan/UBSan): PASS** بكل تشغيل.

### مجموعات r8 القديمة (`mg=0`)، تشغيل [51158549087](https://github.com/espesp549-coder/openwrt/actions/runs/51158549087)

| المجموعة | النتيجة |
|---|---|
| B, C, D, E, X10a, X13, T4C, R7 | PASS |
| A | FAIL مرتين (هنا وبـ 51188319564): اختبار 3 أبطأ 24% ثم 4%، واختبار 4 الموديول انطفى بالـ lease قبل الترافك (`rx_diverted+=0`)، والـ sha 50/50 بالمرتين |
| R8 | FAIL مرتين. الأولى: ratio بـ hold 0 نزل 1.56→1.30، وبـ hold 200 صعد 1.75→4.06. الثانية: 1.30→8.97 و1.72→5.99، وفشلت بس بسطر `RT throttling`. الـ sha 50/50 وInCsumErrors +0 بالمرتين |

### مجموعات r10 (توبولوجيا fake_rmnet)

| الاختبار | النتيجة والأرقام | التشغيل |
|---|---|---|
| Q (كل الأوضاع، ملفات صغيرة) | PASS. A 60، B 102، C 77، D 88، E 88 Mbit/s | 51188319564 |
| XTRIP (trip وlease أثناء run معلّق) | PASS، الملفات مطابقة | 51158549087 و51188319564 |
| XGEN (dup ACK ببداية التحميل، `xg_af_gen`) | PASS. RTO بالسيرفر 0 مقابل 0 (51154261267)، وaf_dropped زاد | نفسهن |
| XNOSG (تحويل لجهاز بدون SG، A–E) | PASS. A 43، B 59، C 43، D 42، E 41 Mbit/s | 51158549087 |
| XHOLD (hold_us 0/2000/4500) | PASS. A 57/65/70، B 74/88/83، E 53/85/72 Mbit/s | 51158549087 |
| XTOG (200 تبديل أثناء التحميل) | PASS، الملفات مطابقة | 51158549087 |
| MEM (10 دقايق حمل) | PASS. 121 جولة، sha غلط 0، free pages 115563→115071، والـ slab ضمن 5% | 51158549087 |
| XLAN (فقد وتكرار وSACK بالـ LAN) | PASS | 51188319564 |
| XBR (إطفاء bridge0، رفع وتنزيل سوا) | PASS | 51188319564 |
| FCK (trailer شغال/مطفي/غير صالح، وية فقد وإعادة ترتيب) | PASS | 51188319564 |
| FCOR (بيانات خربانة) | PASS. mg_badsum 349 و353، و357 رفضها rmnet، والملفات مطابقة | 51188319564 |
| FUNP (فصل وإرجاع rmnet_ipa0/rmnet_data0) | PASS | 51188319564 |
| FALLOC (جان اسمه FFAIL، فشل حجز الذاكرة) | الاختبار PASS والـ job فاشل بس بسبب الاسم؛ ينعاد | 51188319564 |
| MB وMD | PASS بكل الأجزاء بـ 51158549087 | |
| MA..ME | FAIL بـ 51188319564: 1 GB و50/50 و16/16 و LAN forward مطابقات، بس الـ splice علّق (خطأ proxy)، وأجزاء مشت والموديول مطفي | |

### الربح (QEMU، مؤشر فقط ومو قياس جهاز)

تحميل 1 GB بنفس السيرفر، `mg=0` مقابل `mg=1`:

| التشغيل | A | B |
|---|---|---|
| 51158549087 (نفس الـ boot) | 41 Mbit/s، 10.5 segs/skb، 202 ms/MB | 71 Mbit/s، 31.4، 117 ms/MB |
| 51188319564 (jobs منفصلة) | 41 Mbit/s، 10.3، 203 ms/MB | 95 Mbit/s، 21.0، 87 ms/MB |

C–E تستخدم سيرفر يكتب 3–12 KB، فما تنقارن مباشرة بـ A. النتائج بيناتهن متقلبة.

## الأخطاء وحلولها

| الخطأ | وين | الحل | commit |
|---|---|---|---|
| **`ackf` 1→0 يعلّق النظام:** `nf_unregister_hook` تحت rtnl، وهو بـ 3.18.31 ياخذ rtnl مرة ثانية بـ `nf_queue_nf_hook_drop` | **الموديول** | ينلغى الـ hook بدون rtnl، وبعدها ينمسح الباقي تحت rtnl. الـ harness صار يمسكه | `338e6ae` |
| headers مال الـ harness ما انرفعت (local ignore) | repo | `git add -f` | `841f60d` |
| QEMU ما يقلع: ناقص `ipxe-qemu` | workflow | انضاف | `f4fa1d8` |
| panic من `ip link ... type bridge stp_state` (خطأ معروف بنواة 3.18) | اختبار | sysfs | `4d111a9` |
| `wait` بدون PID ينتظر lease keeper للأبد | اختبار | انتظار PID محدد | `0feb9e1` |
| ACKs توصل CHECKSUM_PARTIAL فـ ackf ما يمسكها | اختبار | `tx off` بـ veth-lan | `620d6df` |
| fake_rmnet يخرب بفر المرسل المشترك، ويحرر skb بمقاطعة (668 WARNING) | اختبار | نسخة خاصة، و`skb_orphan` | `c3035f7` |
| فحص dmesg ينجح إذا علامته انمسحت من الـ log | اختبار | يفشل، و`log_buf_len=8M` | `c3035f7` |
| splice proxy يعلق من يمتلي الـ pipe (قاريه نفس الـ thread) | اختبار | `SPLICE_F_NONBLOCK` | `36d9c5f` |
| 50 curl يخنقون المعالج أكثر من 15 ثانية والـ lease ينتهي قبل الترافك | اختبار | `par.py` عملية وحدة، والجزء يفشل إذا الموديول مطفي | `36d9c5f` |

## أسئلة مفتوحة

- **47/50 مرة وحدة** بـ mode A (`mg=0`) بـ 51158549087. ما انسجل حجم الملفات وقتها، فما معروف إذا انقطاع لو بايتات غلط. ما تكررت: 50/50 بسبع تشغيلات بعدها. هسه ينسجل الحجم، وكل وضع يعيدها 3 مرات.
- **stall/RT throttling:** يطلع والموديول مطفي (MZ وMY) بتوبولوجيا fake_rmnet. بتوبولوجيا veth القديمة (A وR8) الحكم ينتظر مقارنة r8.
- **الاختبار 3:** متقلب، وقياسين والموديول مطفي يختلفون لحد 50%. r8 هم فشل بيه بـ 2.4%.

## القرارات وأسبابها

- **سطر الـ dmesg يبقى FAIL بالـ CI** حتى لو طلع بالمقارنة. ينشرح بالتقرير، وما ينقلب PASS تلقائياً.
- **`[full]` ينتظر البناء بس، مو smoke:** لأن ضجيج الاختبار 3 جان يمنع كل المجموعات.
- **كل اختبار r10 بـ job وحده:** 80 دقيقة صارت 27، بنفس الحجوم والشروط. مجموعة A ما انقسمت حتى تنقارن بـ r8.
- **MZ وMY وr8 baseline:** إضافة خارج الطلب، حتى ينفصل ضغط QEMU عن الموديول. r8 ينبني لـ QEMU فقط.
- **التحميل اللي ما يوصله بايت 5 دقايق ينحسب فشل:** أشد من قبل، مو أرخى.
- **خروج عن المطلوب:** انعادت smoke مرة وحدة بـ 51158549087 لأنها فشلت بالاختبار 3 بـ 1.2%.
- **G0 يطبع الـ `.ko` كنص بالـ log:** لأن هاي الجلسات ما تكدر تنزّل artifacts.

## الأوامر بالضبط

```sh
cd /home/user/openwrt && git checkout xlite-gro-r10

# الـ fast loop يبدي وحده عند push يغيّر xlite_gro/ g5/ ci/ harness/ أو الـ workflow مالته
#   push عادي            harness + G4 + smoke + R10Q
#   [full] بالرسالة       كل المجموعات
#   [groups:A34x1,R10MB]  مجموعات محددة (r8<group> = موديول r8، وxN = تكرار)
# انتبه: أي push من هذا النوع يلغي التشغيل الجاري. HANDOFF.md وworkflow مال G0 ما يشغّلونه.

# G0 (مرة وحدة، على السورس النهائي)
gh workflow run xlite-gro-g0.yml -R espesp549-coder/openwrt --ref xlite-gro-r10

# حالة تشغيل، وlog مال job
gh run view RUN -R espesp549-coder/openwrt --json jobs -q '.jobs[]|"\(.databaseId) \(.name) \(.conclusion)"'
gh api repos/espesp549-coder/openwrt/actions/jobs/JOB/logs | tr -d '\r' | cut -c30- > job.log
grep -aE '^TEST |PHASE2\[|parallel #|NOT TESTED' job.log | awk '!s[$0]++' | cut -c1-300

# الـ .ko من log مال G0
sed -n '/^KO-BEGIN$/,/^KO-END$/p' job.log | grep -v '^KO-' | base64 -d | gunzip > xlite_gro.ko; sha256sum xlite_gro.ko

# harness محلي
cd harness && sh b.sh ../xlite_gro/xlite_gro.c h10 && ./h10 1 3000 1 | tail -2
```

البناء الفعلي بالـ CI: `ci/build_modules.sh` (يستدعي `xlite_gro/module.sh` لـ G4، و`g5/scripts/build_xlite.sh` لموديول QEMU).

## وين الأشياء

- `xlite_gro/`: السورس. `xlite_gro/G3-NOTES.md`: ملاحظات كل نسخة.
- `g5/guest/r10lib.sh`: اختبارات r10. `g5/guest/run_p2.sh`: المجموعات. `g5/guest/par.py` و`spliceproxy.py` و`chunksrv.py`: أدوات الترافك.
- `g5/fake_rmnet/`: بديل rmnet لـ QEMU فقط. `g5/baseline_r8/`: سورس r8 للمقارنة.
- `harness/`: فحص ASan/UBSan. الحزمة الأصلية بالـ commit `0e18ec8` (استخدمه للـ diff: `git diff 0e18ec8 HEAD -- xlite_gro`).
