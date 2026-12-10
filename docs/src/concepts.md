```@meta
CurrentModule = ParSitter
```

# Concepts

A match walks the two trees together. The query says what must be true at each node. The target supplies the values.

```@mermaid
flowchart LR
    target["Target tree"] --> match["match_tree or query"]
    querytree["Query tree"] --> match
    match --> captures["Captures"]
```

## S-expressions

[`build_tq_tree`](@ref) reads a tuple as an S-expression.

| Tuple | Tree |
| --- | --- |
| `"x"` | a leaf |
| `("add", "x", "y")` | node `add`, children `x` and `y` |
| `("program", ("add", "x", "y"))` | `program` with one child, and that child is an `add` node |

An empty tuple is an error. A one-element tuple is a leaf: `build_tq_tree(("x",))` is the same tree as `build_tq_tree("x")`.

There is a second conversion, `convert(TreeQueryExpr, tuple)`, which follows the AbstractTrees default. [Advanced matching](@ref) shows how that tree differs. Use `build_tq_tree` for patterns.

## Capture syntax

The default capture marker is `@`, checked by `ParSitter.is_capture_node`.

| Query node | Compared text | Stored under |
| --- | --- | --- |
| `"x"` | `x` | nothing |
| `"x@left"` | `x` | `left` |
| `"@left"` | empty, so it matches any text when `skip_node` says so | `left` |
| `"*"` | the wildcard, when `skip_node` treats `"*"` as a skip | nothing |

`is_capture_node` splits on the last `@`. The part after it is the capture name.

```@example
using ParSitter
println(ParSitter.is_capture_node("x@left"))
println(ParSitter.is_capture_node("@left"))
println(ParSitter.is_capture_node("add"))
```

Use each capture name once in a query. [`query`](@ref) throws when a name is repeated. [Advanced matching](@ref) shows that error.

## What a result contains

[`match_tree`](@ref) returns one triple:

| Position | Meaning |
| --- | --- |
| 1 | `true` when the query matches this node |
| 2 | a `MultiDict` of captured values |
| 3 | the target node that was compared |

[`query`](@ref) returns a vector of those triples, one per node in the target, root first. Keep the matches with `filter(first, results)` or, for the values alone, with [`get_capture`](@ref).

`get_capture(result, key)` returns `nothing` when the key is absent. On a single `match_tree` triple, one stored value comes back as that value, and several come back as a vector. On a `query` result you always get a vector, including when one node matched. `Any["x"]` is that one-element vector.

Inside one node, a text already stored under a name is dropped. [Match modes](@ref) shows what that does to the lists. `get_capture` on a `query` result then appends every matching node, so the same text can appear twice when two different nodes captured it.

## The functions you pass in

The matcher does not assume that a node *is* the text you want to compare. Nodes from a parser carry a type, a span, and the source text. You pass functions that pull out the piece you care about.

| Keyword | Called with | Role |
| --- | --- | --- |
| `target_tree_nodevalue` | a target node | text (or other value) taken from the target |
| `query_tree_nodevalue` | a query node | text taken from the query, with `@name` removed |
| `node_equality_function` | the two extracted values | returns true when those values count as equal. The default is `isequal` |
| `node_comparison_yields_true` | the target node, then the query node | returns true to accept the node without comparing text. This is how `@name` and `*` match |
| `capture_function` | the target node | value stored for a capture |
| `is_capture_node` | a query node | returns `(is_match, capture_key)`. The default recognizes `@` |

`node_comparison_yields_true` receives the nodes, in the order `(target, query)`. The equality function receives the extracted values, in the same order.

The string helpers from [Getting started](@ref) are the whole adaptation those trees need:

```julia
function query_text(node)
    capture = ParSitter.is_capture_node(node)
    return capture.is_match ? split(node.head, "@")[1] : node.head
end

function skip_node(target, query_tree)
    text = query_text(query_tree)
    capture = ParSitter.is_capture_node(query_tree)
    return (capture.is_match && isempty(text)) || text == "*"
end

target_text(node) = string(node.head)
capture_text(node) = string(node.head)
```

`target_text` stringifies the node because a target built from integers should still match a query written with strings. Code trees need a different set, because each node has a tree-sitter type as well as text. That set is built in the [Query language](@ref) page, after parsing is introduced.

## Where a match looks

`match_tree` starts at the node you give it. That node has to match. Its children are paired only after that. A failed node is the end of that attempt. Siblings are left alone.

`query` calls `match_tree` once per node, root first. `("add", "@left", "y")` fails on `program` and succeeds on each `add` subtree. That is the last example on the previous page.

Child order, extra children, and several pairings are [Match modes](@ref).
