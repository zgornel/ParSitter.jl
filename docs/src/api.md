```@meta
CurrentModule = ParSitter
```

# API reference

The earlier pages are the way to learn the package. This page lists the public names in that same order. `parse` is `Base.parse`, with a method for each of `Code`, `File`, and `Directory`.

## Parsing

```@docs
Code
File
Directory
ParseResult
parse
print_code_tree
build_xml_tree
parse_code_to_xml_tree
```

## Query trees and matching

[`match_tree`](@ref) merges every successful pairing into one list per capture name, and drops texts it already stored. [Match modes](@ref) prints the lists.

```@docs
TreeQueryNode
TreeQueryExpr
build_tq_tree
is_capture_node
match_tree
query
get_capture
```

## Snippet language

`parse_code_snippet_to_query` is defined in `QueryLanguage` and re-exported from `ParSitter`, so both names call it.

```@docs
QueryLanguage
parse_code_snippet_to_query
```
