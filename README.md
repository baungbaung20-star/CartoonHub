# Cartoon Hub

ကာတွန်း character ၂ ခု (ကိုညို + Astro) နဲ့ Entertainment content ကို Cloudflare Workers AI နဲ့ ထုတ်ပြီး၊ **ကိုယ်ကြိုက်တဲ့ အချိန်ဇယား** အတိုင်း ထုတ်/သတိပေးပေးတဲ့ Godot Android app။

## ဘယ်လို အလုပ်လုပ်လဲ

```
App (Schedule tab) ── အချိန်ဇယား ထည့်/ပြင်/ဖျက် ──┬─> ဖုန်းထဲ alarm (Taw Daw Daily နည်းအတိုင်း)
                                                  └─> GitHub: config/schedule.json (token ရှိရင်)
GitHub Actions (၁၅ မိနစ်တစ်ခါ စစ်) ── schedule.json ကိုဖတ် ── အချိန်မတိုင်ခင် ၉၀ မိနစ်အတွင်းဆိုရင် ထုတ်
   -> Cloudflare AI ပုံ -> ပုံပေါ်မှာ main text ရေး -> content/ + manifest.json ကို commit
ဖုန်း alarm ထွက်ချိန် -> manifest.json ကိုမေး -> ဒီ entry ရဲ့ ဒီနေ့ content ပါရင် ပုံနဲ့ Notification
```

## အချိန်ဇယား (Schedule tab)
- entry တစ်ခုချင်းမှာ: **အချိန်** (မြန်မာစံတော်ချိန်)၊ **Content အမျိုးအစား** (ဟာသ / English / Animation / Random)၊ **ရက်များ**၊ **ပုံပေါ်စာလုံးအရွယ် (သေး/Auto/ကြီး)**၊ **စာနေရာ (အပေါ်/အလယ်/အောက်)**၊ ဖွင့်/ပိတ်။
- ဖုန်း alarm ကို ချက်ချင်း ပြောင်းတယ်။ GitHub ကိုပါ ပို့ဖို့ **Settings → GitHub token** ထည့်ရမယ်။ token မရှိရင် ဖုန်းထဲက Notification ပဲ ပြောင်းပြီး cloud က ပုံမထုတ်ဘဲ ကျန်မယ်။
- Token: GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained** → ဒီ repo တစ်ခုတည်းကို ရွေး → Permissions → **Contents: Read and write**။
- App ဖွင့်တိုင်း GitHub ထဲက ဇယားကို ပြန်ယူတယ် (ဖုန်းမှာ မပို့ရသေးတာ မရှိရင်)။

## ပုံပေါ်က စာ (main text) နဲ့ post စာသား
- **ပုံပေါ်စာ** = ပုံထဲမှာ တိုက်ရိုက်ရေးတာ (ဟာသ = စကားချီ၊ English = စာကြောင်း + မြန်မာအဓိပ္ပာယ်၊ Animation = ခေါင်းစဉ်တို)။ Pillow နဲ့ ရေးတာ၊ AI က ပုံထဲစာမရေးပါ (မြန်မာစာ မမှန်လို့)။
- **Post စာသား (caption)** = Facebook မှာ တင်မယ့် ထောက်ပံ့စာ + hashtag။ App ရဲ့ **Copy caption** နဲ့ ကူးလို့ရတယ်။ ပုံပေါ်စာနဲ့ သီးသန့်။
- မြန်မာစာ ပုံထဲမှာ မှန်ဖို့ GitHub runner မှာ `fonts-noto-core` install လုပ်တယ် (workflow ထဲပါပြီးသား)။

## Setup (တစ်ခါပဲ)
1. Repo **Public** (app က raw URL ကနေ ဖတ်လို့)။ Settings → Actions → General → Workflow permissions = **Read and write**။
2. Secrets: `CF_ACCOUNT_ID`၊ `CF_API_TOKEN` (Cloudflare Workers AI)။
3. `build-apk` workflow က APK ကို Releases (`apk-latest`) မှာတင်တယ်။
4. App → Settings: **Manifest URL** = `https://raw.githubusercontent.com/<user>/<repo>/main/content/manifest.json`၊ Facebook page URL၊ (လိုရင်) GitHub token → Save။
5. Schedule tab → **Notifications ON**၊ **Status / test** နဲ့ စစ်။

## စမ်းနည်း
Actions → **content** → Run workflow:
- `mode=manual` + `slot` + `dry_run` ✅ = နမူနာပုံ ချက်ချင်းထုတ် (Cloudflare မခေါ်)။
- `mode=due` = schedule.json အတိုင်း အခုထုတ်ရမယ့်ဟာ ထုတ်။

## ကန့်သတ်ချက်
- AI ပုံ character အတိအကျ မတူနိုင်ဘူး၊ `config/characters.json` prompt ကို ပြင်ရမယ်။
- AI ရေးတဲ့ မြန်မာစာ (ခေါင်းစဉ်/ပုံပေါ်စာ) အရည်အသွေး မညီနိုင်ဘူး၊ `config/ideas.json` ထဲက ကိုယ်ရေးထားတာကို စာရင်းထပ်ထည့်နိုင်တယ်။
- GitHub cron က နောက်ကျတတ်လို့ ၉၀ မိနစ်ကြိုထုတ်ပြီး ဖုန်း alarm က အချိန်အတိအကျ ပြတယ်။ ဇယားအချိန်ကို အခု-မိနစ် ၉၀ အတွင်း ပြင်ရင် content မထုတ်ရသေးတာ ဖြစ်နိုင်တယ်။
- Notification က ဖုန်းထဲ alarm ပေါ်မူတည်လို့ Oppo/Realme ဖုန်းမှာ app ပိတ်ထားရင် မမှန်နိုင်ဘူး (Battery Unrestricted + Alarms & reminders ခွင့်ပြု)။
- Facebook auto-post မပါ။ App ထဲက Copy caption + Open file + Open Facebook သုံးပါ။
- GitHub token ကို ဖုန်းထဲ plain text နဲ့ သိမ်းတယ်၊ ဒီ repo တစ်ခုတည်း Contents ခွင့်ပြုချက်ပဲ ပေးပါ။
