module ParSitter

# Includes
include("utils.jl")  # init code, defaults, etc.
include("parse.jl")  # code parsing
include("query.jl")  # tree building and matching
include("ql.jl")     # generation of trees from code snippets

using Reexport
@reexport import .QueryLanguage: parse_code_snippet_to_query

# Init function: initializes languages
function __init__()
    language_directory = joinpath(artifact"parsitter-language-map", "languages")
    return populate!(
        LANGUAGES,
        FILE_EXTENSIONS,
        DEFAULT_TYPE_MAPPINGS,
        DEFAULT_TYPE_REPLACEMENTS,
        STRING_DELIMS,
        SKIP_CHILDREN_TYPES,
        OVERRIDE_TYPES,
        KEEP_CONTENT_TS_TYPES,
        SKIP_CONTENT_TS_TYPES;
        language_directory
    )
end

# Public API
export print_code_tree, # prints code using AbstractTrees
    build_xml_tree, # builds an XML tree from XML string
    parse_code_to_xml_tree, # builds an XML tree from code string
    strip_space,
    TreeQueryExpr, # tree query object
    TreeQueryNode, # tree query node object
    build_tq_tree, # builds TreeQueryExpr's from tuples
    match_tree, # matches two trees
    query, # queries a tree (matches also all subtrees)
    get_capture, # get values of captured symbols from query results
    QueryLanguage, # query language submodule
    parse_code_snippet_to_query  # generate a tree query from a code snippet
end  # module
