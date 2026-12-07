using EzXML
using AbstractTrees
using Combinatorics
using DataStructures
using AutoHashEquals

#const DEFAULT_CAPTURE_SYM = "♋"
const DEFAULT_CAPTURE_SYM = "@"

_strip_spaces(text; maxlen = 80) = begin
    _txt = replace(text, r"[\s]+" => " ")
    return first(_txt, maxlen)
end

# Merges two MultiDicts
_merge_captures!(md1::MultiDict{K, V}, md2::MultiDict{K, V}) where {K, V} = begin
    for (k, v2) in md2
        v1 = get(md1, k, V[])
        if !haskey(md1, k)
            for vi in v2
                push!(md1, k => vi)  # add all values from md2
            end
        else
            for vi in setdiff(v2, v1)  # add different values form md2
                push!(md1, k => vi)
            end
        end
    end
end

# AbstractTrees interface for tree-sitter generated XML ASTs
AbstractTrees.children(t::EzXML.Node) = collect(EzXML.eachelement(t));
AbstractTrees.nodevalue(t::EzXML.Node) = begin
    _name = if hasproperty(t, :name)
        t.name
    else
        @error "Could not extract property :name from EzXML node"
    end
    _hash = if hasproperty(t, :ptr)
        "0x" * string(hash(t.ptr); base = 16)
    else
        @error "Could not extract property :ptr from EzXML node"
    end
    _row = if haskey(t, "srow") && haskey(t, "erow")
        "$(t["srow"]):$(t["erow"])"
    else
        @debug "Could not extract keys :srow and/or :erow from EzXML node"
        "-1:-1"
    end
    _col = if haskey(t, "scol") && haskey(t, "ecol")
        "$(t["scol"]):$(t["ecol"])"
    else
        @debug "Could not extract properties :scol and/or :ecol from EzXML node"
        "-1:-1"
    end
    _content = if hasproperty(t, :content)
        _strip_spaces(t.content) |> x -> ifelse(length(x) >= 20, first(x, 20) * "...", x)
    else
        ""
    end
    return (_name, _hash, (row = _row, col = _col), _content)
end
AbstractTrees.parent(t::EzXML.Node) = t.parentnode
AbstractTrees.nextsibling(t::EzXML.Node) = EzXML.nextelement(t)
AbstractTrees.prevsibling(t::EzXML.Node) = EzXML.prevelement(t)


# AbstractTrees interface for Tuple-based S-expressions (query trees)
"""
	TreeQueryNode(value::String, type:Union{Nothing, String})

Structure used for holding values and types for query nodes
generated from tree-sitter parsed code.
"""
@auto_hash_equals struct TreeQueryNode
    value::String
    type::Union{Nothing, String}  # tree-sitter node types
end

_query_node_value(node::Any) = node
_query_node_value(node::TreeQueryNode) = node.value

_query_node_type(node::Any) = nothing
_query_node_type(node::TreeQueryNode) = node.type


"""
	TreeQueryExpr{T}(head::T, children::Vector{TreeQueryExpr})

Structure used for the `AbstractTrees` interface. It allows to use
Tuple-based S-expressions as query trees. ::T is the type of value
used for the head as well as children. Usually, nodes are `::String`s.
"""
@auto_hash_equals struct TreeQueryExpr{T}
    head::T
    children::Vector{TreeQueryExpr}
end

Base.show(io::IO, e::TreeQueryExpr{T}) where {T} = begin
    n = length(e.children)
    print(io, "TreeQueryExpr{$T}($(e.head), $n children)")
end


AbstractTrees.nodevalue(se::TreeQueryExpr) = _query_node_value(se.head)
AbstractTrees.nodevalue(se::TreeQueryExpr{TreeQueryNode}) = _query_node_value(se.head), _query_node_type(se.head)
AbstractTrees.children(se::TreeQueryExpr) = se.children

"""
    build_tq_tree(t::Tuple)

Build a tree query expression tree out of tuples or scalars. It uses
S-expression semantics: the first element is the head of the expression,
the rest are children.
"""
build_tq_tree(v::T) where {T} = TreeQueryExpr(v, TreeQueryExpr[])  # scalar case
build_tq_tree(t::TreeQueryExpr) = t
build_tq_tree(t::Tuple) = begin
    if length(t) == 1
        return TreeQueryExpr(t[1], TreeQueryExpr[])
    elseif length(t) > 1
        return TreeQueryExpr(t[1], TreeQueryExpr[build_tq_tree(ti) for ti in t[2:end]])
    else
        throw(ArgumentError("Input tuple is empty"))
    end
end

