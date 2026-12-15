# Cartoon Hub

ကာတွန်း character ၂ ခု (ကိုညို + Astro) နဲ့ Entertainment content ကို Cloudflare Workers AI နဲ့ ထုတ်ပြီး၊ GitHub Actions cron နဲ့ ၈ / ၁၀ / ၁၂ နာရီမှာ push notification ပို့ပေးမယ့် Godot Android app။

## ဘယ်လို အလုပ်လုပ်လဲ

```
GitHub Actions cron (ကြိုတင် ၁ နာရီ)
   -> generator/generate.py  -> Cloudflare Workers AI (ပုံ + စာသား idea)
   -> content/ ထဲ commit (ပုံ၊ mp4/ogv၊ manifest.json)
Godot app (Android native plugin - Taw Daw Daily နည်းအတိုင်း)
   -> AlarmManager exact alarm ၈:၀၀ / ၁၀:၀၀ / ၁၂:၀၀ MMT (App ပိတ်ထားလည်း၊ ဖုန်းပြန်ဖွင့်ရင် ပြန်ချိန်)
   -> alarm ထွက်ရင် manifest.json ကိုမေး -> ဒီနေ့ content ပါရင် ပုံနဲ့အတူ Notification ပြ
      (မပါသေးရင် ၃၀ စက္ကန့်ခြား ၂၀ မိနစ်အထိ ပြန်မေး)
```

| အချိန် (MMT) | Slot | ထွက်လာမယ့်အရာ |
|---|---|---|
| 08:00 | joke | တစ်မျက်နှာဟာသ ပုံ |
| 10:00 | english | English စာသင် တစ်ကွက်ကာတွန်း (စာကြောင်း + မြန်မာအဓိပ္ပာယ်) |
| 12:00 | animation | ပုံ ၄ ပုံ -> mp4 (Facebook အတွက်) + ogv (app ထဲ ကြည့်ဖို့) |

## Setup (တစ်ခါပဲ လုပ်ရမယ်)

1. ဒီ folder တစ်ခုလုံးကို **public** GitHub repo အသစ်ထဲ push လုပ်ပါ (app က raw URL ကနေ ဖတ်လို့ public ဖြစ်ရပါမယ်)။
2. Cloudflare: Workers AI API token (Workers AI: Read/Edit) နဲ့ Account ID ယူပါ။
3. Repo **Settings -> Secrets and variables -> Actions** ထဲမှာ secret ၂ ခု ထည့်ပါ:
   - `CF_ACCOUNT_ID`
   - `CF_API_TOKEN`
4. Actions tab -> **content** workflow -> Run workflow -> slot ရွေး၊ `dry_run` ကို true ထားပြီး အရင်စမ်းပါ။ အဆင်ပြေရင် dry_run မပါဘဲ တကယ်ထုတ်ပါ။
5. `build-apk` workflow ကို run ပြီး APK ကို **Releases (apk-latest)** ကနေ download လုပ်ပါ။ Notification plugin ပါဖို့ ဒီ workflow (Gradle build) နဲ့ပဲ build လုပ်ရပါမယ်။
6. App ထဲ **Settings** မှာ Manifest URL ကို ဒီလို ထည့်ပါ:
   `https://raw.githubusercontent.com/<user>/<repo>/main/content/manifest.json`
   နောက် Facebook page URL ထည့်ပြီး Save။ ပြီးရင် **Schedule** tab မှာ Notifications ON ကို နှိပ်ပြီး ခွင့်ပြုချက်ပေးပါ။ **Status / test** နဲ့ စစ်ကြည့်နိုင်ပါတယ်။

## ကိုယ်တိုင် ပြင်လို့ရတာ

- `config/characters.json` : character ဖော်ပြချက်၊ style၊ slot အချိန်/hashtag
- `config/ideas.json` : AI မရရင် သုံးမယ့် idea အသင့်စာရင်း (ထပ်ထည့်နိုင်)
- `config/trends.json` : နာမည်ကြီး trend/အမူအကျင့်တွေ ကိုယ်တိုင်ထည့် (ဟာသ idea အတွက်)
- cron အချိန်ပြောင်းရင် `.github/workflows/content.yml` (UTC ဖြစ်ပါတယ်၊ MMT = UTC+6:30)

## သိထားရမယ့် ကန့်သတ်ချက်

- AI ပုံထုတ်တာက character ကို **အတိအကျ တူအောင် အာမခံမပေးနိုင်ပါ**။ prompt ထဲ ဖော်ပြချက်ကို ပြင်ပြီး စမ်းရမယ်။
- AI ပုံထဲက မြန်မာစာ မမှန်လို့ ပုံမှာ စာမထည့်ပါ။ စာသားကို app ထဲက caption နဲ့ ပြပါတယ်။
- GitHub cron က မိနစ်ဆယ်ချီ နောက်ကျနိုင်လို့ ၁ နာရီ ကြိုပြီး ထုတ်ပါတယ်။ Notification ကိုတော့ app ထဲက alarm က အချိန်အတိအကျ ပြပါတယ်။
- Facebook auto-post မပါပါ။ app ထဲက **Copy caption** + **Open file** + **Open Facebook** ကို သုံးပါ။
- Godot app နဲ့ `build-apk.yml` ကို ဒီ workspace မှာ run မစမ်းနိုင်ခဲ့ပါ (Godot မရှိ)။ Python generator + ffmpeg ကိုတော့ dry-run နဲ့ စမ်းပြီးပါပြီ။
- Notification က ဖုန်းထဲက alarm ပေါ်မူတည်လို့ Oppo/Realme လို ဖုန်းအချို့မှာ app ပိတ်ထားရင် မမှန်နိုင်ပါ။ အဲဒီလိုဆိုရင် Battery ကို Unrestricted ထားပြီး Alarms & reminders ခွင့်ပြုပါ။ ဆက်မရရင် ပြောပါ။
- Notification plugin Java code ကို ဒီမှာ compile/run မစမ်းနိုင်ခဲ့ပါ (Android SDK မရှိ)။ Taw Daw Daily ရဲ့ အလုပ်လုပ်တဲ့ code ကို အခြေခံ ပြောင်းထားတာပါ။ ပထမ build မှာ error တက်ရင် log ပို့ပေးပါ။
