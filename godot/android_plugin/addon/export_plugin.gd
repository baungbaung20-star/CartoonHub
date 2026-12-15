@tool
extends EditorExportPlugin


func _get_name() -> String:
	return "CartoonNotifyExport"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_manifest_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
	return '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />\n<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />\n<uses-permission android:name="android.permission.USE_EXACT_ALARM" />'


func _get_android_manifest_application_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
	var s := '<meta-data android:name="org.godotengine.plugin.v2.CartoonNotify" android:value="com.cartoonhub.app.NotifyPlugin" />\n'
	s += '<receiver android:name="com.cartoonhub.app.SlotReceiver" android:exported="false" />\n'
	s += '<receiver android:name="com.cartoonhub.app.BootReceiver" android:exported="true"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED" /><action android:name="android.intent.action.MY_PACKAGE_REPLACED" /></intent-filter></receiver>'
	return s
