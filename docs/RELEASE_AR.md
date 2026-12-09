# إصدار التطبيق خطوة بخطوة (من الهاتف)

## أولاً: إنشاء مفتاح التوقيع (مرة واحدة فقط)
1. في GitHub افتح المستودع ثم تبويب **Actions**.
2. اختر **make-keystore** ثم **Run workflow** ثم **Run workflow** مرة أخرى.
3. انتظر العلامة الخضراء، ثم افتح التشغيل ونزّل الملف **atlas-signing-key** من قسم Artifacts. (ينتهي بعد يوم واحد.)
4. فك الضغط. ستجد `atlas-release.jks` و`secrets.txt`.
5. **احتفظ بنسخة من `atlas-release.jks` و`secrets.txt` في مكان آمن خارج الجهاز** (مدير كلمات مرور أو تخزين مشفّر). فقدانهما يعني أنك لن تستطيع تحديث التطبيق نفسه أبداً.

## ثانياً: إضافة الأسرار
في المستودع: **Settings ← Secrets and variables ← Actions ← New repository secret**. أضف أربعة أسرار بالأسماء والقيم من `secrets.txt` تماماً:
1. `ANDROID_KEYSTORE_BASE64`
2. `ANDROID_KEYSTORE_PASSWORD`
3. `ANDROID_KEY_ALIAS`
4. `ANDROID_KEY_PASSWORD`

ثم احذف الـ artifact من صفحة التشغيل.

## ثالثاً: تشغيل الإصدار
1. تبويب **Actions** ← **release** ← **Run workflow**.
2. بعد النجاح نزّل: ملف APK للتثبيت المباشر، وملف AAB لمتجر Google Play، وملف zip لويندوز.
3. كل إصدار جديد يرفع رقم `versionCode` تلقائياً، ويجب أن يُوقَّع بالمفتاح نفسه دائماً.

## ملاحظات
- لا تشارك `secrets.txt` ولا ملف `.jks` مع أحد.
- أول تثبيت لنسخة موقّعة فوق نسخة Debug يحتاج حذف القديمة أولاً (التوقيع مختلف).
