"""
    QueryLanguage

A module for converting code snippets with capture placeholders into TreeQueryExpr
objects that can be used with ParSitter.match_tree for code tree querying.

Placeholder formats:
- {{capture_name::capture_type}} - Named capture with type specification
- {{::capture_type}} - Will not capture, used for insertion of valid `capture_type` code
- {{some_valid_code}} - Generic valid code placeholder

The capture name is not inserted into the generated source. That source gets the
stock replacement for the type. A type may map to several tree-sitter types
joined by `|`.
"""
module QueryLanguage

import Base.Regex
import ..ParSitter
import ..ParSitter: TreeQueryExpr, TreeQueryNode,
    code_location, strip_space,
    LANGUAGES, DEFAULT_TYPE_MAPPINGS, DEFAULT_TYPE_REPLACEMENTS,
    SKIP_CHILDREN_TYPES, OVERRIDE_TYPES, KEEP_CONTENT_TS_TYPES,
    DEFAULT_CAPTURE_SYM
using EzXML
using AbstractTrees

export parse_code_snippet_to_query

const GENERIC_TYPE = "GENERIC_CODE"  # Type for {{some_code}} i.e. replacements without `::`
const DEFAULT_TYPE_COMBINER = "|"  # character used to merge more concrete tree-sitter concrete types into a ParSitter type i.e. NUMBER = "integer | float")

"""
    _extract_placeholders(code::String) -> Vector{Tuple{String, String, String}}

Extract all placeholders from code in the format `"{{capture_name::capture_type}}\"`
or `\"{{code}}\"`. Returns a vector of tuples: (original_placeholder, capture_name_or_code,
capture_type).
"""
function _extract_placeholders(code::String)::Vector{Tuple{String, String, String}}
    placeholders = Tuple{String, String, String}[]
    pattern = r"\{\{([^}]+)\}\}"
    for match in eachmatch(pattern, code)
        content = match.captures[1]
        original = match.match
        if contains(content, "::")
            length(findall("::", content)) !== 1 &&
                throw(ArgumentError("Malformed specification; only one use of \"::\" allowed"))
            # Named capture format: name::type
            parts = split(content, "::")
            capture_name = strip(parts[1])
            capture_type = strip(parts[2])
            push!(placeholders, (original, capture_name, capture_type))
        else
            # Generic code placeholder (no "::" found)
            push!(placeholders, (original, strip(content), GENERIC_TYPE))
        end
    end
    return placeholders
end

"""
Generates a valid symbol name and code, depending on original capture_name,
the type and language replacements. Returns code and symbol for symbol map.
"""
function _generate_code_replacement(capture_name, capture_type, language)
    if !haskey(DEFAULT_TYPE_REPLACEMENTS, language)
        throw(ArgumentError("Unsupported language: $language. Supported: $LANGUAGES"))
    end
    lang_replacements = DEFAULT_TYPE_REPLACEMENTS[language]
    if !haskey(lang_replacements, capture_type)
        throw(ArgumentError("$capture_type not found in replaceable entities for language $language"))
    end
    replacement = lang_replacements[capture_type]
    return replacement
end

"""
    _replace_placeholder(capture_name::String, capture_type::String, language::String, custom_replacements::Dict) -> String

Replace a single placeholder with valid code based on its type and language.
"""
function _replace_placeholder(
        capture_name::String,
        capture_type::String,
        language::String,
        custom_replacements::Dict = Dict()
    )
    # Check custom replacements first
    if capture_type == GENERIC_TYPE
        if haskey(custom_replacements, capture_name)
            return custom_replacements[capture_name], false
        else
            throw(ArgumentError("No replacement found for \"$capture_name\""))
        end
    end
    # Check language-specific replacements
    generated_code = _generate_code_replacement(capture_name, capture_type, language)
    is_capturable = !isempty(capture_name)
    return generated_code, is_capturable
end

"""
Returns a tree-sitter (or composite) type for a Node from a ParSitter type and language
"""
function _get_node_type(node, capture_type, language)
    fallback_type = node.name  # the fallback is taken for the GENERIC_TYPE
    _language_types = DEFAULT_TYPE_MAPPINGS[language]
    _override_types = OVERRIDE_TYPES[language]
    _ts_type = get(_language_types, capture_type, fallback_type)
    _override_type = get(_override_types, capture_type, nothing)
    return _override_type === nothing || _ts_type == _override_type ? _ts_type : _override_type
end

"""
Checks whether the current node is a symbol node: a node that corresponds to a location
in the query code where a replacement (placeholder->type_replacement) has been done.
Returns a boolean indicating whether the node is a symbol node or not
and the location of the node.
"""
function _is_symbol_node(node, symbol_map, language)
    location = code_location(node)
    if location in keys(symbol_map)
        # both location and types (ParSitter <-> tree-sitter) need to match
        _, capture_type, _ = symbol_map[location]
        sm_node_type = _get_node_type(node, capture_type, language)
        return node.name in strip.(split(sm_node_type, DEFAULT_TYPE_COMBINER)), location
    else
        return false, location
    end
end

