using Test
using Logging
using ParSitter
using DataStructures
using AbstractTrees

global_logger(ConsoleLogger(stdout, Logging.Error))  # supress test warnings

include("parse.jl")
include("utils.jl")
include("query.jl")
include("convert.jl")
include("ql.jl")
include("languages/python.jl")
include("languages/r.jl")
include("Aqua.jl")
