package com.cartoonhub.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Alarm ထွက်တဲ့အခါ manifest.json ကို မေးပြီး ဒီနေ့ ဒီ slot ရဲ့ content ပါမပါ စစ်တယ်။
 * ပါရင် ပုံနဲ့အတူ Notification ပြတယ်၊ မပါသေးရင် ခဏနေ ပြန်မေးတယ် (Scheduler.MAX_ATTEMPTS အထိ)။
 * goAsync() က ~10 စက္ကန့်ပဲ ပေးတာမို့ network timeout ကို တိုတိုထားတယ်။
 */
public class SlotReceiver extends BroadcastReceiver {
	private static final String CHANNEL_ID = "content";

	private String detail = "";

	private static final class Item {
		String title = "";
		String caption = "";
		String image = "";
		String type = "";
	}

	@Override
	public void onReceive(Context context, Intent intent) {
		if (intent == null || !Scheduler.ACTION_TICK.equals(intent.getAction())) {
			return;
		}
		final Context app = context.getApplicationContext();
		final String slot = intent.getStringExtra(Scheduler.EXTRA_SLOT);
		final int attempt = intent.getIntExtra(Scheduler.EXTRA_ATTEMPT, 0);
		Scheduler.log(app, "fired " + slot + " try " + attempt);
		final PendingResult pr = goAsync();
		new Thread(new Runnable() {
			@Override
			public void run() {
				try {
					handle(app, slot, attempt);
				} catch (Throwable t) {
					Scheduler.log(app, "error: " + t);
					retryOrNext(app, slot, attempt);
				} finally {
					pr.finish();
				}
			}
		}).start();
	}

	private void handle(Context app, String slot, int attempt) throws Exception {
		if (!Scheduler.isEnabled(app)) {
			return;
		}
		String today = new SimpleDateFormat("yyyy-MM-dd", Locale.US) {
			{
				setTimeZone(Scheduler.MMT);
			}
		}.format(new Date());

		String manifestUrl = Scheduler.manifestUrl(app);
		if (manifestUrl.isEmpty()) {
			Scheduler.log(app, "manifest url not set (open the app once)");
			Scheduler.scheduleNext(app, 0);
			return;
		}

		Item it = fetch(manifestUrl, slot, today);
		if (it != null) {
			String key = "n_" + today + "_" + slot;
			if (!Scheduler.prefs(app).getBoolean(key, false)) {
				Bitmap pic = null;
				if (!it.image.isEmpty()) {
					pic = loadBitmap(baseUrl(manifestUrl) + "/" + it.image);
				}
				String title = Scheduler.labelOf(it.type) + " - " + it.title;
				show(app, 1000 + Math.abs(slot.hashCode() % 1000), title, it.caption, pic);
				Scheduler.prefs(app).edit().putBoolean(key, true).apply();
				Scheduler.log(app, "notified " + slot + (pic != null ? " +pic" : ""));
			}
			Scheduler.scheduleNext(app, 0);
		} else {
			Scheduler.log(app, "no content yet (" + detail + ")");
			// အချိန်အတိအကျ တက်ဖို့: content မရသေးရင်လည်း ပထမအကြိမ်မှာ စာသားသက်သက် Notification ကို ချက်ချင်းပြ။
			// content ရလာရင် id တူတဲ့ Notification ကို ပုံနဲ့ အစားထိုးမယ်။
			String pkey = "p_" + today + "_" + slot;
			if (!Scheduler.prefs(app).getBoolean(pkey, false)
					&& !Scheduler.prefs(app).getBoolean("n_" + today + "_" + slot, false)) {
				show(app, 1000 + Math.abs(slot.hashCode() % 1000), "Cartoon Hub",
						"အချိန်ရောက်ပြီ - content ထုတ်နေဆဲ၊ ခဏနေရင် ပုံပါလာမယ်", null);
				Scheduler.prefs(app).edit().putBoolean(pkey, true).apply();
				Scheduler.log(app, "placeholder shown " + slot);
			}
			// အချိန်ရောက်တာနဲ့ GitHub ကို content ထုတ်ခိုင်း (cron စောင့်စရာမလို)၊ တစ်ရက် entry တစ်ခုကို တစ်ခါပဲ
			String dkey = "d_" + today + "_" + slot;
			if (!Scheduler.prefs(app).getBoolean(dkey, false)) {
				Scheduler.prefs(app).edit().putBoolean(dkey, true).apply();
				triggerGenerate(app, manifestUrl);
			}
			retryOrNext(app, slot, attempt);
		}
	}

	/** manifest URL (raw.githubusercontent.com/OWNER/REPO/BRANCH/...) ကနေ repo သိပြီး workflow_dispatch ခေါ် */
	private void triggerGenerate(Context app, String manifestUrl) {
		try {
			String token = Scheduler.prefs(app).getString("gh_token", "");
			if (token.isEmpty()) {
				Scheduler.log(app, "no github token - cannot trigger generate");
				return;
			}
			Matcher m = Pattern.compile("raw\\.githubusercontent\\.com/([^/]+)/([^/]+)/([^/]+)/").matcher(manifestUrl);
			if (!m.find()) {
				Scheduler.log(app, "cannot parse repo from manifest url");
				return;
			}
			String api = "https://api.github.com/repos/" + m.group(1) + "/" + m.group(2)
					+ "/actions/workflows/content.yml/dispatches";
			HttpURLConnection c = (HttpURLConnection) new URL(api).openConnection();
			c.setRequestMethod("POST");
			c.setConnectTimeout(8000);
			c.setReadTimeout(8000);
			c.setDoOutput(true);
			c.setRequestProperty("Authorization", "Bearer " + token);
			c.setRequestProperty("Accept", "application/vnd.github+json");
			c.setRequestProperty("Content-Type", "application/json");
			c.setRequestProperty("User-Agent", "cartoon-hub");
			byte[] body = ("{\"ref\":\"" + m.group(3) + "\",\"inputs\":{\"mode\":\"due\"}}").getBytes("UTF-8");
			OutputStream os = c.getOutputStream();
			os.write(body);
			os.close();
			Scheduler.log(app, "trigger generate -> HTTP " + c.getResponseCode());
			c.disconnect();
		} catch (Throwable t) {
			Scheduler.log(app, "trigger generate failed: " + t);
		}
	}

