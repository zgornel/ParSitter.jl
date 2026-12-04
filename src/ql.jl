"""
    QueryLanguage

A module for converting code snippets with capture placeholders into TreeQueryExpr
objects that can be used with ParSitter.match_tree for code tree querying.

Placeholder formats:
- {{capture_name::capture_type}} - Named capture with type specification
- {{::capture_type}} - Will not capture, used for insertion of valid `capture_type` code
- {{some_valid_code}} - Generic valid code placeholder
"""
module QueryLanguage

import Base.Regex
import ..ParSitter
import ..ParSitter: TreeQueryExpr, TreeQueryNode,
    LANGUAGES, DEFAULT_TYPE_REPLACEMENTS,
    STRING_DELIMS, SKIP_CHILDREN_TYPES,
    OVERRIDE_TYPES, KEEP_CONTENT_TS_TYPES, SKIP_CONTENT_TS_TYPES,
    DEFAULT_CAPTURE_SYM
using Random
using EzXML
using AbstractTrees

export parse_code_snippet_to_query

# Type for {{some_code}} i.e. replacements without `::`
const GENERIC_TYPE = "GENERIC_CODE"

# Constant rand seed
const RAND_GENERATOR = Xoshiro(11)

"""
Retrieves the comment symbol from DEFAULT_TYPE_REPLACEMENTS.
All comments are assumed to be of the form: \"<COMMENT_SYMBOL>comment\".
"""
function _get_comment_symbol(language; capture_type = "COMMENT")
    return first(split(DEFAULT_TYPE_REPLACEMENTS[language][capture_type], "comment"))
end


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
            @assert length(findall("::", content)) == 1 "Malformed specification; only one use of \"::\" allowed"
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

const DEFAULT_STR_CHAR = "\""
const RAND_STR_LEN = 10
const FAILSAFE_STR = "string_failsafe"

# Words that must stay put so a stand-in snippet still parses.
# The unique suffix is attached to the first other identifier.
const _HOLE_KEYWORDS = Set{String}(
    [
        "def", "pass", "function", "end", "void", "int", "return",
        "class", "if", "else", "elif", "for", "while",
        "True", "False", "TRUE", "FALSE",
    ]
)

function _inquote_string_value(input_string, language)
    str_char = get(STRING_DELIMS, language, DEFAULT_STR_CHAR)
    _c = FAILSAFE_STR
    try
        _, _c, _ = split(input_string, str_char)
    catch e
        @warn "Could not split string using \\$str_char as string marker.\n$e"
    end
    return str_char * _c * "_" * randstring(RAND_GENERATOR, RAND_STR_LEN) * str_char
end

function _dequote_string_value(input_string, language)
    str_char = get(STRING_DELIMS, language, DEFAULT_STR_CHAR)
    _, _c, _ = split(input_string, str_char)
    return _c[1:(end - (RAND_STR_LEN + 1))]
end


"""
Generates a valid symbol name depending on original capture_name, the type and language replacements.
"""
function _generate_name(capture_name, capture_type, language)
    @assert haskey(DEFAULT_TYPE_REPLACEMENTS, language)
    lang_replacements = DEFAULT_TYPE_REPLACEMENTS[language]
    @assert haskey(lang_replacements, capture_type) "$capture_type not found in replaceable entities for language $language"
    return if isempty(capture_name)
        if capture_type ∈ ["NUMBER", "BOOLEAN", "ARGUMENT_LIST"]
            # When the code is not captured, code replacement values for specific types:
            # numbers/booleans/argument lists, are inserted in generated code 'as is' i.e
            # the content does not undergo specific treatment
            return lang_replacements[capture_type]
        elseif capture_type == "STRING"
            return _inquote_string_value(lang_replacements[capture_type], language)
        else
            return _uniquify_hole(lang_replacements[capture_type])
        end
    else
        if capture_type == "COMMENT"
            # Note: assumes NO space after comment symbol in  DEFAULT_TYPE_REPLACEMENTS
            _comment_symbol = _get_comment_symbol(language; capture_type)
            return _comment_symbol * capture_name * "_" * randstring(RAND_GENERATOR, RAND_STR_LEN)
        elseif capture_type == "STRING"
            str_char = get(STRING_DELIMS, language, DEFAULT_STR_CHAR)
            return _inquote_string_value(str_char * capture_name * str_char, language)
        else
            # Symbols that are captured have the original
            # capture name in the randomized value
            return capture_name * "_" * randstring(RAND_GENERATOR, RAND_STR_LEN)
        end
    end
end

"""
Make an unnamed stand-in unique without changing its parse.

A single token keeps a suffix (`var` -> `var_ab12...`). A snippet with
whitespace or brackets gets that suffix on its first non-keyword
identifier (`def f(): pass` -> `def f_ab12...(): pass`). Appending the
suffix to the whole snippet produces source tree-sitter rejects, such as
`function f() end_ab12...`.
"""
function _uniquify_hole(template::AbstractString)
    suffix = "_" * randstring(RAND_GENERATOR, RAND_STR_LEN)
    if !occursin(r"[\s()\[\]{}]", template)
        return template * suffix
    end
    for m in eachmatch(r"[A-Za-z_][A-Za-z0-9_]*", template)
        m.match in _HOLE_KEYWORDS && continue
        start = m.offset
        stop = start + ncodeunits(m.match) - 1
        return template[1:(start - 1)] * m.match * suffix * template[(stop + 1):end]
    end
    return template * suffix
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
    generated_name = _generate_name(capture_name, capture_type, language)
    is_capturable = ifelse(!isempty(capture_name), true, false)
    return generated_name, is_capturable
