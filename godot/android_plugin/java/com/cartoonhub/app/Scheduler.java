package com.cartoonhub.app;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

import org.json.JSONArray;
import org.json.JSONObject;

/** နောက်ထွက်မယ့် အချိန်အတွက် alarm တစ်ခုချင်း ချိန်တယ်။ ထွက်ပြီးတိုင်း နောက်တစ်ခု ထပ်ချိန်တယ်။ (Taw Daw Daily စနစ်အတိုင်း) */
final class Scheduler {
	static final String PREFS = "cartoonhub_notify";
	static final String KEY_ENABLED = "enabled";
	static final String KEY_MANIFEST = "manifest_url";
	static final String ACTION_TICK = "com.cartoonhub.app.TICK";
	static final String EXTRA_SLOT = "slot";
	static final String EXTRA_ATTEMPT = "attempt";

	// Schedule (entries: id, time "HH:MM", type, days [1=Mon..7=Sun], enabled) ကို app က setSchedule() နဲ့ ပို့တယ်၊ prefs ထဲမှာ JSON အဖြစ် သိမ်းတယ်။
	static final String KEY_SCHEDULE = "schedule_json";
	static final String[] TYPE_NAMES_KEY = { "joke", "english", "animation" };
	static final String[] TYPE_NAMES = { "တစ်မျက်နှာဟာသ", "English စာသင်", "Animation အတို" };
	static final TimeZone MMT = TimeZone.getTimeZone("Asia/Yangon");

	// alarm ထွက်ပြီး ဘယ်နှစ်စက္ကန့်နောက် ပထမဆုံး မေးမလဲ၊ မပေါ်သေးရင် ဘယ်နှစ်စက္ကန့်ခြားပြီး ပြန်မေးမလဲ
	static final int FIRST_DELAY_SEC = 3;
	static final int SAME_TIME_GAP_SEC = 4; // အချိန်တူ entry တွေကို စက္ကန့်ခြားပြီး တစ်ခုချင်း ပြဖို့
	static final int RETRY_DELAY_SEC = 30;
	static final int MAX_ATTEMPTS = 40; // ~၂၀ မိနစ်အထိ ပြန်မေး (GitHub cron နောက်ကျရင်လည်း မိအောင်)

	private Scheduler() {}

	static boolean isEnabled(Context c) {
		return prefs(c).getBoolean(KEY_ENABLED, true);
	}

	static void setEnabled(Context c, boolean on) {
		prefs(c).edit().putBoolean(KEY_ENABLED, on).apply();
	}

	static String manifestUrl(Context c) {
		return prefs(c).getString(KEY_MANIFEST, "");
	}

	static SharedPreferences prefs(Context c) {
		return c.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
	}

	static boolean canExact(Context c) {
		if (Build.VERSION.SDK_INT < 31) {
			return true;
		}
		AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		return am != null && am.canScheduleExactAlarms();
	}

	static String getSchedule(Context c) {
		return prefs(c).getString(KEY_SCHEDULE, "{\"entries\":[]}");
	}

	static void setSchedule(Context c, String json) {
		prefs(c).edit().putString(KEY_SCHEDULE, json).apply();
	}

	static JSONArray entries(Context c) {
		try {
			JSONArray a = new JSONObject(getSchedule(c)).optJSONArray("entries");
			return a != null ? a : new JSONArray();
		} catch (Exception e) {
			return new JSONArray();
		}
	}

	static String labelOf(String type) {
		for (int i = 0; i < TYPE_NAMES_KEY.length; i++) {
			if (TYPE_NAMES_KEY[i].equals(type)) {
				return TYPE_NAMES[i];
			}
		}
		return "Cartoon Hub";
	}

	private static boolean dayOk(JSONObject e, int isoDay) {
		JSONArray days = e.optJSONArray("days");
		if (days == null) {
			return true;
		}
		for (int i = 0; i < days.length(); i++) {
			if (days.optInt(i) == isoDay) {
				return true;
			}
		}
		return false;
	}

