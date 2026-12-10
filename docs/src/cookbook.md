```@meta
CurrentModule = ParSitter
```

# Cookbook

Each language has two recipes. A recipe parses one program and runs one snippet. `run_code` is the call from [Query language](@ref), with that page's helpers filled in and `match_type = :speculative`. A query type written as `integer | float` matches either tree-sitter type, and the comparison ignores whitespace. Copy the helpers from there before you rerun a recipe in a REPL.

These patterns line up in one way, so the captured values belong to that one pairing. [`query`](@ref) still visits every subtree, which is why the Python recipe returns both imports. Each matching node adds its own values, in source order. Several pairings of a single node do not line up like that. See [Match modes](@ref).

The capture text is a slice of the original source. String captures include the quotes.

```@setup recipes
using ParSitter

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
```

## Python

`DOTTED_NAME` is a whole subtree, so `os.path` is one capture.

```@example recipes
code = """
from os.path import join
from sys import argv
"""
snippet = "from {{library::DOTTED_NAME}} import {{symbol::DOTTED_NAME}}"
out = run_code(code, "python", snippet)
println("library = ", get_capture(out.results, "library"))
println("symbol = ", get_capture(out.results, "symbol"))
```

`os.path` was imported as `join`, and `sys` as `argv`.

A method call captures the receiver, the method, and each argument. The stand-in is `X = X.X(X, X)`.

```@example recipes
code = """
scores = model.fit(train, test)
"""
snippet = "{{name::IDENTIFIER}} = {{obj::IDENTIFIER}}.{{method::IDENTIFIER}}({{a::IDENTIFIER}}, {{b::IDENTIFIER}})"
out = run_code(code, "python", snippet)
println("name = ", get_capture(out.results, "name"))
println("obj = ", get_capture(out.results, "obj"))
println("method = ", get_capture(out.results, "method"))
println("a = ", get_capture(out.results, "a"))
println("b = ", get_capture(out.results, "b"))
```

## Julia

The file has a function and a call. The snippet names the function, so the call is left alone. `{{n::NUMBER}}` matches an integer or a float. The stand-in for that type is the integer `0`.

```@example recipes
code = """
function add(x, y)
    return x + 1.5
end
value = add(1, 2)
"""
snippet = """
function {{name::IDENTIFIER}}({{arg::IDENTIFIER}}, {{other::IDENTIFIER}})
    return {{left::IDENTIFIER}} + {{n::NUMBER}}
end
"""
out = run_code(code, "julia", snippet)
println("name = ", get_capture(out.results, "name"))
println("arg = ", get_capture(out.results, "arg"))
println("other = ", get_capture(out.results, "other"))
println("left = ", get_capture(out.results, "left"))
println("n = ", get_capture(out.results, "n"))
```

`arg` and `left` are different captures, so both can be `x`. `n` is the float `1.5`.

An assignment of a call is a different shape, so the function above is left alone. The stand-in is `X = X(X)`.

```@example recipes
code = """
msg = "hello"
n = length(msg)
"""
snippet = "{{n::IDENTIFIER}} = {{fn::IDENTIFIER}}({{arg::IDENTIFIER}})"
out = run_code(code, "julia", snippet)
println("n = ", get_capture(out.results, "n"))
println("fn = ", get_capture(out.results, "fn"))
println("arg = ", get_capture(out.results, "arg"))
```

The string assignment does not match. The captured `n` is the name on the left of `length`, not the `1.5` from the function above.

## R

`R_FORMULA` captures the whole argument that holds the formula. The comment, the model name, and `data` are ordinary named captures.

```@example recipes
code = """
# a comment
mod <- lm(y ~ x, data = d)
"""
snippet = """
{{note::COMMENT}}
{{model::IDENTIFIER}} <- lm({{formula::R_FORMULA}}, data = {{data::IDENTIFIER}})
"""
out = run_code(code, "r", snippet)
println("note = ", get_capture(out.results, "note"))
println("model = ", get_capture(out.results, "model"))
println("formula = ", get_capture(out.results, "formula"))
println("data = ", get_capture(out.results, "data"))
```