"""
Function that transforms an XML tree into a `TreeQueryExpr` based on the
information from symbol mappings. Returns a `TreeQueryExpr{TreeQueryNode}`.
"""
function _xml_node_to_tqexpr(node, symbol_map, language)
    node_type = node.name
    node_content = strip_space(node.content)
    node_value = node_content
    skip_children = false
    capture_type = nothing
    is_capturable = false
    symbol_here, symbol_key = _is_symbol_node(node, symbol_map, language)
    if symbol_here
        capture_name, capture_type, is_capturable = symbol_map[symbol_key]
        if capture_type in get(SKIP_CHILDREN_TYPES, language, []) || !is_capturable
            skip_children = true
        end
        # Handle types. The query tree node type will be an exact
        # tree-sitter type or a custom composite of some sort.
        node_type = _get_node_type(node, capture_type, language)
        if is_capturable
            node_value = DEFAULT_CAPTURE_SYM * capture_name
        else
            # Non-capturable nodes:
            # - for {{custom_replacement}}, we have capture_type == GENERIC_TYPE and the node takes
            #   the exact, interpolated value
            # - for the non-capturable {{::TYPE}} case, we match anything "*"
            node_value = capture_type == GENERIC_TYPE ? node_content : "*"
        end
    else
        # Handling of nodes that are not capturable and
        # whose content needs to remain in the query
        # i.e. identifiers, operators
        if node_type ∈ get(KEEP_CONTENT_TS_TYPES, language, [])
            node_value = node_content
        else
            # Node value is not important however type is preserved
            node_value = "*"
        end
    end
    child_exprs = ParSitter.TreeQueryExpr[]
    if !skip_children
        for child in children(node)
            push!(child_exprs, _xml_node_to_tqexpr(child, symbol_map, language))
        end
    end
    _node = TreeQueryNode(node_value, node_type)
    return ParSitter.TreeQueryExpr(_node, child_exprs)
end

"""
Function that given a text containing placeholders, the current placeholder
and its replacements, returns the positions where in which one can find
the replacement.
"""
function _location_of_replacement(text, original, replacement)
    if occursin("\n", replacement)
        throw(ArgumentError("Replacement must not contain new lines"))
    end
    buf = IOBuffer(text)
    row, col = "-1:-1", "-1:-1"  # means replacement not found
    for (i, l) in enumerate(eachline(buf))
        pos = findfirst(original, l)
        pos === nothing && continue
        col = string((first(pos) - 1):(first(pos) + length(replacement) - 1))
        row = string((i - 1):(i - 1))
        return (row = row, col = col)
    end
end

"""
    parse_code_snippet_to_query(
        code_snippet::String,
        language::String;
        custom_replacements::Dict = Dict()
    ) -> (ParSitter.TreeQueryExpr, Dict, String)

Parse a code snippet with capture placeholders and convert it to a TreeQueryExpr.

`{{name::TYPE}}` captures under `name`. `{{::TYPE}}` matches and stores nothing.
`{{token}}` inserts `custom_replacements["token"]`, which must be a single line.
The stand-in uses the stock replacement for `TYPE`, not the capture name.
The symbol map is keyed by that stand-in's `(row, col)` and stores
`(name, TYPE, was named)`. A node type may list several tree-sitter types
separated by `|`. An operator is not a capture type, and the operator symbol
does not decide whether the snippet matches.

# Arguments
- `code_snippet::String`: Code with placeholders like `{{name::TYPE}}`, `{{::TYPE}}` or `{{custom_code}}`
- `language::String`: Programming language ("python", "julia", "c", "c_sharp", "r")
- `custom_replacements::Dict`: Optional replacements for `{{custom_code}}` placeholders

# Returns
 - a `TreeQueryExpr` ready for `match_tree` and `query`
 - a symbol map from the stand-in location to `(name, TYPE, was named)`
 - the source that was parsed after placeholders were replaced

# Example
```julia
code = \"\"\"
def {{func_name::IDENTIFIER}}():
    {{code}}
\"\"\"
query_tree, symbol_map, generated = parse_code_snippet_to_query(
    code, "python"; custom_replacements=Dict("code" => "pass")
)
```
"""
function parse_code_snippet_to_query(
        code_snippet::String,
        language::String;
        custom_replacements::Dict = Dict(),
        tree_levels_to_prune = 3
    )
    # Validate language
    if language ∉ LANGUAGES
        throw(ArgumentError("Unsupported language: $language. Supported: $LANGUAGES"))
    end
    # step 1: find placeholders {{capture_name::capture_type}}, {{::no_capture_type}}
    #         or {{generic_code}} with valid code
    placeholders = _extract_placeholders(code_snippet)
    # step 2: transform code: placeholders get replaced by correct language mapping
    transformed_code = code_snippet
    symbol_map = Dict()
    for (original, capture_name, capture_type) in placeholders
        replacement, is_capturable = _replace_placeholder(
            capture_name,
            capture_type,
            language,
            custom_replacements
        )
        position = _location_of_replacement(transformed_code, original, replacement)
        transformed_code = replace(transformed_code, original => replacement, count = 1)  # replace 1 by 1
        push!(symbol_map, position => (capture_name, capture_type, is_capturable))
    end
    # step 3: parse code with treesitter
    code_tree = try
        ParSitter.parse_code_to_xml_tree(transformed_code, language)
    catch e
        @warn "Could not parse generated code, probably wrong query language formatting.\n$e"
        return nothing, symbol_map, transformed_code  # return symbol map, transformed code for debugging
    end
    # step 4: transform parsed tree to TreeQueryExpr and prune top nodes:
    #         break pruning if a node with more than 1 child encoundered
    #         i.e. the query contains multiple statements
    query_expr = _xml_node_to_tqexpr(code_tree.root, symbol_map, language)
    query_expr = ParSitter.prune_from_root(query_expr, tree_levels_to_prune)  # remove at most # levels starting from root
    return query_expr, symbol_map, transformed_code
end

end  # module