	/** schedule ထဲက နောက်ဆုံးရောက်မယ့် entry (နေ့ + အချိန်) ကို ရှာပြီး alarm တစ်ခုချိန်တယ်။ */
	static void scheduleNext(Context c, int ignored) {
		if (!isEnabled(c)) {
			return;
		}
		JSONArray es = entries(c);
		long now = System.currentTimeMillis();
		long bestT = Long.MAX_VALUE;
		String bestId = null;
		String bestType = "";
		String bestTime = "";
		for (int day = 0; day < 8; day++) {
			for (int i = 0; i < es.length(); i++) {
				JSONObject e = es.optJSONObject(i);
				if (e == null || !e.optBoolean("enabled", true)) {
					continue;
				}
				String[] hm = e.optString("time", "").split(":");
				if (hm.length < 2) {
					continue;
				}
				int h;
				int m;
				try {
					h = Integer.parseInt(hm[0].trim());
					m = Integer.parseInt(hm[1].trim());
				} catch (NumberFormatException ex) {
					continue;
				}
				Calendar d = Calendar.getInstance(MMT);
				d.setTimeInMillis(now);
				d.add(Calendar.DAY_OF_MONTH, day);
				int dow = d.get(Calendar.DAY_OF_WEEK); // SUNDAY=1
				int iso = dow == Calendar.SUNDAY ? 7 : dow - 1;
				if (!dayOk(e, iso)) {
					continue;
				}
				d.set(Calendar.HOUR_OF_DAY, h);
				d.set(Calendar.MINUTE, m);
				d.set(Calendar.SECOND, FIRST_DELAY_SEC + (i % 12) * SAME_TIME_GAP_SEC);
				d.set(Calendar.MILLISECOND, 0);
				long t = d.getTimeInMillis();
				if (t > now + 1000 && t < bestT) {
					bestT = t;
					bestId = e.optString("id", "");
					bestType = e.optString("type", "");
					bestTime = e.optString("time", "");
				}
			}
		}
		if (bestId == null) {
			prefs(c).edit().remove("next_ms").apply();
			log(c, "no upcoming entry");
			return;
		}
		setAlarm(c, bestT, bestId, bestTime + " " + bestType, 0);
	}

	/** content မပေါ်သေးရင် ခဏနေ ပြန်မေးဖို့ */
	static void scheduleRetry(Context c, String entryId, int attempt) {
		setAlarm(c, System.currentTimeMillis() + RETRY_DELAY_SEC * 1000L, entryId, "", attempt);
	}

	static void cancel(Context c) {
		AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		if (am != null) {
			am.cancel(pending(c, "", 0));
		}
	}

	/** နောက်ဆုံး log ၁၂ ကြောင်းကို သိမ်းတယ် (Notification status ထဲမှာ ပြမယ်) */
	static void log(Context c, String msg) {
		SharedPreferences p = prefs(c);
		String old = p.getString("log", "");
		String[] parts = old.isEmpty() ? new String[0] : old.split("\n");
		StringBuilder sb = new StringBuilder();
		for (int i = Math.max(0, parts.length - 11); i < parts.length; i++) {
			sb.append(parts[i]).append('\n');
		}
		sb.append(new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(new Date())).append(' ').append(msg);
		p.edit().putString("log", sb.toString()).apply();
	}

	static String getLog(Context c) {
		return prefs(c).getString("log", "");
	}

	private static void setAlarm(Context c, long triggerAtMs, String entryId, String what, int attempt) {
		AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		if (am == null) {
			return;
		}
		PendingIntent pi = pending(c, entryId, attempt);
		prefs(c).edit().putLong("next_ms", triggerAtMs).putString("next_entry", entryId).putInt("next_try", attempt).apply();
		if (attempt == 0) {
			log(c, "alarm set -> " + new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(new Date(triggerAtMs))
					+ " [" + what + "]" + (canExact(c) ? " (exact)" : " (NOT exact)"));
		}
		try {
			if (canExact(c)) {
				am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi);
			} else {
				// Exact alarm ခွင့်မရှိရင် ဖုန်းက နည်းနည်းနောက်ကျစေနိုင်တဲ့ alarm နဲ့ အစားထိုး
				am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi);
			}
		} catch (SecurityException e) {
			am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi);
		}
	}

	// requestCode တူရင် အရင် alarm ကို အစားထိုးတာမို့ တစ်ချိန်မှာ alarm တစ်ခုပဲ ရှိမယ်
	private static PendingIntent pending(Context c, String entryId, int attempt) {
		Intent i = new Intent(c, SlotReceiver.class);
		i.setAction(ACTION_TICK);
		i.putExtra(EXTRA_SLOT, entryId);
		i.putExtra(EXTRA_ATTEMPT, attempt);
		int flags = PendingIntent.FLAG_UPDATE_CURRENT;
		if (Build.VERSION.SDK_INT >= 23) {
			flags |= PendingIntent.FLAG_IMMUTABLE;
		}
		return PendingIntent.getBroadcast(c, 4243, i, flags);
	}
}
