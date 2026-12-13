// Keep the benchmark entry point while exercising the shipped API.
local xml = import("sqxml.nut")
local build = import("experiments/llvm/probe.nut")
local adapter = clone xml
adapter.trySimple <- function(input) { return build(input,"eager",xml.parse) }
local lexer = import("sqxml/lexer.sqk")
local tape = lexer.array("i64",8192)
// Diagnostic for timing the kernel alone on pre-normalized XML bodies.
adapter.scan <- function(s) {
    local cursor = lexer.Cursor(), total = 0
    if (s.starts_with("<?xml ")) {
        local end = s.find("?>")
        if (end == null) return -1
        cursor.pos = end+2
        cursor.start = end+2
    }
    while (cursor.pos < s.len()) {
        local count = lexer.scan(s,tape,cursor)
        if (count < 0) return -1
        total += count
    }
    return total
}

return adapter