"""
Convert a generic Tuple tree structure `t::Tuple` to a `TreeQueryExpr`.
By default it uses AbstractTrees.jl semantics: the value of a node is all of the subtree.
The node value is returned by `nodevalue` and children of the node returned by `children`.
"""
Base.convert(
    ::Type{TreeQueryExpr},
    t::T;
    nodevalue = AbstractTrees.nodevalue,
    children = AbstractTrees.children
) where {T <: Tuple} = _convert_to_tq_expr(t; nodevalue, children)

"""
Base conversion method to `TreeQueryExpr`: it converts any value to a tree query expression. Supports passing
`nodevalue` and `children` for custom node processing semantics. It is more generic than `build_tq_tree` which
is intended to work only with `Tuple` inputs.
"""
_convert_to_tq_expr(x::T; nodevalue = AbstractTrees.nodevalue, children = AbstractTrees.children) where {T} = begin
    c = children(x)
    if length(c) > 0
        return TreeQueryExpr(nodevalue(x), TreeQueryExpr[_convert_to_tq_expr(ci; nodevalue, children) for ci in c])
    else # length(c) == 0
        return TreeQueryExpr(nodevalue(x), TreeQueryExpr[])
    end
end

"""
Convert from `TreeQueryExpr` to `TreeQueryExpr`: returns input.
"""
Base.convert(::Type{TreeQueryExpr}, x::TreeQueryExpr) = x

"""
Convert from a tree-like object to a Tuple.
"""
Base.convert(
    ::Type{Tuple},
    t::T;
    nodevalue = AbstractTrees.nodevalue,
    children = AbstractTrees.children
) where {T <: TreeQueryExpr} = begin
    _destructure(t) = ifelse(length(t) == 1, first(t), t)
    c = children(t)
    if length(c) > 1
        return (nodevalue(t), [_destructure(Base.convert(Tuple, ci; nodevalue, children)) for ci in c]...)
    elseif length(c) == 1
        return (nodevalue(t), Base.convert(Tuple, only(c); nodevalue, children))
    else # length(c) == 0
        return (nodevalue(t),)
    end
end

Base.convert(::Type{Tuple}, t::T) where {T <: Tuple} = t  # Fix from Aqua.jl


"""
Checks that a query tree does not contain duplicate capture keys.
"""
function check_tq_tree(tree::TreeQueryExpr; is_capture_node = is_capture_node)
    # use `is_capture_node = n->is_capture_node(n, capture_sym="ϵ")` to support custom capture-symbols
    captures = []
    for n in PreOrderDFS(tree)
        cpn = is_capture_node(n)
        cpn.is_match && push!(captures, (cpn.capture_key, _query_node_type(n.head)))
    end
    unique_captures = unique(captures)
    if length(captures) != length(unique_captures)
        throw(ErrorException("Found non-unique capture keys in query"))
    end
    return nothing
end

check_tq_tree(::Nothing; is_capture_node = is_capture_node) = throw(ErrorException("Query tree should be a tree, not `nothing`"))

"""
    build_xml_tree(xmlstring::String)

Builds an XML tree out of the XML output from tree-sitter.
Internally, calls `EzXML.parsexml`.
"""
function build_xml_tree(xmlstring::String)
    return EzXML.parsexml(xmlstring)
end

"""
    build_xml_tree(parse_output::ParseResult)

Builds an XML tree out of the parsing results contained in a `::ParseResult` object.
"""
build_xml_tree(parse_output::ParseResult) = build_xml_tree(parse_output.parsed)

"""
    parse_code_to_xml_tree(code::String, language::String)

Parse code using tree-sitter and return the XML tree representation.
"""
function parse_code_to_xml_tree(code::String, language::String)
    _output = ParSitter.parse(ParSitter.Code(code), language; escape_chars = false, print_code = false)
    xmltree = ParSitter.build_xml_tree(_output)
    return xmltree
end

"""
    is_capture_node(n; capture_sym=DEFAULT_CAPTURE_SYM)

Function that checks whether a node is a 'capture node' i.e. value of the form "match@capture_key"
and returns a `NamedTuple` with the result and the capture key string
```
julia> ParSitter.is_capture_node("value@capture_key")
(is_match = true, capture_key = "capture_key")

julia> ParSitter.is_capture_node("value@capture_key", capture_sym="@@")
(is_match = false, capture_key = "")
```
"""
function is_capture_node(n::AbstractString; capture_sym = DEFAULT_CAPTURE_SYM)
    if occursin(capture_sym, n)
        parts = split(n, capture_sym)
        return (is_match = true, capture_key = string(parts[end]))
    end
    return (is_match = false, capture_key = "")
end

is_capture_node(n::TreeQueryExpr{<:AbstractString}; capture_sym = DEFAULT_CAPTURE_SYM) =
    is_capture_node(n.head; capture_sym)

