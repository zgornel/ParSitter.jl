```@meta
CurrentModule = ParSitter
```

# Query language

A code query is a snippet of the same language, with placeholders where you want a capture or a hole. [`parse_code_snippet_to_query`](@ref) turns the snippet into a [`TreeQueryExpr`](@ref). You run [`query`](@ref) yourself, with the same keywords as a tuple match.

```mermaid
flowchart LR
    snippet["Snippet with placeholders"] --> standin["Stock stand-in"]
    standin --> ast["tree-sitter AST"]
    ast --> querytree["Query tree"]
```

## Placeholders

| Written in the snippet | What it does |
| --- | --- |
| `{{name::TYPE}}` | Capture the matched source under `name`. `TYPE` is a capture type, such as `IDENTIFIER` |
| `{{::TYPE}}` | Match that shape and store nothing |
| `{{token}}` | Insert `custom_replacements["token"]` and store nothing |

The name is only the capture key. It is not written into the source. Every `IDENTIFIER` becomes the stock token `X`, every `NUMBER` becomes `0`, every `STRING` becomes `""`. Two identifiers in one snippet both become `X`. The location of each token tells them apart.

A type may name several tree-sitter nodes, joined by `|`. `NUMBER` is `integer | float`, so the stand-in `0` still matches `1.5`.

## The functions

Code nodes are XML elements. These are the [Getting started](@ref) functions, plus an equality check, wrapped up as `run_code`. Later blocks on this page call `run_code`. The [Cookbook](@ref) loads the same definitions.

`target_node` returns `(text, tree-sitter type)` with whitespace removed. `os.path` stays `os.path`.

`query_node` returns `(text, types)`. The text has whitespace removed. On a capture, `@name` is stripped first, so the compared text is empty. `types` is the node type split on `|`.

`skip_node` accepts a node when the query text is empty or `"*"`, and the target's type is one of the query types. A wildcard identifier matches any identifier. It does not match a string.

`same_node` wants the same text, and the target type has to be one of the query types.

`source_slice` cuts the original source with `srow`, `scol`, `erow`, and `ecol`. Those numbers are 0-based and the end is exclusive. The helper assumes ASCII source. The stored capture keeps the source's spaces and quotes. `node.content` is the XML text.

```@example code
using ParSitter, AbstractTrees

function target_node(node)
    return (strip_space(node.content), node.name)
end

function query_node(node)
    capture = ParSitter.is_capture_node(node)
    text = capture.is_match ? split(node.head.value, "@")[1] : node.head.value
    text = strip_space(string(text))
    types = strip.(split(something(node.head.type, ""), "|"))
    return (text, types)
end

function skip_node(target, query_tree)
    query_text, query_types = query_node(query_tree)
    _, target_type = target_node(target)
    wildcard = (ParSitter.is_capture_node(query_tree).is_match && isempty(query_text)) ||
        query_text == "*"
    return wildcard && target_type in query_types
end

same_node(target, query_pair) = target[1] == query_pair[1] && target[2] in query_pair[2]

function source_slice(code, node)
    lines = split(code, "\n"; keepempty = true)
    srow = parse(Int, node["srow"]) + 1
    erow = parse(Int, node["erow"]) + 1
    scol = parse(Int, node["scol"]) + 1
    ecol = parse(Int, node["ecol"])
    if srow == erow
        return lines[srow][scol:ecol]
    end
    parts = String[lines[srow][scol:end]]
    for row in (srow + 1):(erow - 1)
        push!(parts, lines[row])
    end
    push!(parts, lines[erow][1:ecol])
    return join(parts, "\n")
end

function run_code(code, language, snippet; replacements = Dict(), match_type = :speculative)
    query_tree, symbol_map, generated = parse_code_snippet_to_query(
        snippet, language; custom_replacements = replacements,
    )
    parsed = parse(ParSitter.Code(code), language)
    results = query(
        build_xml_tree(parsed).root,
        query_tree;
        match_type,
        target_tree_nodevalue = target_node,
        query_tree_nodevalue = query_node,
        capture_function = node -> source_slice(code, node),
        node_comparison_yields_true = skip_node,
        node_equality_function = same_node,
    )
    return (; query_tree, symbol_map, generated, parsed, results)
end

code = """
def hello(x, y):
    return add(x, 1, "ok")
"""
snippet = """
def {{name::IDENTIFIER}}{{params::PARAMETERS}}:
    return {{fn::IDENTIFIER}}({{arg::IDENTIFIER}}, {{n::NUMBER}}, {{s::STRING}})
"""
out = run_code(code, "python", snippet)
println("--- stand-in ---")
println(out.generated)
println("--- placeholder locations ---")
for (loc, info) in sort!(collect(out.symbol_map); by = p -> (p[1].row, p[1].col))
    println(loc.row, " ", loc.col, " ", info)
end
println("--- query tree ---")
print_tree(out.query_tree)
for key in ("name", "params", "fn", "arg", "n", "s")
    println(key, " = ", get_capture(out.results, key))
end
```

### What comes back

`parse_code_snippet_to_query` returns three values. Unpack all three. Two values throw `DimensionMismatch`.

1. The query tree. A named placeholder becomes `@name`. An unnamed one becomes `*`. The node's type is the tree-sitter type, or several of them joined by `|`. In the tree above, `@n` has type `integer | float`, and `@params` is a leaf because `PARAMETERS` captures the whole parameter list.
2. The symbol map. The key is the stand-in's location, `(row, col)`, with 0-based rows and an exclusive end column. The value is `(name, TYPE, was named)`. An unnamed placeholder has an empty name and `false`.
3. The stand-in source. Print it when a query matches nothing. Here every identifier is `X`, the parameters are `(a,b)`, the number is `0`, and the string is `""`.

