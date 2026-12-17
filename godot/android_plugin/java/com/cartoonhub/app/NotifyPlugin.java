package com.cartoonhub.app;

import android.Manifest;
import android.app.Activity;
import android.app.NotificationManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * GDScript ကနေ ခေါ်တဲ့ တံခါး။
 *   var p = Engine.get_singleton("CartoonNotify")
 *   p.setManifestUrl(url)  # alarm ထွက်ချိန်မှာ မေးမယ့် manifest.json လိပ်စာ
 *   p.setEnabled(true)     # Notification ဖွင့်/ပိတ် (permission တောင်းမယ်၊ alarm ချိန်မယ်)
 *   p.isEnabled() / p.canExactAlarm() / p.getStatus() / p.testNotify()
 */
public class NotifyPlugin extends GodotPlugin {
	private static final int REQ_NOTIFY = 7001;

	public NotifyPlugin(Godot godot) {
		super(godot);
	}

	@Override
	public String getPluginName() {
		return "CartoonNotify";
	}

	@UsedByGodot
	public void setManifestUrl(String url) {
		Activity a = getActivity();
		if (a == null) {
			return;
		}
		Scheduler.prefs(a).edit().putString(Scheduler.KEY_MANIFEST, url).apply();
	}

	/** GitHub token (Actions ခွင့်ပါရင်) - alarm အချိန်ရောက်တာနဲ့ content ထုတ်ခိုင်းဖို့ */
	@UsedByGodot
	public void setGithubToken(String token) {
		Activity a = getActivity();
		if (a == null) {
			return;
		}
		Scheduler.prefs(a).edit().putString("gh_token", token == null ? "" : token.trim()).apply();
	}

	/** app က schedule JSON ({"entries":[...]}) ပို့တယ်။ သိမ်းပြီး alarm ပြန်ချိန်တယ်။ */
	@UsedByGodot
	public void setSchedule(String json) {
		Activity a = getActivity();
		if (a == null) {
			return;
		}
		Scheduler.setSchedule(a, json);
		Scheduler.log(a, "schedule updated (" + Scheduler.entries(a).length() + " entries)");
		if (Scheduler.isEnabled(a)) {
			Scheduler.scheduleNext(a, 0);
		}
	}

	@UsedByGodot
	public void setEnabled(boolean on) {
		Activity a = getActivity();
		if (a == null) {
			return;
		}
		Scheduler.setEnabled(a, on);
		if (on) {
			if (Build.VERSION.SDK_INT >= 33
					&& a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
							!= PackageManager.PERMISSION_GRANTED) {
				a.requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, REQ_NOTIFY);
			}
			Scheduler.scheduleNext(a, 0);
		} else {
			Scheduler.cancel(a);
		}
	}

	@UsedByGodot
	public boolean isEnabled() {
		Activity a = getActivity();
		return a != null && Scheduler.isEnabled(a);
	}

	@UsedByGodot
	public boolean canExactAlarm() {
		Activity a = getActivity();
		return a != null && Scheduler.canExact(a);
	}

	/** ခွင့်ပြုချက်၊ alarm အခြေအနေ၊ နောက်ဆုံး ဘာဖြစ်ခဲ့လဲ log ကို စာသားအဖြစ် ပြန်ပေး */
	@UsedByGodot
	public String getStatus() {
		Activity a = getActivity();
		if (a == null) {
			return "no activity";
		}
		StringBuilder sb = new StringBuilder();
		sb.append("Enabled: ").append(Scheduler.isEnabled(a) ? "yes" : "NO").append('\n');
		boolean permOk = Build.VERSION.SDK_INT < 33
				|| a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
		NotificationManager nm = (NotificationManager) a.getSystemService(Context.NOTIFICATION_SERVICE);
		boolean shown = nm == null || nm.areNotificationsEnabled();
		sb.append("Notification permission: ").append(permOk && shown ? "granted" : "DENIED").append('\n');
		sb.append("Exact alarm: ").append(Scheduler.canExact(a) ? "yes" : "NO").append('\n');
		sb.append("Schedule entries: ").append(Scheduler.entries(a).length()).append('\n');
		sb.append("Manifest URL: ").append(Scheduler.manifestUrl(a).isEmpty() ? "NOT SET" : "set").append('\n');
		long next = Scheduler.prefs(a).getLong("next_ms", 0);
		if (next > 0) {
			SimpleDateFormat f = new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US);
			sb.append("Next alarm: ").append(f.format(new Date(next))).append('\n');
		}
		String log = Scheduler.getLog(a);
		sb.append("\nLog (device time):\n").append(log.isEmpty() ? "(empty)" : log);
		return sb.toString();
	}

	@UsedByGodot
	public void testNotify() {
		Activity a = getActivity();
		if (a == null) {
			return;
		}
		if (Build.VERSION.SDK_INT >= 33
				&& a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
			a.requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, REQ_NOTIFY);
		}
		SlotReceiver.show(a.getApplicationContext(), 999, "Cartoon Hub - Test",
				"Notification စနစ် အလုပ်လုပ်နေပါတယ်", null);
	}
}
