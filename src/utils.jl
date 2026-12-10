using TOML

"""
ParSitter languages.
"""
const LANGUAGES = Set{String}()

"""
Supported file extensions for the languages.
"""
const FILE_EXTENSIONS = Dict{String, Vector{String}}()

"""
Query generation type mappings from ParSitter to tree-sitter.
"""
const DEFAULT_TYPE_MAPPINGS = Dict{String, Dict{String, String}}()

"""
Query generation type-related placeholder replacements.
"""
const DEFAULT_TYPE_REPLACEMENTS = Dict{String, Dict{String, String}}()

"""
String delimiters for different languages
"""
const STRING_DELIMS = Dict{String, String}()

"""
ParSitter Types for which query children are skipped i.e. whole sub-tree is captured.
"""
const SKIP_CHILDREN_TYPES = Dict{String, Vector{String}}()

"""
Language-related type replacement from: ParSitter capture type to tree-sitter type.
"""
const OVERRIDE_TYPES = Dict{String, Dict{String, String}}()

"""
`tree-sitter` node types whose content will be kept in ParSitter generated
queries and not replaced with the wildcard '*'.
"""
const KEEP_CONTENT_TS_TYPES = Dict{String, Vector{String}}()

"""
`tree-sitter` node types whose content will not be checked as to whether
it makes the subject of a query replacement. This is useful for example
when the source code is a simple comment. In this case, `sources`, `source`
and other types have the same content as the `comment` node (i.e. the comment)..
"""
const SKIP_CONTENT_TS_TYPES = Dict{String, Vector{String}}()


"""
Reads the contents of `language_directory` and populates the constants:
 - `LANGUAGES`: lists ParSitter language names
 - `FILE_EXTENSIONS`: maps ParSitter language names to file extensions,
 - `DEFAULT_TYPE_REPLACEMENTS`: indicates language-specific values for types in query generation
 - `STRING_DELIMS`: indicates language-specific string delimiters
 - `SKIP_CHILDREN_TYPES`: indicates which specific ParSitter types' have their sub-trees ignored in matching
 - `OVERRIDE_TYPES`: replacement mapping for the tree-sitter types of generated query nodes
 - `KEEP_CONTENT_TS_TYPES`: tree-sitter types whose content is kept in the query as it needs to match
 - `SKIP_CONTENT_TS_TYPES`: tree-sitter node types whose content is ignored in query generation
"""
function populate!(
        language_map,
        all_file_extensions,
        default_type_mappings,
        default_type_replacements,
        string_delims,
        skip_children_types,
        override_types,
        keep_content_ts_types,
        skip_content_ts_types;
        language_directory = ""
    )

    @assert ispath(language_directory) "No directory @$language_directory"

    for (root, _, files) in walkdir(language_directory)
        for file in files
            full_file = joinpath(language_directory, file)
            try
                # Read file
                contents = open(full_file, "r") do io
                    TOML.parse(io)
                end
                # Read file contents into variables
                is_enabled = get(contents, "enabled", false)
                _parsitter_name = get(contents, "parsitter-name", nothing)
                _file_extensions = get(contents, "file-extensions", nothing)
                _type_mappings = get(contents, "type-mappings", nothing)
                _type_replacements = get(contents, "type-replacements", nothing)
                _string_delims = get(contents, "string-delim", nothing)
                _skip_children_types = get(contents, "skip-children-types", nothing)
                _override_types = get(contents, "override-types", nothing)
                _keep_content_ts_types = get(contents, "keep-content-ts-types", nothing)
                _skip_content_ts_types = get(contents, "skip-content-ts-types", nothing)
                # Checks of the fields presence
                @assert !isnothing(_parsitter_name) "Missing \"parsitter-name\" field @$file"
                @assert !isnothing(_file_extensions) "Missing \"file-extensions\" field @$file"
                @assert !isnothing(_type_mappings) "Missing \"type-mappings\" field @$file"
                @assert !isnothing(_type_replacements) "Missing \"type-replacements\" field @$file"
                @assert !isnothing(_string_delims) "Missing \"string-delim\" field @$file"
                @assert !isnothing(_skip_children_types) "Missing \"skip-children-types\" field @$file"
                @assert !isnothing(_override_types) "Missing \"override-types\" field @$file"
                @assert !isnothing(_keep_content_ts_types) "Missing \"keep-content-ts-types\" field @$file"
                @assert !isnothing(_skip_content_ts_types) "Missing \"skip-content-ts-types\" field @$file"
                # Checks of the fields values
                @assert !isempty(_file_extensions) "Empty\"file-extensions\" value @$file"
                @assert !isempty(_type_mappings) "Empty \"type-mappings\" value @$file"
                @assert !isempty(_type_replacements) "Empty \"type-replacements\" value @$file"
                # Fill in the globals
                if is_enabled
                    push!(language_map, _parsitter_name)
                    push!(all_file_extensions, _parsitter_name => _file_extensions)
                    push!(default_type_mappings, _parsitter_name => _type_mappings)
                    push!(default_type_replacements, _parsitter_name => _type_replacements)
                    push!(string_delims, _parsitter_name => _string_delims)
                    push!(skip_children_types, _parsitter_name => _skip_children_types)
                    push!(override_types, _parsitter_name => _override_types)
                    push!(keep_content_ts_types, _parsitter_name => _keep_content_ts_types)
                    push!(skip_content_ts_types, _parsitter_name => _skip_content_ts_types)
                end
            catch e
                @warn "Could not parse language file @$full_file\n$e"
            end
        end
    end

    return
