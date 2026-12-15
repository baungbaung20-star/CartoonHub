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

/** နောက်ထွက်မယ့် အချိန်အတွက် alarm တစ်ခုချင်း ချိန်တယ်။ ထွက်ပြီးတိုင်း နောက်တစ်ခု ထပ်ချိန်တယ်။ (Taw Daw Daily စနစ်အတိုင်း) */
final class Scheduler {
	static final String PREFS = "cartoonhub_notify";
	static final String KEY_ENABLED = "enabled";
	static final String KEY_MANIFEST = "manifest_url";
	static final String ACTION_TICK = "com.cartoonhub.app.TICK";
	static final String EXTRA_SLOT = "slot";
	static final String EXTRA_ATTEMPT = "attempt";

	// မြန်မာအချိန် 08:00, 10:00, 12:00 (မိနစ်နဲ့) - နေ့တိုင်း
	static final int[] SLOT_MINUTES = { 480, 600, 720 };
	static final String[] SLOT_KEYS = { "joke", "english", "animation" };
	static final String[] SLOT_LABELS = { "8:00 AM", "10:00 AM", "12:00 PM" };
	static final String[] SLOT_NAMES = { "တစ်မျက်နှာဟာသ", "English စာသင်", "Animation အတို" };
	static final TimeZone MMT = TimeZone.getTimeZone("Asia/Yangon");

	// alarm ထွက်ပြီး ဘယ်နှစ်စက္ကန့်နောက် ပထမဆုံး မေးမလဲ၊ မပေါ်သေးရင် ဘယ်နှစ်စက္ကန့်ခြားပြီး ပြန်မေးမလဲ
	static final int FIRST_DELAY_SEC = 3;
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

	/** နောက်ထွက်မယ့် slot ကို ရှာပြီး alarm ချိန်တယ်။ */
	static void scheduleNext(Context c, int ignored) {
		if (!isEnabled(c)) {
			return;
		}
		long now = System.currentTimeMillis();
		for (int day = 0; day < 3; day++) {
			for (int i = 0; i < SLOT_MINUTES.length; i++) {
				Calendar d = Calendar.getInstance(MMT);
				d.setTimeInMillis(now);
				d.add(Calendar.DAY_OF_MONTH, day);
				d.set(Calendar.HOUR_OF_DAY, SLOT_MINUTES[i] / 60);
				d.set(Calendar.MINUTE, SLOT_MINUTES[i] % 60);
				d.set(Calendar.SECOND, FIRST_DELAY_SEC);
				d.set(Calendar.MILLISECOND, 0);
				if (d.getTimeInMillis() > now + 1000) {
					setAlarm(c, d.getTimeInMillis(), i, 0);
					return;
				}
			}
		}
	}

	/** content မပေါ်သေးရင် ခဏနေ ပြန်မေးဖို့ */
	static void scheduleRetry(Context c, int slot, int attempt) {
		setAlarm(c, System.currentTimeMillis() + RETRY_DELAY_SEC * 1000L, slot, attempt);
	}

	static void cancel(Context c) {
		AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		if (am != null) {
			am.cancel(pending(c, 0, 0));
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

	private static void setAlarm(Context c, long triggerAtMs, int slot, int attempt) {
		AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		if (am == null) {
			return;
		}
		PendingIntent pi = pending(c, slot, attempt);
		prefs(c).edit().putLong("next_ms", triggerAtMs).putInt("next_slot", slot).putInt("next_try", attempt).apply();
		if (attempt == 0) {
			log(c, "alarm set -> " + new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(new Date(triggerAtMs))
					+ " slot " + SLOT_LABELS[slot] + (canExact(c) ? " (exact)" : " (NOT exact)"));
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
	private static PendingIntent pending(Context c, int slot, int attempt) {
		Intent i = new Intent(c, SlotReceiver.class);
		i.setAction(ACTION_TICK);
		i.putExtra(EXTRA_SLOT, slot);
		i.putExtra(EXTRA_ATTEMPT, attempt);
		int flags = PendingIntent.FLAG_UPDATE_CURRENT;
		if (Build.VERSION.SDK_INT >= 23) {
			flags |= PendingIntent.FLAG_IMMUTABLE;
		}
		return PendingIntent.getBroadcast(c, 4243, i, flags);
	}
}