end

"""
    _parse_code_to_xml_tree(code::String, language::String)

Parse code using tree-sitter and return the XML representation.
"""
function _parse_code_to_xml_tree(code::String, language::String)
    _output = ParSitter.parse(ParSitter.Code(code), language; escape_chars = false, print_code = false)
    xmltree = ParSitter.build_xml_tree(_output)
    return xmltree
end


__get_node_content(node::EzXML.Node, language) = begin
    node_type = node.name
    # Exceptions would go here
    node_content = if language == "python" && node_type == "argument_list"
        strip(replace(node.content, r"[(,),\s]*" => ""))
    else
        strip(replace(node.content, r"\s" => ""))
    end
    return node_content
end

function _is_symbol_node(node, symbol_map, language)
    node.name ∈ get(SKIP_CONTENT_TS_TYPES, language, []) && return false
    return haskey(symbol_map, __get_node_content(node, language))
end

# True when a descendant carries this same placeholder. A wrapper such as an
# expression statement has the same text as its identifier child. Types that
# capture the whole subtree (SKIP_CHILDREN_TYPES) stay on the outer node, so
# an argument list is not collapsed onto the identifier inside it.
function _same_key_descendant(node, key, symbol_map, language)
    for child in children(node)
        if _is_symbol_node(child, symbol_map, language) &&
                __get_node_content(child, language) == key
            return true
        end
        if _same_key_descendant(child, key, symbol_map, language)
            return true
        end
    end
    return false
end

"""
Function that transforms an XML tree into a `TreeQueryExpr` based on the
information from symbol mappings. Returns a `TreeQueryExpr{TreeQueryNode}`.
"""
function _xml_node_to_tqexpr(node, symbol_map, language)
    node_type = node.name
    node_content = __get_node_content(node, language)
    node_value = node_content
    skip_children = false
    capture_type = nothing
    is_capturable = false
    symbol_here = _is_symbol_node(node, symbol_map, language)
    if symbol_here
        capture_type, is_capturable = symbol_map[node_content]
        symbol_here = capture_type in get(SKIP_CHILDREN_TYPES, language, []) ||
            !_same_key_descendant(node, node_content, symbol_map, language)
    end
    if symbol_here
        # Whole-subtree types, and non-capturing holes, match this node only.
        # Stand-in tokens such as the generated identifier are not constraints.
        # Named captures still keep their children.
        if capture_type in get(SKIP_CHILDREN_TYPES, language, []) || !is_capturable
            skip_children = true
        end
        # Handling of nodes whose tree-sitter type will be preserved.
        # This is the case when the type of value inserted in the generated
        # code does not match the expected tree-sitter query node type
        node_type = get(get(OVERRIDE_TYPES, language, Dict()), capture_type, node_type)
        if is_capturable
            # We are dealing with an expression generated
            if capture_type == "COMMENT"  # remove comment symbol from capturable name
                _comment_symbol = _get_comment_symbol(language; capture_type)
                node_value = replace(node_value, _comment_symbol => "")
            end
            if capture_type == "STRING"
                node_value = _dequote_string_value(node_value, language)
            end
            removetrail_regex = Regex("_.{$RAND_STR_LEN}\$")
            node_value = DEFAULT_CAPTURE_SYM * replace(node_value, removetrail_regex => "")
        else
            node_value = "*"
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
    parse_code_snippet_to_query(
        code_snippet::String,
        language::String;
        custom_replacements::Dict = Dict()
    ) -> (ParSitter.TreeQueryExpr, Dict, String)

Parse a code snippet with capture placeholders and convert it to a TreeQueryExpr.

# Arguments
- `code_snippet::String`: Code with placeholders like `{{name::TYPE}}`, `{{::TYPE}}` or `{{custom_code}}`
- `language::String`: Programming language ("python", "julia", "c", "c_sharp", "r")
- `custom_replacements::Dict`: Optional replacements for `{{custom_code}}` placeholders

# Returns
 - a `TreeQueryExpr` ready to be used with `ParSitter.match_tree`
 - symbol map whith introduced symbols and ParSitter types
 - the generated code

# Example
```julia
code = \"\"\"
def {{func_name::IDENTIFIER}}():
    {{code}}
\"\"\"
query_expr = ParSitter.QueryLanguage.parse_code_snippet_to_query(code, "python"; custom_replacements=Dict("code"=>"pass"))
"""
function parse_code_snippet_to_query(
        code_snippet::String,
        language::String;
        custom_replacements::Dict = Dict()
    )
    # Validate language
    valid_languages = LANGUAGES
    if language ∉ valid_languages
        error("Unsupported language: $language. Supported: $valid_languages")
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
        transformed_code = replace(transformed_code, original => replacement)
        # Node text is compared with whitespace removed, so the key is too.
        symbol_key = replace(replacement, r"\s" => "")
        push!(symbol_map, symbol_key => (capture_type, is_capturable))
    end
    # step 3: parse code with treesitter
    _tree = try
        _parse_code_to_xml_tree(transformed_code, language)
    catch e
        @warn "Could not parse generated code, probably wrong query language formatting.\n$e"
        return nothing, symbol_map, transformed_code  # return symbol map, transformed code for debugging
    end
    # step 4: transform parsed tree to TreeQueryExpr
    query_expr = _xml_node_to_tqexpr(_tree.root, symbol_map, language)
    return query_expr, symbol_map, transformed_code
end

end  # module