Single-child wrappers are dropped, up to three of them. Pruning stops at the first node with several children, and that node is the query root. The Python `module` wrapper is gone, so the root is `function_definition` and the pattern finds a function nested in a file.

`match_type = :speculative` keeps one pairing. This function lines up in one way.

## One placeholder, several node types

`{{name::TYPE}}` and `{{::TYPE}}` accept the types printed below. A whole-subtree type captures that node and does not look at its children. Python uses that for `BLOCK`, `EXPRESSION`, `ARGUMENT_LIST`, `PARAMETERS`, `PATTERN_LIST`, and `DOTTED_NAME`. R uses it for `R_FORMULA`.

```@example
using ParSitter

for language in sort!(collect(ParSitter.LANGUAGES))
    whole = ParSitter.SKIP_CHILDREN_TYPES[language]
    println(language)
    println("  extensions: ", join(ParSitter.FILE_EXTENSIONS[language], ", "))
    println("  whole subtree: ", isempty(whole) ? "(none)" : join(whole, ", "))
    println("  types: ", join(sort!(collect(keys(ParSitter.DEFAULT_TYPE_REPLACEMENTS[language]))), ", "))
end
```

`NUMBER` matches an integer or a float. It does not match a boolean. The stand-in is `0` for all three lines:

```@example code
for src in ("x = 1\n", "x = 1.5\n", "x = True\n")
    println(strip(src), " -> ", get_capture(run_code(src, "python", "x = {{v::NUMBER}}").results, "v"))
end
```

C's `TYPE` is `primitive_type`. The stand-in is `int`, and a `float` in the file still matches. The [Cookbook](@ref) captures both.

An unknown type throws `ArgumentError`.

```@example
using ParSitter

try
    parse_code_snippet_to_query("{{x::NOPE}}", "python")
    println("parsed")
catch err
    println(sprint(showerror, err))
end
```

## One placeholder, several values

A single `{{s::STRING}}` can pair with each string argument. `:strict` keeps every distinct text. `:speculative` keeps the first. See [Match modes](@ref).

```@example code
code = "f(\"a\", \"aaa\")\n"
snippet = "f({{s::STRING}})"
for mode in (:speculative, :strict)
    println(mode, " ", get_capture(run_code(code, "python", snippet; match_type = mode).results, "s"))
end
```

## Inserting a fixed piece of code

`{{token}}`, with no `::`, is replaced from `custom_replacements`. The inserted text has to match, and nothing is captured for that token. The helpers ignore whitespace, so `1 + 2` matches `1 + 2`. A replacement that contains a newline throws `ArgumentError`.

```@example code
snippet = "x = {{expr}}"
hit = run_code("x = 1 + 2\n", "julia", snippet; replacements = Dict("expr" => "1 + 2"))
miss = run_code("x = 1 + 3\n", "julia", snippet; replacements = Dict("expr" => "1 + 2"))
println(hit.generated)
println("match ", count(first, hit.results))
println("mismatch ", count(first, miss.results))
```

A `{{token}}` with no entry throws `ArgumentError`.

```@example
using ParSitter

try
    parse_code_snippet_to_query("{{expr}}", "julia")
    println("parsed")
catch err
    println(sprint(showerror, err))
end
```

## When the snippet is not valid

Replacement runs before parsing. A bad stand-in can still come back as a recovered tree, so the first value is not always `nothing`. It is `nothing` when parsing throws. Print the stand-in and the query tree when a query matches nothing.

```@example
using ParSitter, AbstractTrees

query_tree, _, generated = parse_code_snippet_to_query("def {{name::IDENTIFIER}}(:", "python")
println("--- stand-in ---")
println(generated)
println("query tree is nothing: ", query_tree === nothing)
query_tree === nothing || print_tree(query_tree)
```

The recovered tree has an empty parameter list and an empty body. A real `def` with parameters will miss it.

## Operators

An operator is not a capture. There is no `OPERATOR` type, so `{{op::OPERATOR}}` throws `ArgumentError`, the same way an unknown type does.

The symbol does not decide the match. `{{a::IDENTIFIER}} + {{b::IDENTIFIER}}` matches `a + b` and also `a * b`. In Python, R, C, and C# the symbol is not a node. In Julia it is a wildcard node of type `operator`, so the shape still requires an operator: `f(a, b)` does not match. A bare `a + b;` in C is an error node; put the expression inside a function before you try it there.

A number you write out does count. The snippet `x = 5` matches `x = 5` and misses `x = 6`. `{{n::NUMBER}}` is what accepts any number.

```@example code
snippet = "{{a::IDENTIFIER}} + {{b::IDENTIFIER}}"
println("python a + b -> ", count(first, run_code("a + b\n", "python", snippet).results))
println("python a * b -> ", count(first, run_code("a * b\n", "python", snippet).results))
println("julia a * b -> ", count(first, run_code("a * b\n", "julia", snippet).results))
println("julia f(a, b) -> ", count(first, run_code("f(a, b)\n", "julia", snippet).results))
println("x = 5 -> ", count(first, run_code("x = 5\n", "julia", "x = 5").results))
println("x = 6 -> ", count(first, run_code("x = 6\n", "julia", "x = 5").results))
```

## Shape of the snippet

The query root is whatever survives pruning. Write the snippet so that root is the construct you want: a function, a class, an import, an assignment.

A bare statement can stay wrapped. A C# call on its own is rooted at `global_statement`. That root does not occur inside a method, so the call is missed there. Put the call inside the class or the method in the snippet. The C# recipe does that.