	private void retryOrNext(Context app, String slot, int attempt) {
		if (attempt + 1 < Scheduler.MAX_ATTEMPTS) {
			Scheduler.scheduleRetry(app, slot, attempt + 1);
		} else {
			Scheduler.scheduleNext(app, 0); // လက်လျှော့ပြီး နောက်တစ်ခုကို
		}
	}

	static String baseUrl(String manifestUrl) {
		int i = manifestUrl.lastIndexOf('/');
		return i > 0 ? manifestUrl.substring(0, i) : manifestUrl;
	}

	private static byte[] download(String url, int timeoutMs) throws Exception {
		HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
		conn.setConnectTimeout(timeoutMs);
		conn.setReadTimeout(timeoutMs);
		try {
			if (conn.getResponseCode() != 200) {
				return null;
			}
			InputStream in = conn.getInputStream();
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			byte[] buf = new byte[8192];
			int n;
			while ((n = in.read(buf)) > 0) {
				out.write(buf, 0, n);
			}
			return out.toByteArray();
		} finally {
			conn.disconnect();
		}
	}

	private static Bitmap loadBitmap(String url) {
		try {
			byte[] b = download(url, 4000);
			if (b == null) {
				return null;
			}
			BitmapFactory.Options o = new BitmapFactory.Options();
			o.inSampleSize = 2; // 768 -> 384, notification အတွက် လုံလောက်
			return BitmapFactory.decodeByteArray(b, 0, b.length, o);
		} catch (Throwable t) {
			return null;
		}
	}

	/** ဒီနေ့ရဲ့ ဒီ slot content ပါရင် Item၊ မပါသေးရင် null */
	private Item fetch(String manifestUrl, String slot, String today) throws Exception {
		String sep = manifestUrl.contains("?") ? "&" : "?";
		byte[] raw = download(manifestUrl + sep + "t=" + System.currentTimeMillis(), 4000);
		if (raw == null) {
			detail = "http error";
			return null;
		}
		JSONArray rows = new JSONObject(new String(raw, "UTF-8")).optJSONArray("items");
		if (rows == null) {
			detail = "no items array";
			return null;
		}
		detail = "items=" + rows.length() + " today=" + today;
		for (int i = 0; i < rows.length(); i++) {
			JSONObject row = rows.optJSONObject(i);
			if (row == null) {
				continue;
			}
			// ဒီ schedule entry အတွက် ဒီနေ့ ထုတ်ထားတဲ့ item ကိုပဲ ယူတယ်
			if (!slot.equals(row.optString("schedule_id", ""))) {
				continue;
			}
			if (!today.equals(row.optString("scheduled_date", ""))) {
				continue;
			}
			Item it = new Item();
			it.title = row.optString("title", "");
			it.caption = row.optString("caption", "");
			it.image = row.optString("image", "");
			it.type = row.optString("slot", "");
			return it;
		}
		return null;
	}

	/** Notification တစ်ခု ပြတယ် (စမ်းသပ်တာနဲ့ တကယ်ပြတာ နှစ်ခုလုံး သုံး) */
	static void show(Context ctx, int id, String title, String body, Bitmap pic) {
		NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
		if (nm == null) {
			return;
		}
		if (Build.VERSION.SDK_INT >= 26) {
			NotificationChannel ch = new NotificationChannel(
					CHANNEL_ID, "Cartoon content", NotificationManager.IMPORTANCE_HIGH);
			nm.createNotificationChannel(ch);
		}

		Intent launch = ctx.getPackageManager().getLaunchIntentForPackage(ctx.getPackageName());
		PendingIntent tap = null;
		if (launch != null) {
			int flags = PendingIntent.FLAG_UPDATE_CURRENT;
			if (Build.VERSION.SDK_INT >= 23) {
				flags |= PendingIntent.FLAG_IMMUTABLE;
			}
			tap = PendingIntent.getActivity(ctx, 0, launch, flags);
		}

		Notification.Builder b = Build.VERSION.SDK_INT >= 26
				? new Notification.Builder(ctx, CHANNEL_ID)
				: new Notification.Builder(ctx);
		b.setSmallIcon(android.R.drawable.ic_dialog_info)
				.setContentTitle(title)
				.setContentText(body)
				.setAutoCancel(true)
				.setWhen(System.currentTimeMillis());
		if (pic != null) {
			b.setLargeIcon(pic);
			b.setStyle(new Notification.BigPictureStyle().bigPicture(pic).setSummaryText(body));
		} else {
			b.setStyle(new Notification.BigTextStyle().bigText(body));
		}
		if (tap != null) {
			b.setContentIntent(tap);
		}
		try {
			nm.notify(id, b.build());
		} catch (SecurityException ignored) {
			// POST_NOTIFICATIONS ခွင့်မပြုထားရင် ဘာမှမလုပ်
		}
	}
}
