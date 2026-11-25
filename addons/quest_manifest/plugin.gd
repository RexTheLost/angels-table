@tool
extends EditorPlugin
## Adds what the Quest build needs to its Android manifest (Godot regenerates the manifest on each
## export, so it can't just be edited): colour passthrough on Quest 3 / 3S.

var _exp: QuestManifestExport


func _enter_tree() -> void:
	_exp = QuestManifestExport.new()
	add_export_plugin(_exp)


func _exit_tree() -> void:
	remove_export_plugin(_exp)
	_exp = null


class QuestManifestExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "QuestManifest"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _quest() -> bool:
		var p := get_export_preset()
		return p != null and "quest" in p.get_custom_features()

	func _get_android_manifest_element_contents(platform: EditorExportPlatform, debug: bool) -> String:
		if not _quest():
			return ""
		return """
    <uses-feature android:name="com.oculus.feature.PASSTHROUGH" android:required="false" />
"""

	func _get_android_manifest_application_element_contents(platform: EditorExportPlatform, debug: bool) -> String:
		if not _quest():
			return ""
		return """
        <meta-data android:name="com.oculus.supportedDevices" android:value="quest3|quest3s|questpro" />
"""
