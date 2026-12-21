class_name MarkdownBBCode
extends RefCounted

## Converts GitHub-Flavored Markdown (release notes, changelogs) into Godot RichTextLabel BBCode
## with theme-aware high-contrast colors for both bright 1997 Sandstone and Modern Dark themes.


static func to_bbcode(md: String, is_sandstone: bool = true) -> String:
	var c_h1 := "#5e2400" if is_sandstone else "#ffd866"
	var c_h2 := "#6e3400" if is_sandstone else "#f4c85a"
	var c_h3 := "#3b240c" if is_sandstone else "#a8d8ff"
	var c_code_fg := "#4a1b04" if is_sandstone else "#ffe394"
	var c_code_bg := "#e2d2b0" if is_sandstone else "#25201a"
	var c_link := "#124580" if is_sandstone else "#6ec6ff"
	var c_quote := "#4e3e2a" if is_sandstone else "#b8b0a0"
	var c_rule := "#8c7250" if is_sandstone else "#6b5a3c"
	var c_check_on := "#0e5c22" if is_sandstone else "#66ee88"
	var c_check_off := "#6e5538" if is_sandstone else "#9a9080"

	var raw_lines := md.replace("\r\n", "\n").replace("\r", "\n").split("\n")
	var out: Array[String] = []
	var in_code := false

	for raw_line in raw_lines:
		var line := str(raw_line)
		var stripped := line.strip_edges()

		if stripped.begins_with("```"):
			in_code = not in_code
			if in_code:
				out.append("[color=%s][code]" % c_code_fg)
			else:
				out.append("[/code][/color]")
			continue

		if in_code:
			out.append(_escape_bb(line))
			continue

		if stripped.is_empty():
			out.append("")
			continue

		if stripped == "---" or stripped == "***" or stripped == "___":
			out.append("[color=%s]────────────────────────────────────────[/color]" % c_rule)
			continue

		# Headings
		if stripped.begins_with("#### "):
			out.append("[b][color=%s]%s[/color][/b]" % [c_h3, _inline(stripped.substr(5), c_code_fg, c_code_bg, c_link)])
			continue
		if stripped.begins_with("### "):
			out.append("[font_size=15][b][color=%s]%s[/color][/b][/font_size]" % [c_h3, _inline(stripped.substr(4), c_code_fg, c_code_bg, c_link)])
			continue
		if stripped.begins_with("## "):
			out.append("[font_size=17][b][color=%s]%s[/color][/b][/font_size]" % [c_h2, _inline(stripped.substr(3), c_code_fg, c_code_bg, c_link)])
			continue
		if stripped.begins_with("# "):
			out.append("[font_size=19][b][color=%s]%s[/color][/b][/font_size]" % [c_h1, _inline(stripped.substr(2), c_code_fg, c_code_bg, c_link)])
			continue

		# Blockquote
		if stripped.begins_with("> "):
			out.append("  [color=%s]▎ [i]%s[/i][/color]" % [c_quote, _inline(stripped.substr(2), c_code_fg, c_code_bg, c_link)])
			continue

		# Bullet list & task checkboxes
		var indent := 0
		while indent < line.length() and (line[indent] == " " or line[indent] == "\t"):
			indent += 1
		var pad := "  ".repeat(mini(indent / 2, 4))
		if stripped.begins_with("- [x] ") or stripped.begins_with("- [X] ") or stripped.begins_with("* [x] "):
			out.append("%s[color=%s]☑[/color] %s" % [pad, c_check_on, _inline(stripped.substr(6), c_code_fg, c_code_bg, c_link)])
			continue
		if stripped.begins_with("- [ ] ") or stripped.begins_with("* [ ] "):
			out.append("%s[color=%s]☐[/color] %s" % [pad, c_check_off, _inline(stripped.substr(6), c_code_fg, c_code_bg, c_link)])
			continue
		if stripped.begins_with("- ") or stripped.begins_with("* ") or stripped.begins_with("+ "):
			out.append("%s  • %s" % [pad, _inline(stripped.substr(2), c_code_fg, c_code_bg, c_link)])
			continue

		# Numbered list (e.g. "1. Item")
		var dot_pos := stripped.find(". ")
		if dot_pos > 0 and dot_pos <= 3 and stripped.substr(0, dot_pos).is_valid_int():
			var num_str := stripped.substr(0, dot_pos)
			out.append("%s  [b]%s.[/b] %s" % [pad, num_str, _inline(stripped.substr(dot_pos + 2), c_code_fg, c_code_bg, c_link)])
			continue

		out.append(_inline(line, c_code_fg, c_code_bg, c_link))

	if in_code:
		out.append("[/code][/color]")
	return "\n".join(out)


static func _escape_bb(s: String) -> String:
	return s.replace("[", "[lb]")


static func _inline(raw: String, c_code_fg: String, c_code_bg: String, c_link: String) -> String:
	# Tokenize inline code spans first so markdown symbols inside `...` stay literal
	var parts := raw.split("`")
	var rebuilt := ""
	for i in range(parts.size()):
		if i % 2 == 1:
			rebuilt += "[bgcolor=%s][color=%s][code] %s [/code][/color][/bgcolor]" % [c_code_bg, c_code_fg, _escape_bb(parts[i])]
		else:
			rebuilt += _inline_non_code(parts[i], c_link)
	return rebuilt


static func _inline_non_code(text: String, c_link: String) -> String:
	var s := _escape_bb(text)

	# Markdown links: [label](url) -> clickable [url=...]
	var re_link := RegEx.new()
	re_link.compile("\\[lb\\]([^\\]]+)\\]\\((https?://[^\\s\\)]+)\\)")
	var m_link := re_link.search(s)
	var guard := 0
	while m_link != null and guard < 24:
		guard += 1
		var lbl := m_link.get_string(1)
		var url := m_link.get_string(2)
		var repl := "[url=%s][color=%s][u]%s[/u][/color][/url]" % [url, c_link, lbl]
		s = s.substr(0, m_link.get_start()) + repl + s.substr(m_link.get_end())
		m_link = re_link.search(s, m_link.get_start() + repl.length())

	# Bold **text** or __text__
	var re_bold := RegEx.new()
	re_bold.compile("\\*\\*([^*]+)\\*\\*|__([^_]+)__")
	s = re_bold.sub(s, "[b]$1$2[/b]", true)

	# Strikethrough ~~text~~
	var re_strike := RegEx.new()
	re_strike.compile("~~([^~]+)~~")
	s = re_strike.sub(s, "[s]$1[/s]", true)

	# Italic *text*
	var re_italic := RegEx.new()
	re_italic.compile("(?<!\\*)\\*([^*]+)\\*(?!\\*)")
	s = re_italic.sub(s, "[i]$1[/i]", true)

	return s
