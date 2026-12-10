using Documenter
using DocumenterMermaid
using ParSitter

DocMeta.setdocmeta!(ParSitter, :DocTestSetup, :(using ParSitter); recursive = true)

makedocs(
    modules = [ParSitter],
    checkdocs = :public,
    sitename = "ParSitter",
    authors = "Corneliu Cofaru",
    format = Documenter.HTML(
        prettyurls = get(ENV, "CI", nothing) == "true",
        ansicolor = true,
        edit_link = "master",
    ),
    pagesonly = true,
    pages = [
        "Introduction" => "index.md",
        "Getting started" => "getting-started.md",
        "Concepts" => "concepts.md",
        "Match modes" => "match-modes.md",
        "Parsing source" => "parsing.md",
        "Query language" => "query-language.md",
        "Cookbook" => "cookbook.md",
        "Advanced matching" => "advanced.md",
        "API reference" => "api.md",
    ],
    repo = Remotes.GitHub("zgornel", "ParSitter.jl"),
)

deploydocs(
    repo = "github.com/zgornel/ParSitter.jl.git",
    devbranch = "master",
    push_preview = true,
)