end

# Tree pruning methods
"""
    prune!(node, value; nodevalue_function = AbstractTrees.nodevalue)

Recursively prunes an AbstractTrees.jl-compatible tree (in-place) rooted at `node`.
Pruning rule (applied at every level): after recursively pruning all child subtrees,
remove any direct child whose subtree contains `value` in any of its nodes
(including the child node itself). `value` is the input parameter (e.g. call
as `prune!(root, nodevalue(root))` to prune duplicates of the root value).
Assumes `AbstractTrees.children(node)` returns a mutable `Vector`, standard for most
custom `Node` types. A custom function `nodevalue_function` can be applied to
each node to extract its value for the comparison with `value`.
"""
function prune!(node, value; nodevalue_function = AbstractTrees.nodevalue)
    # 1. Recursively prune deeper levels first (bottom-up)
    for child in AbstractTrees.children(node)
        prune!(child, value; nodevalue_function)
    end

    # 2. Remove any child whose (now-pruned) subtree still contains the value
    return filter!(AbstractTrees.children(node)) do child
        !subtree_contains(child, value; nodevalue_function)
    end
end

# Small recursive helper used by prune!
function subtree_contains(node, value; nodevalue_function = AbstractTrees.nodevalue)
    return nodevalue_function(node) == value ||
        any(subtree_contains(c, value; nodevalue_function) for c in AbstractTrees.children(node))
end

"""
    prune_from_root(tree, nlevels, level=0, quickbreak=true)

Prunes `nlevels` from starting from the tree root. If `quickbreak` is true,
the pruning stops at the first node with more than one child, even if
less than `nlevels` were removed trom the tree. It can return:
 - `nothing` if the tree's depth is smaller than `nlevels`
 - a single node is there is one sub-tree of depth larger than `nlevels`
 - a vector of nodes whose original depth is larger than `nlevels`
```
julia> using ParSitter, AbstractTrees
       t = build_tq_tree((1,(2,(3,4,(5,6)))))
       p = ParSitter.prune_from_root(t, 3, 0, true)
       p2 = ParSitter.prune_from_root(t, 3, 0, false)
       print_tree(p);
       println("-----")
       [print_tree(pi) for pi in p2];
3
├─ 4
└─ 5
   └─ 6
-----
4
5
└─ 6
"""

function prune_from_root(tree, nlevels, level = 0, quickbreak = true)
    ch = children(tree)
    if level < nlevels
        isempty(ch) && return nothing
        quickbreak && length(ch) > 1 && return tree
        trees = [
            prune_from_root(c, nlevels, level + 1, quickbreak)
                for c in ch
        ]
        filter!(!isnothing, trees)
        if length(trees) == 0
            return nothing
        elseif length(trees) == 1
            return only(trees)
        else
            return trees
        end
    else
        return tree
    end
end

# Fast version on replace(s, r"\s"+>"")
strip_space(s) = String(filter(!isspace, s))
