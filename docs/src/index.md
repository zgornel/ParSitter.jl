```@meta
CurrentModule = ParSitter
```

# ParSitter

**ParSitter.jl** is a library for parsing and querying code. It parses code to abstract syntax trees and extracts information from those trees by running queries over them.

Querying is two operations: parse the code, then run a query to check that a pattern is there and, optionally, to capture specific parts. Under the hood that query is a [tree pattern match](https://en.wikipedia.org/wiki/Pattern_matching#Tree_patterns) with captures. This [paper](https://theory.stanford.edu/~tim/papers/ijcai11.pdf) introduces the matching. Parsing is done by [tree-sitter](https://tree-sitter.github.io/tree-sitter/). Matching is implemented in Julia and works on any tree that implements the [AbstractTrees](https://github.com/JuliaCollections/AbstractTrees.jl) interface, so the same machinery matches plain tuples and parsed source.

ParSitter calls the tree-sitter command-line parser and reads the XML it prints. [TreeSitter.jl](https://github.com/MichaelHatherly/TreeSitter.jl) binds the tree-sitter library and its query API directly. Use that package when you want the tree-sitter query language. Use ParSitter when you want to match trees from Julia and to write patterns as ordinary code.

# Features

- Flexible tree matching for [AbstractTrees.jl](https://github.com/JuliaCollections/AbstractTrees.jl) trees.
- Low-level [S-expression](https://en.wikipedia.org/wiki/S-expression) queries, built with [`build_tq_tree`](@ref).
- Three structural match modes: `:strict`, `:nonstrict`, and `:speculative`.
- Language support through [tree-sitter](https://tree-sitter.github.io/tree-sitter/). Tested languages: Python, Julia, C, C#, and R.
- A high-level snippet language, [`parse_code_snippet_to_query`](@ref), for queries written as ordinary code.
- [`get_capture`](@ref) reads the values a match recorded.

# Installation

ParSitter is a registered package. Install it with

```julia
using Pkg
Pkg.add("ParSitter")
```

or from the package prompt:

```
] add ParSitter
```

The package requires Julia 1.13.

!!! compat
    ParSitter installs the tree-sitter CLI (v0.26.13), prebuilt parsers for the supported languages (no C compiler required, from v0.2.5), and the mappings used for querying, through Julia artifacts. No separate tree-sitter installation is required. The executable has been bundled since v0.2.3.

# How to read this manual

The pages are ordered so that each one uses only ideas you have already seen.

1. [Getting started](@ref) builds two tiny trees and captures a value.
2. [Concepts](@ref) names the parts of that match: trees, captures, and the functions the matcher calls.
3. [Match modes](@ref) shows how `:strict`, `:nonstrict`, and `:speculative` treat child order, and what several pairings leave in a capture list. The examples stay on tuples, where that is easy to see.
4. [Parsing source](@ref) turns a string, a file, or a directory into a tree.
5. [Query language](@ref) writes a pattern as a real snippet, with `{{placeholders}}` where values should be captured.
6. [Cookbook](@ref) runs two queries for each of Python, Julia, R, C, and C#.
7. [Advanced matching](@ref) covers the other way to build a tree, custom comparisons, duplicate capture names, and the match cache.
8. [API reference](@ref) lists the public names.

Every example runs when the docs are built. The helper functions are written out on [Getting started](@ref) and [Query language](@ref). Later pages load those same functions, so paste them in before you rerun a later block on its own.

Bind the query tree to a name such as `query_tree`. A variable named `query` hides the [`query`](@ref) function.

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
