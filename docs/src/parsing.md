```@meta
CurrentModule = ParSitter
```

# Parsing source

Parsing turns source into an XML tree. The match functions you already used accept that tree as a target. Querying it is the next page.

## Languages

The language name is the `parsitter-name` from that language's map. These are the names and extensions shipped with this build:

```@example
using ParSitter

println("language    extensions")
for language in sort!(collect(ParSitter.LANGUAGES))
    extensions = join(ParSitter.FILE_EXTENSIONS[language], ", ")
    println(rpad(language, 12), extensions)
end
```

Anything else throws `ArgumentError`. The set inside the message is not in a stable order, so print it rather than comparing the string.

```@example
using ParSitter

try
    parse(ParSitter.Code("x = 1"), "cobol")
    println("parsed")
catch err
    println(sprint(showerror, err))
end
```

## A string

Wrap the source in [`ParSitter.Code`](@ref) and pass the language name. You get a [`ParseResult`](@ref).

```@example
using ParSitter

code = "def hello():\n    return 1\n"
parsed = parse(ParSitter.Code(code), "python")
println("file = ", parsed.file)
println("has_errors = ", parsed.has_errors)
println("xml starts with: ", first(parsed.parsed, 38))
```

`file` is `nothing` for a string. `parsed` is the XML document. `has_errors` is `true` when tree-sitter reported a syntax error, or when the parser could not run.

[`build_xml_tree`](@ref) takes the `ParseResult` or the XML string. The node you pass to [`query`](@ref) is `tree.root`.

[`print_code_tree`](@ref) parses a string and prints the tree. Each node is `(type, id, location, preview)`:

- `type` is the tree-sitter node type, such as `function_definition` or `identifier`.
- `id` is a hash of that XML node. It changes from run to run.
- `location` is `(row = start:end, col = start:end)`. Nodes that do not come from the source print `-1:-1`.
- `preview` is a shortened view of the node's text. The XML document adds its own whitespace, so treat the preview as a hint.

```@example
using ParSitter

print_code_tree("def hello():\n    return 1\n", "python"; maxdepth = 5)
```

Rows and columns on real syntax nodes are 0-based, and the end is exclusive. [Query language](@ref) uses those numbers to cut the original source back out.

This printer drops the hash and stops at `maxdepth`. It is enough while you are deciding what a snippet has to mention.

```@example nodes
using ParSitter, AbstractTrees

function show_nodes(node; maxdepth = 5, depth = 0)
    depth > maxdepth && return
    row = haskey(node, "srow") ? node["srow"] : "-"
    col = haskey(node, "scol") ? node["scol"] : "-"
    println("  "^depth, node.name, " @ ", row, ":", col)
    depth == maxdepth && return
    for child in children(node)
        show_nodes(child; maxdepth, depth = depth + 1)
    end
end

code = "def hello():\n    return 1\n"
tree = build_xml_tree(parse(ParSitter.Code(code), "python"))
show_nodes(tree.root; maxdepth = 5)
```

`parameters` and `block` are children of `function_definition`. A snippet for this function has to account for that. The query language builds the tree for you.

## Syntax errors

A broken program still produces a `ParseResult`. The tree can hold `ERROR` nodes where tree-sitter recovered.

```@example
using ParSitter

broken = parse(ParSitter.Code("def (:\n"), "python")
println("has_errors = ", broken.has_errors)
println("xml is empty = ", isempty(broken.parsed))
```

Check `has_errors` before you trust a capture.

`parse` on a string also takes `escape_chars` and `print_code`. Leave `escape_chars` at `false` for ordinary source. Set it when the string contains the two-character sequences `\n`, `\t`, or `\r` and those sequences should become a real newline, tab, or return. `print_code = true` prints the text that is sent to the parser.

## A file

[`ParSitter.File`](@ref) parses one path. `ParseResult.file` is the absolute path. A path that cannot be read returns an empty `parsed` string and `has_errors = true`, and a warning is printed.

```@example nodes
root = mktempdir()
path = joinpath(root, "hello.py")
write(path, "def hello():\n    return 1\n")
parsed = parse(ParSitter.File(path), "python")
println("errors = ", parsed.has_errors)
println("name = ", basename(parsed.file))
show_nodes(build_xml_tree(parsed).root; maxdepth = 4)
```

## A directory

[`ParSitter.Directory`](@ref) keeps the files whose extension is registered for that language and parses them in one tree-sitter process. The extension comparison ignores case. You get a vector of `ParseResult`, one per file. Other extensions are skipped.

```@example
using ParSitter

root = mktempdir()
write(joinpath(root, "a.py"), "def f():\n    return 1\n")
write(joinpath(root, "b.py"), "def g():\n    return 2\n")
write(joinpath(root, "notes.txt"), "not parsed\n")
results = parse(ParSitter.Directory(root), "python")
println("files = ", length(results))
for result in sort!(results; by = r -> basename(r.file))
    println(basename(result.file), "  errors = ", result.has_errors)
end
```

[`parse_code_to_xml_tree`](@ref) parses a string and returns the XML tree. The query language uses it internally.

```julia
tree = parse_code_to_xml_tree("def hello():\n    return 1\n", "python")
```

The next page writes a query as a Python function and runs it against one of these trees.
