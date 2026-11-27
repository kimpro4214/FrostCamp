extends SceneTree
## 헤드리스 테스트 러너. 하나라도 실패하면 exit 1.
## 실행: godot --headless -s res://frost_camp/tests/run_tests.gd [-- 필터 ...]
## 필터를 주면 "파일::테스트명"에 해당 문자열이 들어간 테스트만 실행한다.

const TEST_DIR := "res://frost_camp/tests/"


func _initialize() -> void:
	var started := Time.get_ticks_msec()
	var filters := OS.get_cmdline_user_args()
	var total := 0
	var failed := 0
	for file in DirAccess.get_files_at(TEST_DIR):
		if not (file.begins_with("test_") and file.ends_with(".gd")) or file == "test_case.gd":
			continue
		var suite: Object = load(TEST_DIR + file).new()
		for method in suite.get_method_list():
			var test_name: String = method.name
			if not test_name.begins_with("test_"):
				continue
			var full_name := "%s::%s" % [file, test_name]
			if not _matches(full_name, filters):
				continue
			total += 1
			suite.failures.clear()
			suite.call(test_name)
			if suite.failures.is_empty():
				print("  ok    " + full_name)
			else:
				failed += 1
				print("  FAIL  " + full_name)
				for message in suite.failures:
					print("        - " + message)
	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	if total == 0 and not filters.is_empty():
		print("필터와 일치하는 테스트가 없다: %s" % ", ".join(filters))
		quit(1)
		return
	print("%d개 중 %d개 통과 (%.2f초)" % [total, total - failed, elapsed])
	quit(1 if failed > 0 else 0)


static func _matches(full_name: String, filters: PackedStringArray) -> bool:
	if filters.is_empty():
		return true
	var lower := full_name.to_lower()
	for f in filters:
		if lower.contains(f.to_lower()):
			return true
	return false
