# تطبيق القرآن الكريم

تطبيق أندرويد مكتوب بـ Flutter، فيه:

- **المصحف كامل**: 114 سورة، بحث بالاسم أو الرقم، تكبير وتصغير الخط، وحفظ آخر موضع قراءة
- **الاستماع**: تلاوة آية بآية مع تمييز الآية الجارية، و4 قراء (العفاسي، عبد الباسط، الحصري، المنشاوي)
- **أوقات الصلاة**: حسب موقعك، بحساب وزارة الأوقاف المغربية، مع التاريخ الهجري والصلاة القادمة
- **القبلة**: بوصلة تشير لاتجاه الكعبة
- **السبحة**: عداد مع اهتزاز وأهداف 33 / 100
- **الأذكار**: أذكار الصباح والمساء وبعد الصلاة مع عداد لكل ذكر

النصوص والصوت من [alquran.cloud](https://alquran.cloud)، وأوقات الصلاة من [aladhan.com](https://aladhan.com). يحتاج التطبيق للإنترنت أول مرة تفتح فيها كل سورة، ومن بعد كتبقى محفوظة.

## تحميل التطبيق

كل مرة كيتبدل الكود، GitHub كيبني ملف APK بوحدو:

1. دخل لصفحة المشروع ← **Releases** (على اليمين ولا لتحت)
2. حمّل **quran-app.apk** من آخر نسخة
3. حلّو فالتليفون ووافق على **تثبيت من مصادر غير معروفة**

---

# ZTIPTV

Lecteur IPTV pour Android (téléphone, box et Android TV), dans le dossier `ztiptv/`. L'application ne contient aucune chaîne : l'utilisateur ajoute son propre lien M3U.

- Plusieurs playlists M3U
- Catégories, recherche et favoris
- Lecteur plein écran (live, films, séries), chaîne suivante / précédente
- Compatible télécommande Android TV

Téléchargement : page **Releases**, fichier **ZTIPTV.apk**.

---

# Smart ZTR

Lecteur IPTV style « boîtier » (portail MAG / Stalker) pour Android, dans le dossier `ztstb/`. Fonctionne avec l'adresse MAC + le lien du portail.

- L'application affiche une adresse MAC (00:1A:79:…) à activer sur le portail
- Lien du portail ajouté directement dans l'appli (pas de Device Key)
- TV en direct : catégories, liste des chaînes, aperçu vidéo, programme (EPG), favoris, recherche
- Films et séries (saisons / épisodes), choix de la langue audio et des sous-titres
- Compatible télécommande Android TV

Téléchargement : page **Releases**, fichier **SmartZTR.apk**.

---

# ZT Family — حماية الأولاد

تطبيق أندرويد للمراقبة الأبوية، فالدوسي `ztfamily/`. نفس التطبيق كيتحط فتليفون الوالدين وفتليفون الولد.

- **من تليفون الوالدين**: قطع الأنترنيت دابا، وقت النعاس (مثلا من 22:00 حتى 07:00)، الوقت المسموح فالنهار، وعطيه وقت زايد (+15 / +30 / +60 دقيقة)
- **فتليفون الولد**: ملي يتقطع الأنترنيت، ما يخدم لا يوتيوب لا واتساب لا والو (التيليفون العادي كيبقى خدام)
- **المواقع الإباحية محجوبة ديما** (CleanBrowsing Family) والبحث الآمن فـ Google و YouTube
- **منع حذف التطبيق** بلا الرمز السري ديال الوالدين، وكيوصل تنبيه للوالدين إلا تطفات الحماية

**مرة وحدة فـ Supabase**: SQL Editor ← لصق `backend/family.sql` ← Run.

التحميل: صفحة **Releases**، الملف **ZTFamily.apk**.
