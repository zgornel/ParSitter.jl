```@meta
CurrentModule = ParSitter
```

# Advanced matching

These topics are easier after the [Cookbook](@ref), and none of them require a parser.

## Two ways to read a tuple

[`build_tq_tree`](@ref) treats the first item as the node and the rest as children. `convert(TreeQueryExpr, tuple)` follows the AbstractTrees default: the node value is the whole tuple, and each item is a child. Converting back to a tuple makes the difference obvious.

```@example
using ParSitter, AbstractTrees

println("S-expression: ", repr(convert(Tuple, build_tq_tree((1, 2, 3)))))
println("AbstractTrees default:")
print_tree(convert(TreeQueryExpr, (1, 2, 3)))
println(repr(convert(Tuple, convert(TreeQueryExpr, (1, 2, 3)))))
```

The S-expression form is the one the capture syntax on [Getting started](@ref) uses. The AbstractTrees form is useful when the tuple already came from another tree and the whole tuple is the node's identity.

## Compare values your own way

`node_equality_function` receives the two extracted values. `query_tree_nodevalue` can shape the query text before that comparison. Here both sides are lowercased, and the stored capture keeps the target's original text.

```@example
using ParSitter

function query_text(node)
    capture = ParSitter.is_capture_node(node)
    text = capture.is_match ? split(node.head, "@")[1] : node.head
    return lowercase(string(text))
end

function skip_node(target, query_tree)
    text = query_text(query_tree)
    capture = ParSitter.is_capture_node(query_tree)
    return capture.is_match && isempty(text)
end

target_text(node) = lowercase(string(node.head))
capture_text(node) = string(node.head)

target = build_tq_tree(("Add", "X", "Y"))
query_tree = build_tq_tree(("add", "@left", "y"))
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

This `skip_node` accepts a bare capture. A `*` in the query is compared as the text `*`. The query above has no `*`. The version on [Getting started](@ref) also treats `*` as a wildcard. The [Query language](@ref) helpers are the same idea for code: they compare a pair `(text, type)`.

## One capture name, one place

A query may mention a capture name once. [`query`](@ref) checks before it matches, and throws `ErrorException` when a name is repeated. The check walks the query tree with `is_capture_node`.

```@example
using ParSitter

try
    query(build_tq_tree(("a", "b")), build_tq_tree(("@v", "@v")))
    println("matched")
catch err
    println(sprint(showerror, err))
end
```

`ParSitter.check_tq_tree(query_tree)` runs that check on its own.

## Several values under one name

The second element of a result triple is the `MultiDict`. [Match modes](@ref) runs `("nums", "@a", "@b")` against `("nums", "1", "2", "3")` and prints the lists. Each pairing is merged in. A text already stored for that key is dropped, so `a` and `b` are two lists of unique texts. [`get_capture`](@ref) reads them, and on a `query` vector it skips the nodes that missed.

`:speculative` keeps the first pairing. The recipes use it so the values belong to that one pairing.

## Your own node type

Any AbstractTrees tree can be a target or a query. `build_tq_tree` is only a convenience for tuples. For your own node type, pass `target_tree_nodevalue` and `query_tree_nodevalue` that return the values you want compared, and a `capture_function` that returns what you want stored. The string helpers in [Getting started](@ref) are a complete example of that adaptation: the node is a `TreeQueryExpr`, and the helpers read `node.head`.

The marker used by the default `is_capture_node` is `@`. Pass your own `is_capture_node` when the marker should be something else. The keyword is forwarded by both [`match_tree`](@ref) and [`query`](@ref).

## The match cache

[`match_tree`](@ref) and [`query`](@ref) take a `match_cache`. Leave it unset. Each search starts with an empty `Dict`, and that one search shares the dict so a node pair is compared once.

The key is the object identity of the two nodes and the `match_type`. It does not record the node-value, equality, skip, or capture functions. Passing the same dict into a later search is safe only when those functions are the ones that filled it, the nodes are the same objects, and `match_type` is the same. A newly built tree misses, even when the shape matches. A different `match_type` misses too.

A hit returns the stored capture dict. Changing that dict changes the cache.

```@example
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

cache = Dict()
target = build_tq_tree(("add", "x", "y"))
query_tree = build_tq_tree(("add", "x@left", "y"))
first = match_tree(
    target, query_tree;
    match_cache = cache,
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("first = ", get_capture(first, "left"))
reused = match_tree(
    target, query_tree;
    match_cache = cache,
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = _ -> "other",
    node_comparison_yields_true = skip_node,
)
println("reused = ", get_capture(reused, "left"))
again = match_tree(
    build_tq_tree(("add", "z", "y")),
    build_tq_tree(("add", "z@left", "y"));
    match_cache = cache,
    target_tree_nodevalue = target_text,
    query_tree_nodevalue = query_text,
    capture_function = capture_text,
    node_comparison_yields_true = skip_node,
)
println("new tree = ", get_capture(again, "left"))
```

`first` stores `x`. The second call asks to store `other`, and the cache still returns `x`. The third call builds new nodes, misses the cache, and stores `z`.
