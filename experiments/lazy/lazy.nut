// Keep the benchmark entry point while exercising the shipped API.
local xml = import("sqxml.nut")
local build = import("experiments/llvm/probe.nut")
local adapter = clone xml
adapter.parse = function(input,options={}) {
    local opts = clone options
    opts.dom <- "lazy"
    return xml.parse(input,opts)
}
adapter.trySimple <- function(input) { return build(input,"lazy",xml.parse) }
return adapter
