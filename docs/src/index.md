```@meta
CurrentModule = ParSitter
```

# ParSitter

ParSitter parses source code and answers questions about its shape. You describe the code you want, as a small tree or as a snippet of the same language, and the library returns the pieces you marked.

Under the hood a query is a tree pattern match with captures. The [tree-pattern notes](https://theory.stanford.edu/~tim/papers/ijcai11.pdf) are a good guide to the idea. Parsing is done by [tree-sitter](https://tree-sitter.github.io/tree-sitter/), which turns source into an abstract syntax tree. Matching itself is implemented in Julia and works on any tree that implements the [AbstractTrees](https://github.com/JuliaCollections/AbstractTrees.jl) interface, so the same machinery matches plain tuples and parsed source.

ParSitter calls the tree-sitter command-line parser and reads the XML it prints. [TreeSitter.jl](https://github.com/MichaelHatherly/TreeSitter.jl) binds the tree-sitter library and its query API directly. Use that package when you want the tree-sitter query language. Use ParSitter when you want to match trees from Julia and to write patterns as ordinary code.

# Installation

```julia
using Pkg
Pkg.add("ParSitter")
```

The package requires Julia 1.13.

!!! note
    ParSitter downloads a tree-sitter executable and prebuilt parsers for the supported languages through Julia artifacts. You do not install tree-sitter yourself, and you do not need a C compiler. The executable has been bundled since v0.2.3. The prebuilt parsers have been bundled since v0.2.5.

# How to read this manual

The pages are ordered so that each one uses only ideas you have already seen.

1. [Getting started](@ref) builds two tiny trees and captures a value.
2. [Concepts](@ref) names the parts of that match: trees, captures, and the functions the matcher calls.
3. [Match modes](@ref) shows how `:strict`, `:nonstrict`, and `:speculative` treat child order, and what several pairings leave in a capture list. The examples stay on tuples, where that is easy to see.
4. [Parsing source](@ref) turns a string, a file, or a directory into a tree.
5. [Query language](@ref) writes a pattern as a real snippet, with `{{placeholders}}` where values should be captured.
6. [Cookbook](@ref) is one complete query for Python, Julia, R, C, and C#.
7. [Advanced matching](@ref) covers the other way to build a tree, custom comparisons, and duplicate capture names.
8. [API reference](@ref) lists the public names.

Every example runs when the docs are built. The helper functions are written out on [Getting started](@ref) and [Query language](@ref). Later pages load those same functions, so paste them in before you rerun a later block on its own.

Bind the query tree to a name such as `query_tree`. A variable named `query` hides the [`query`](@ref) function.

# What the package provides

- S-expression trees, built with [`build_tq_tree`](@ref), for matching structured data before you involve a parser.
- Three match modes, selected with `match_type`.
- Parsing of strings, files, and directories for Python, Julia, R, C, and C#.
- A snippet language, [`parse_code_snippet_to_query`](@ref), that turns `{{name::IDENTIFIER}}` into a query tree.
- [`get_capture`](@ref) for reading the values a match recorded.

```@contents
Pages = [
    "getting-started.md",
    "concepts.md",
    "match-modes.md",
    "parsing.md",
    "query-language.md",
    "cookbook.md",
    "advanced.md",
    "api.md",
]
Depth = 2
```