is_capture_node(n::TreeQueryExpr{TreeQueryNode}; capture_sym = DEFAULT_CAPTURE_SYM) =
    is_capture_node(_query_node_value(n.head); capture_sym)

is_capture_node(n; capture_sym = DEFAULT_CAPTURE_SYM) = (is_match = false, capture_key = "")

"""
    function match_tree(target_tree,
                        query_tree;
                        match_cache=Dict(),
                        captured_symbols=MultiDict(),
                        match_type=:strict,
                        is_capture_node=is_capture_node,
                        target_tree_nodevalue=AbstractTrees.nodevalue,
                        query_tree_nodevalue=AbstractTrees.nodevalue,
                        capture_function=AbstractTrees.nodevalue,
                        node_comparison_yields_true=(args...)->false,
                        node_equality_function = Base.isequal)

Function that matches a `query_tree` to a `target_tree`.
It returns a `Tuple{Bool, MultiDict, TreeQueryExpr}` containing:
 • the result of the match
 • any captured values
 • the target tree

To capture a value, the function `is_capture_node` must return `true` for a given query node.
One example is using query nodes of  the form `"nodevalue@capture_variable"`. In the matching
process, the query and target node values are extracted using `query_tree_nodevalue` and
`target_tree_nodevalue` respectively and compared. If they match, the `target_tree` node value
is captured by applying `capture_function` to the node and stored as
`MultiDict("capture_variable"=>captured_target_node_value))`.

The `match_type` argument, for
 • `:strict` values will require trees to have the same order and at least the same number
 of leafs/sub-trees as the query tree.
 • `:nonstrict` matching allows for additional leaves and sub-trees of the target tree; when
 matching, all permutations possible of query tree length will be used to match the query.
 • `:speculative` matching will stop after the first match for each sub-tree/leaf.

Tree comparisons are also hashed and the result as well as captured symbols are stored
in `match_cache` for quick retrieval.

Specification of the node equality function can be done  through the `node_equality_function`
keyword argument; default is `Base.isequal`.
"""
function match_tree(
        target_tree,
        query_tree;
        match_cache = Dict(),
        captured_symbols = MultiDict(),
        match_type = :strict,
        is_capture_node = is_capture_node,
        target_tree_nodevalue = AbstractTrees.nodevalue,
        query_tree_nodevalue = AbstractTrees.nodevalue,
        capture_function = AbstractTrees.nodevalue,
        node_comparison_yields_true = (args...) -> false,
        node_equality_function = Base.isequal
    )
    # Checks
    if match_type ∉ [:strict, :nonstrict, :speculative]
        throw(ArgumentError("Unknown match type. Supported: ':strict', ':nonstrict', ':speculative'"))
    end

    # Initializations
    c1 = children(target_tree)
    c2 = children(query_tree)
    n1 = target_tree_nodevalue(target_tree)
    n2 = query_tree_nodevalue(query_tree)
    is_capture_node_q, capture_key = is_capture_node(query_tree)
    is_capture_node_t, _ = is_capture_node(target_tree)

    # Checks whether node values match or, we have a capture node with a capture condition
    found::Bool = node_equality_function(n1, n2) ||
        node_comparison_yields_true(target_tree, query_tree)

    # Check hashes, return if found
    _hash = hash((objectid(target_tree), objectid(query_tree), match_type))
    if _hash in keys(match_cache)
        return match_cache[_hash]..., target_tree
    end

    # Start recursion
    if length(c1) == length(c2) == 0
        if is_capture_node_q
            if is_capture_node_t
                @warn "Illegal use of a capture node in the target tree, found at node $target_tree"
            else
                # Add captured symbols only if node values match or the node comparison
                # function yields a true value (i.e. for a global capture symbol or similar)
                found && push!(captured_symbols, capture_key => capture_function(target_tree))
            end
        end
        push!(match_cache, _hash => (found, captured_symbols))
        return found, captured_symbols, target_tree
    elseif length(c1) >= length(c2) && treeheight(c1) >= treeheight(c2)
        if is_capture_node_q
            if is_capture_node_t
                @warn "Illegal use of a capture node in the target tree, found at node $target_tree"
            else
                found && push!(captured_symbols, capture_key => capture_function(target_tree))
            end
        end
        if match_type ∈ (:strict, :nonstrict)
            subtrees_found = Bool[]
            _match_cache = Dict()
            c1_candidate_idxs = if match_type == :strict
                combinations(1:length(c1), length(c2))  # :strict branch (uses strict order of target subtrees)
            else
                permutations(1:length(c1), length(c2))   # :nonstrict branch (no order of target subtrees)
            end
            for idxs in c1_candidate_idxs
                subtree_results = [
                    match_tree(
                            t, q;
                            match_cache = _match_cache,
                            captured_symbols = MultiDict(),
                            match_type,
                            is_capture_node,
                            target_tree_nodevalue,
                            query_tree_nodevalue,
                            capture_function,
                            node_comparison_yields_true,
                            node_equality_function
                        )
                        for (t, q) in zip(c1[idxs], c2)
                ]
                # All sub-trees of a specific permutation must match
                _found = all(first, subtree_results)
                if _found
                    for (_, subtree_captures, _) in subtree_results
                        _merge_captures!(captured_symbols, subtree_captures)  # add matched symbols
                    end
                end
                push!(subtrees_found, _found)  # store whether sub-tree permutation was found
            end
            # Resolve matching:
            # - any of the matched sub-trees (from permutations will do)
            # - logical AND is used to transmit finding recursively upwards
            found &= any(subtrees_found)
        elseif match_type == :speculative
            # Speculative matching: returns first match found.
            # The search compares query nodes permutations against the target tree;
            # the target tree is searched linearly and the search stops
            # after the first match.
            _match_cache = Dict()
            subtrees_found = Bool[]
            lenc2 = length(c2)
            # search over all query nodes permutations
            for idxs in permutations(1:length(c2))
                c2_permutation = c2[idxs]
                capture_vector = MultiDict[]        # accumulates captures
                found_vector = Bool[]
                qidx = 1
                # search linearly over target tree nodes
                for t in c1
                    if qidx > lenc2
                        break  # break if all query trees found
                    end
                    _found, subtree_captures, _ = match_tree(
                        t, c2_permutation[qidx];
                        match_cache = _match_cache,
                        captured_symbols = MultiDict(),
                        match_type = :speculative,
                        is_capture_node,
                        target_tree_nodevalue,
                        query_tree_nodevalue,
                        capture_function,
                        node_comparison_yields_true,
                        node_equality_function
                    )
                    push!(found_vector, _found)
                    push!(capture_vector, subtree_captures)
                    if _found
                        qidx += 1
                    end
                end
                if qidx > lenc2
                    for (_found, _capture) in zip(found_vector, capture_vector)
                        if _found
                            _merge_captures!(captured_symbols, _capture)  # merge captures only if whole subtree matched
                        end
                    end
                    push!(subtrees_found, true)
                    break
                else
                    push!(subtrees_found, false)
                end
            end
            found &= any(subtrees_found)
        else
            return false, captured_symbols, target_tree
        end
        push!(match_cache, _hash => (found, captured_symbols))
        return found, captured_symbols, target_tree
    else
        push!(match_cache, _hash => (false, captured_symbols))
        return false, captured_symbols, target_tree
    end
