# تطبيق حضور فريق المتطوعين
Next.js + Supabase + Vercel

1. **Supabase:** أنشئ مشروع ← SQL Editor ← شغّل `supabase/schema.sql` كله.
   Authentication ← Providers ← Email ← اطفئ **Confirm email**.
   Project Settings ← API ← انسخ `URL` و `anon / publishable key`.
2. **محليًا:** انسخ `.env.example` إلى `.env.local` وحط القيم، وبعدين `npm install` و `npm run dev`.
3. **أول High Board:** الحساب `mohamed.ramadan50060@gmail.com` (الرقم القومي `30105010201693`) مضاف مسبقًا في `roster` ويتم اعتماده تلقائيًا كـ `high_board` بمجرد التسجيل من التطبيق.
4. **طلبات الانضمام الجديدة:** لو شخص سجل لأول مرة ورقمه القومي مش موجود في `roster`، يقدر يملأ بياناته ويتبعت طلب للـ High Board في تبويب **الإدارة** للموافقة وإضافته لقاعدة البيانات أو رفضه.
5. **الداشبورد والتقارير:** تبويب **الداشبورد** يعرض إحصائيات الفريق بالكامل للـ High Board، ويعرض بيانات اللجنة فقط للـ Head.
6. **استيراد الأعضاء:** من تبويب الإدارة ارفع شيت الإكسيل (الاسم، الفرقة، الكلية، الرقم القومي، رقم الواتساب، اللجنة).
7. **النشر:** ارفع المجلد على GitHub، واعمل Import في Vercel، وأضف متغيري البيئة (`NEXT_PUBLIC_SUPABASE_URL` و `NEXT_PUBLIC_SUPABASE_ANON_KEY`). الكاميرا محتاجة HTTPS وVercel بيوفره.