A call with a named boolean captures the function, the argument, and the flag. The stand-in is `var <- var(var, na.rm = TRUE)`.

```@example recipes
code = """
result <- mean(x, na.rm = TRUE)
"""
snippet = "{{out::IDENTIFIER}} <- {{fn::IDENTIFIER}}({{arg::IDENTIFIER}}, na.rm = {{flag::BOOLEAN}})"
out = run_code(code, "r", snippet)
println("out = ", get_capture(out.results, "out"))
println("fn = ", get_capture(out.results, "fn"))
println("arg = ", get_capture(out.results, "arg"))
println("flag = ", get_capture(out.results, "flag"))
```

## C

`TYPE` is any primitive type. The stand-in text is `int`, and the return type in this file is `float`. Both match.

```@example recipes
code = """
float add(int x, int y) {
    return x + y;
}
"""
snippet = """
{{ret::TYPE}} {{name::IDENTIFIER}}({{ta::TYPE}} {{a::IDENTIFIER}}, {{tb::TYPE}} {{b::IDENTIFIER}}) {
    return {{left::IDENTIFIER}} + {{right::IDENTIFIER}};
}
"""
out = run_code(code, "c", snippet)
println("ret = ", get_capture(out.results, "ret"))
println("name = ", get_capture(out.results, "name"))
println("ta = ", get_capture(out.results, "ta"))
println("a = ", get_capture(out.results, "a"))
println("tb = ", get_capture(out.results, "tb"))
println("b = ", get_capture(out.results, "b"))
println("left = ", get_capture(out.results, "left"))
println("right = ", get_capture(out.results, "right"))
```

A comment and a declaration. The stand-in comment is `//comment`. A block comment still matches, and `{{n::NUMBER}}` keeps the digits.

```@example recipes
code = """
/* keep */
int value = 1;
"""
snippet = """
{{note::COMMENT}}
{{t::TYPE}} {{name::IDENTIFIER}} = {{n::NUMBER}};
"""
out = run_code(code, "c", snippet)
println("note = ", get_capture(out.results, "note"))
println("t = ", get_capture(out.results, "t"))
println("name = ", get_capture(out.results, "name"))
println("n = ", get_capture(out.results, "n"))
```

## C#

The snippet includes the class. A bare `WriteLine(...)` is rooted at a wrapper that does not appear inside the method, so the string would be missed. [Shape of the snippet](@ref) says why.

```@example recipes
code = """
public class Program {
    public static void Main(string[] args) {
        System.Console.WriteLine("Hello, World!");
    }
}
"""
snippet = """
public class {{name::IDENTIFIER}} {
    public static void {{method::IDENTIFIER}}(string[] {{args::IDENTIFIER}}) {
        System.Console.WriteLine({{message::STRING}});
    }
}
"""
out = run_code(code, "c_sharp", snippet)
println("name = ", get_capture(out.results, "name"))
println("method = ", get_capture(out.results, "method"))
println("args = ", get_capture(out.results, "args"))
println("message = ", get_capture(out.results, "message"))
```

`message` includes the quotes, because the string node in the source includes them.

A field read at the top of a file. `TYPE` is a predefined type. The stand-in is `int X = X.X;`.

```@example recipes
code = """
int count = items.Count;
"""
snippet = """
{{t::TYPE}} {{name::IDENTIFIER}} = {{obj::IDENTIFIER}}.{{field::IDENTIFIER}};
"""
out = run_code(code, "c_sharp", snippet)
println("t = ", get_capture(out.results, "t"))
println("name = ", get_capture(out.results, "name"))
println("obj = ", get_capture(out.results, "obj"))
println("field = ", get_capture(out.results, "field"))
```

[Advanced matching](@ref) goes back to tuples for the cases that do not need a parser.