end


"""
Query a tree with another tree. This will match the `query_tree`
with all sub-trees of `target_tree`. Both trees should support the
`AbstractTrees` interface.
"""
function query(
        target_tree,
        query_tree;
        match_type = :strict,
        match_cache = Dict(),
        is_capture_node = is_capture_node,
        target_tree_nodevalue = AbstractTrees.nodevalue,
        query_tree_nodevalue = AbstractTrees.nodevalue,
        capture_function = AbstractTrees.nodevalue,
        node_comparison_yields_true = (args...) -> false,
        node_equality_function = Base.isequal
    )
    # Checks
    if match_type ∉ [:strict, :nonstrict, :speculative]
        throw(ArgumentError("Unknown match type. Supported: ':strict', ':nonstrict', ':speculative'"))
    end
    check_tq_tree(query_tree; is_capture_node)
    # Traverse & match
    matches = []
    for tn in PreOrderDFS(target_tree)
        m = match_tree(
            tn,
            query_tree;
            match_type,
            match_cache,
            is_capture_node,
            target_tree_nodevalue,
            query_tree_nodevalue,
            capture_function,
            node_comparison_yields_true,
            node_equality_function,
        )
        push!(matches, m)
    end
    return matches
end


"""
Function that returns captured values from a query. If the key does not
exist `nothing` is returned. Every value stored under `key` is returned:
`:strict` and `:nonstrict` matching can record more than one value for one key.
"""
get_capture(qr::AbstractVector, key) = begin
    qrf = filter(first, qr)  # get only matched queries
    result = []
    for qri in qrf
        r = get_capture(qri, key)
        r === nothing && continue
        # Several values from one match come back as a vector. A captured
        # string is not an AbstractVector of captures.
        if r isa AbstractVector
            append!(result, r)
        else
            push!(result, r)
        end
    end
    return isempty(result) ? nothing : result
end

get_capture(qr::Tuple, key) = begin
    _, captures, _ = qr
    values = get(captures, key, nothing)
    values === nothing && return nothing
    return length(values) == 1 ? first(values) : values
end
