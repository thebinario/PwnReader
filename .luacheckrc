std = "luajit"
ignore = { "212", "213" } -- unused args/loop vars: KOReader/UI callbacks have fixed signatures; `_` is gettext here
globals = {}
max_line_length = false
files["tests/"] = { globals = { "describe", "it", "eq", "truthy", "falsy", "contains", "lacks", "PWN_HOST", "PWN_ROOT", "PWN_TMP", "PWN_FILTER", "PWN_RESULT" } }
