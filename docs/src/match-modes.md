```@meta
CurrentModule = ParSitter
```

# Match modes

`match_type` chooses how the children of one query node line up with the children of one target node. The default is `:strict`.

All three modes share a few rules:

- The target needs at least as many children as the query, and the query cannot be deeper than that node. Extra children are fine.
- `:strict` keeps the query's child order, and it may skip earlier siblings to find it.
- `:nonstrict` and `:speculative` ignore order.
- Every pairing that works is merged into one list per capture name. A text already in that list is dropped, so you get the unique texts in the order they were first seen. `:speculative` stops at the first pairing, and those values belong together.

`query` then walks the whole target. [`get_capture`](@ref) concatenates what each matching node stored, so these examples print a vector even for one hit. A lone [`match_tree`](@ref) hit still comes back as the bare value, the `x` from [Getting started](@ref).

```@setup modes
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

function runq(target, query_tree; match_type = :strict)
    return query(
        target, query_tree;
        match_type,
        target_tree_nodevalue = target_text,
        query_tree_nodevalue = query_text,
        capture_function = capture_text,
        node_comparison_yields_true = skip_node,
    )
end
```

`runq` is `query` with the four functions from Getting started filled in. Paste those functions in before the call if you take a block to the REPL.

## Order

The target children are `f`, `a`, `b`. The query asks for a captured function, then the text `b`, then the text `a`.

```@example modes
target = build_tq_tree(("call", "f", "a", "b"))
query_tree = build_tq_tree(("call", "@fn", "b", "a"))

for mode in (:strict, :nonstrict, :speculative)
    results = runq(target, query_tree; match_type = mode)
    println(mode, " matches = ", count(first, results), ", fn = ", get_capture(results, "fn"))
end
```

`:strict` finds nothing, because `b` is after `a` in the target. The other two modes capture `f`.

## Several pairings

Three children, two captures. More than one pairing fits, and only the `nums` node is big enough to match.

```@example modes
target = build_tq_tree(("nums", "1", "2", "3"))
query_tree = build_tq_tree(("nums", "@a", "@b"))

for mode in (:strict, :nonstrict, :speculative)
    results = runq(target, query_tree; match_type = mode)
    println(mode, "  a = ", get_capture(results, "a"), "  b = ", get_capture(results, "b"))
end
```

`:strict` tries the order-preserving pairings `(1, 2)`, `(1, 3)`, and `(2, 3)`. `1` is captured as `a` more than once, and the second time it is already stored, so the list is `["1", "2"]`. `b` keeps `2` and then `3`. You have the unique texts. The pair they came from is gone.

`:nonstrict` also tries the reversed pairings. `1` is new under `b`, so it is appended there. `a` picks up `3` the same way.

`:speculative` keeps the first pairing, `(1, 2)`.

Use `:speculative` when the values need to belong to one pairing. Use the other two when you want every distinct text and you will handle the lists separately.

## Extra children

A shorter query can match a longer node. This one asks for a child whose text is `f`. `a` and `b` are ignored.

```@example modes
target = build_tq_tree(("call", "f", "a", "b"))
query_tree = build_tq_tree(("call", "f@fn"))
println("fn = ", get_capture(runq(target, query_tree), "fn"))
```

`:strict` will skip siblings that do not fit. `f` is captured when it sits in the middle:

```@example modes
target = build_tq_tree(("call", "a", "f", "b"))
query_tree = build_tq_tree(("call", "f@fn"))
println("fn = ", get_capture(runq(target, query_tree), "fn"))
```

## Which mode to pass

| You want | Pass |
| --- | --- |
| Query order kept, and the unique texts from every order-preserving pairing | `:strict` (the default) |
| Any child order, and the unique texts from every pairing | `:nonstrict` |
| Any child order, and the first pairing | `:speculative` |

An unknown `match_type` throws `ArgumentError`.

A pattern whose children can line up in only one way returns the same captures in every mode. The code recipes pass `:speculative` for that reason.

[Parsing source](@ref) builds a target from a file. The same three modes apply there.
