```@meta
CurrentModule = ParSitter
```

# Getting started

Match two trees made of strings. Parsing comes once this shape is familiar.

A **target** is the data you search. A **query** is the pattern. In an S-expression the first item is the node and the rest are its children, so `("add", "x", "y")` is `add` with children `x` and `y`.

## Two trees

```@example
using ParSitter, AbstractTrees

target = build_tq_tree(("add", "x", "y"))
query_tree = build_tq_tree(("add", "x@left", "y"))
print_tree(target)
print_tree(query_tree)
```

`x@left` is a capture. The text before `@` has to equal the text you take from the target. The text after `@` is the name you look up.

## A match

The matcher does not assume a node is the text you want. You pass functions that pull the text out. [Concepts](@ref) is the full keyword list. For these trees:

- `target_text` and `query_text` are the values that have to be equal.
- `query_text` drops `@name`, so `x@left` is compared as `x`.
- `skip_node` is true for a bare `@name` or a `*`. Either one matches any text.
- `capture_text` is the value that gets stored.

Later blocks on this page reuse the four functions. Copy this block if you want to rerun one of them in a REPL.

```@example strings
using ParSitter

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

target = build_tq_tree(("add", "x", "y"))
query_tree = build_tq_tree(("add", "x@left", "y"))
result = match_tree(
    target, query_tree;
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("matched = ", result[1])
println("left = ", get_capture(result, "left"))
```

`result` is `(matched, captures, target)`. [`get_capture`](@ref) reads one name. One stored value comes back as that value, here `x`.

A query text that differs is a miss, and `get_capture` returns `nothing`:

```@example strings
target = build_tq_tree(("add", "x", "y"))
query_tree = build_tq_tree(("add", "z@left", "y"))
result = match_tree(
    target, query_tree;
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("matched = ", result[1])
println("left = ", get_capture(result, "left"))
```

## Capture whatever is there

`@left` has nothing in front of the `@`. `skip_node` accepts it against any text, and the capture stores the target text.

```@example strings
target = build_tq_tree(("add", "x", "y"))
query_tree = build_tq_tree(("add", "@left", "@right"))
result = match_tree(
    target, query_tree;
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("matched = ", result[1])
println("left = ", get_capture(result, "left"))
println("right = ", get_capture(result, "right"))
```

## Search every subtree

[`match_tree`](@ref) tries the one node you hand it. [`query`](@ref) tries that node and every subtree. This program has two `add` nodes, and both are captured.

```@example strings
using AbstractTrees

target = build_tq_tree(("program", ("add", "x", "y"), ("add", "z", "y")))
query_tree = build_tq_tree(("add", "@left", "y"))
print_tree(target)
results = query(
    target, query_tree;
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("visited = ", length(results))
println("matches = ", count(first, results))
println("left = ", get_capture(results, "left"))
```

`visited` counts every node. `get_capture` keeps the hits. On a `query` result the values come back as a vector, here `Any["x", "z"]`, one entry from each `add`.

[Concepts](@ref) names the pieces. [Match modes](@ref) is what you get when several pairings fit.
