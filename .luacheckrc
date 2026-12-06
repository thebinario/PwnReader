std = "luajit"
ignore = { "212" } -- unused arguments: KOReader/UI callbacks have fixed signatures
globals = {}
max_line_length = false
files["tests/"] = { globals = { "describe", "it", "eq", "truthy", "falsy", "contains", "lacks", "PWN_HOST", "PWN_ROOT", "PWN_TMP", "PWN_FILTER", "PWN_RESULT" } }
