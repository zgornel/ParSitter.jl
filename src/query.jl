using EzXML
using AbstractTrees
using Combinatorics
using DataStructures
using AutoHashEquals

#const DEFAULT_CAPTURE_SYM = "♋"
const DEFAULT_CAPTURE_SYM = "@"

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

"""
Extracts code location as a named tuple:
    `(row=start_row:end_row, col=start_col:end_col)`
from an EzXML node.
"""
code_location(t::EzXML.Node) = begin
    row = haskey(t, "srow") && haskey(t, "erow") ? t["srow"] * ":" * t["erow"] : "-1:-1"
    col = haskey(t, "scol") && haskey(t, "ecol") ? t["scol"] * ":" * t["ecol"] : "-1:-1"
    return (row = row, col = col)
end

# AbstractTrees interface for tree-sitter generated XML ASTs
AbstractTrees.children(t::EzXML.Node) = collect(EzXML.eachelement(t));
AbstractTrees.nodevalue(t::EzXML.Node) = begin
    _name = if hasproperty(t, :name)
        t.name
    else
        @error "Could not extract property :name from EzXML node"
        ""
    end
    _hash = if hasproperty(t, :ptr)
        "0x" * string(hash(t.ptr); base = 16)
    else
        @error "Could not extract property :ptr from EzXML node"
    end
    STR_LEN = 20  # printable content length
    _content = if hasproperty(t, :content)
        c = replace(t.content, r"\s+"=>" ")  # slow but useful for print_tree
        ifelse(length(c) >= STR_LEN, first(c, STR_LEN) * "...", c)
    else
        ""
    end
    return (_name, _hash, code_location(t), _content)
end

" Fast version of `nodevalue`"
function nodevalue_fast(t::EzXML.Node)
    return (t.name, t.content)
end

AbstractTrees.parent(t::EzXML.Node) = t.parentnode
AbstractTrees.nextsibling(t::EzXML.Node) = EzXML.nextelement(t)
AbstractTrees.prevsibling(t::EzXML.Node) = EzXML.prevelement(t)

# One query walks the same nodes many times. Remember children, heights, and
# node values for that walk so each node is prepared once.
struct _MatchMemo
    children::Dict{UInt, Any}
    height::Dict{UInt, Int}
    target_value::Dict{UInt, Any}
    query_value::Dict{UInt, Any}
end

_MatchMemo() = _MatchMemo(
    Dict{UInt, Any}(),
    Dict{UInt, Int}(),
    Dict{UInt, Any}(),
    Dict{UInt, Any}(),
)

function _memo_children(node, memo::_MatchMemo)
    id = objectid(node)
    haskey(memo.children, id) && return memo.children[id]
    ch = children(node)
    ch isa AbstractVector || (ch = collect(ch))
    memo.children[id] = ch
    return ch
end

function _memo_height(node, memo::_MatchMemo)
    id = objectid(node)
    haskey(memo.height, id) && return memo.height[id]
    ks = _memo_children(node, memo)
    h = isempty(ks) ? 0 : 1 + maximum(_memo_height(k, memo) for k in ks)
    memo.height[id] = h
    return h
end

function _memo_value(slot::Dict{UInt, Any}, node, f)
    id = objectid(node)
    haskey(slot, id) && return slot[id]
    value = f(node)
    slot[id] = value
    return value
end


# AbstractTrees interface for Tuple-based S-expressions (query trees)
"""
    TreeQueryNode(value::String, type::Union{Nothing, String})

Node of a query tree generated from tree-sitter. `value` is the text
the matcher compares, and `type` is the tree-sitter node type.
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
    parse_code_to_xml_tree(code::String, language::String; allow_errors=true)

Parse code using tree-sitter and return the XML tree representation.
"""
function parse_code_to_xml_tree(code::String, language::String; allow_errors=true)
    _output = ParSitter.parse(ParSitter.Code(code), language; escape_chars = false, print_code = false)
    if _output.has_errors && !allow_errors
        throw(ErrorException("Parsing encountered errors on code\n---\n$code"))
    end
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

Match `query_tree` to one node of `target_tree`. That node has to match before its
children are paired. The rest of the tree is left alone. Use [`query`](@ref) to try
every subtree.

Returns `(matched, captures, target_tree)`:
 • `matched` is `true` when the query matches this node
 • `captures` is a `MultiDict` of captured values
 • `target_tree` is the node that was compared

A query node captures when `is_capture_node` returns `(is_match = true, capture_key)`.
The default looks for `"value@name"` or `"@name"`. The compared values are
`target_tree_nodevalue(target)` and `query_tree_nodevalue(query)`, in that order.
`node_equality_function` receives those values and defaults to `Base.isequal`.
`node_comparison_yields_true` receives the nodes, also as `(target, query)`, and can
accept the node when the values differ. A capture stores `capture_function(target)`.

The target needs at least as many children as the query, and it has to be at least
as deep. Extra children are fine. `:strict` keeps child order and may skip earlier
siblings. `:nonstrict` and `:speculative` ignore order.

Every successful pairing is merged into `captures`. A value already stored under a
key is dropped, so each key holds the unique texts in the order they were first seen.
Lists under different keys stay independent, so you cannot zip them back into pairs.
 • `:strict` tries every order-preserving pairing.
 • `:nonstrict` tries every pairing, in any order.
 • `:speculative` keeps the first complete pairing.

The comparison and the captures are stored in `match_cache`. The key is the
`objectid` of the two nodes plus `match_type`. The node-value, equality, skip,
and capture functions are not part of the key. Reuse the dict only for another
call on the same node objects, with the same `match_type` and the same
functions. A newly built tree misses. Leave the argument unset and each search
starts with an empty cache. A hit returns the stored `MultiDict`, so changing
it changes the cache.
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
        node_equality_function = Base.isequal,
        _memo = nothing,
    )
    # Checks
    if match_type ∉ [:strict, :nonstrict, :speculative]
        throw(ArgumentError("Unknown match type. Supported: ':strict', ':nonstrict', ':speculative'"))
    end
    memo = _memo === nothing ? _MatchMemo() : _memo

    # Repeated pairs show up across assignments and across the nodes `query` visits.
    _hash = hash((objectid(target_tree), objectid(query_tree), match_type))
    if haskey(match_cache, _hash)
        return match_cache[_hash]..., target_tree
    end

    c1 = _memo_children(target_tree, memo)
    c2 = _memo_children(query_tree, memo)
    n1 = _memo_value(memo.target_value, target_tree, target_tree_nodevalue)
    n2 = _memo_value(memo.query_value, query_tree, query_tree_nodevalue)
    is_capture_node_q, capture_key = is_capture_node(query_tree)
    is_capture_node_t, _ = is_capture_node(target_tree)

    # Checks whether node values match or, we have a capture node with a capture condition
    found::Bool = node_equality_function(n1, n2) ||
        node_comparison_yields_true(target_tree, query_tree)

    # A failing root cannot be saved by its children. Skip that search.
    if !found
        match_cache[_hash] = (false, captured_symbols)
        return false, captured_symbols, target_tree
    end

    _child_call(target_node, query_node) = match_tree(
        target_node,
        query_node;
        match_cache,
        captured_symbols = MultiDict(),
        match_type,
        is_capture_node,
        target_tree_nodevalue,
        query_tree_nodevalue,
        capture_function,
        node_comparison_yields_true,
        node_equality_function,
        _memo = memo,
    )

    # Start recursion
    if length(c1) == length(c2) == 0
        if is_capture_node_q
            if is_capture_node_t
                @warn "Illegal use of a capture node in the target tree, found at node $target_tree"
            else
                # Add captured symbols only if node values match or the node comparison
                # function yields a true value (i.e. for a global capture symbol or similar)
                push!(captured_symbols, capture_key => capture_function(target_tree))
            end
        end
        match_cache[_hash] = (found, captured_symbols)
        return found, captured_symbols, target_tree
    elseif length(c1) >= length(c2) &&
            _memo_height(target_tree, memo) >= _memo_height(query_tree, memo)
        if is_capture_node_q
            if is_capture_node_t
                @warn "Illegal use of a capture node in the target tree, found at node $target_tree"
            else
                push!(captured_symbols, capture_key => capture_function(target_tree))
            end
        end
        n = length(c1)
        k = length(c2)
        if k == 0
            children_found = true
        elseif match_type == :speculative
            children_found = _speculative_children(
                c1, c2, _child_call, captured_symbols,
            )
        else
            # Every compatible assignment is still recorded, in lexicographic
            # index order, because each one can contribute captures.
            children_found = _assign_children!(
                c1, c2, captured_symbols, match_type == :strict, _child_call,
            )
        end
        found &= children_found
        match_cache[_hash] = (found, captured_symbols)
        return found, captured_symbols, target_tree
    else
        match_cache[_hash] = (false, captured_symbols)
        return false, captured_symbols, target_tree
    end
end

# Assign query children to target children. `:strict` keeps target order.
# Returns whether any full assignment matched.
function _assign_children!(c1, c2, captured_symbols, ordered::Bool, child_call)
    n = length(c1)
    k = length(c2)
    acc = Vector{Any}(undef, k)
    used = falses(n)

    function dfs(qi, start_i)
        if qi > k
            for caps in acc
                _merge_captures!(captured_symbols, caps)
            end
            return true
        end
        found_any = false
        if ordered
            last_i = n - (k - qi)
            for i in start_i:last_i
                ok, caps, _ = child_call(c1[i], c2[qi])
                ok || continue
                acc[qi] = caps
                found_any |= dfs(qi + 1, i + 1)
            end
        else
            for i in 1:n
                used[i] && continue
                ok, caps, _ = child_call(c1[i], c2[qi])
                ok || continue
                used[i] = true
                acc[qi] = caps
                found_any |= dfs(qi + 1, 1)
                used[i] = false
            end
        end
        return found_any
    end
    return dfs(1, 1)
end

# `:speculative` keeps the first greedy placement of one query order.
# If some query child matches no target child, no order can succeed.
function _speculative_children(c1, c2, child_call, captured_symbols)
    for qn in c2
        placed = false
        for tn in c1
            if first(child_call(tn, qn))
                placed = true
                break
            end
        end
        placed || return false
    end
    subtrees_found = Bool[]
    lenc2 = length(c2)
    for idxs in permutations(1:lenc2)
        c2_permutation = c2[idxs]
        capture_vector = MultiDict[]
        found_vector = Bool[]
        qidx = 1
        for t in c1
            qidx > lenc2 && break
            _found, subtree_captures, _ = child_call(t, c2_permutation[qidx])
            push!(found_vector, _found)
            push!(capture_vector, subtree_captures)
            _found && (qidx += 1)
        end
        if qidx > lenc2
            for (_found, _capture) in zip(found_vector, capture_vector)
                _found && _merge_captures!(captured_symbols, _capture)
            end
            push!(subtrees_found, true)
            break
        else
            push!(subtrees_found, false)
        end
    end
    return any(subtrees_found)
end


"""
    query(target_tree, query_tree; match_type=:strict, kwargs...)

Match `query_tree` against `target_tree` and every subtree, in preorder.
Both trees need the AbstractTrees interface.

Returns a vector of `(matched, captures, node)` tuples, one per visited node.
`matched` is `false` when that node does not match. [`get_capture`](@ref) keeps
the matches and drops the rest.

Captures from the pairings of one node are merged as in [`match_tree`](@ref):
each key holds unique values. [`get_capture`](@ref) then concatenates those
lists across the nodes that matched, and it keeps a text that shows up again
on a later node.

`match_type` is `:strict`, `:nonstrict`, or `:speculative`. The other keyword
arguments are the same as for [`match_tree`](@ref). One call uses one
`match_cache` and does not keep it. See [`match_tree`](@ref) before you pass
a cache in again. A query with two captures of the same name throws
`ErrorException` before matching starts.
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
        node_equality_function = Base.isequal,
        _memo = nothing,
    )
    # Checks
    if match_type ∉ [:strict, :nonstrict, :speculative]
        throw(ArgumentError("Unknown match type. Supported: ':strict', ':nonstrict', ':speculative'"))
    end
    check_tq_tree(query_tree; is_capture_node)
    memo = _memo === nothing ? _MatchMemo() : _memo
    # Heap stack, preorder. The same child objects are reused by match_tree,
    # so cached node values survive from parent assignments to later visits.
    matches = []
    stack = Any[target_tree]
    while !isempty(stack)
        tn = pop!(stack)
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
            _memo = memo,
        )
        push!(matches, m)
        kids = _memo_children(tn, memo)
        for i in length(kids):-1:1
            push!(stack, kids[i])
        end
    end
    return matches
end


"""
    get_capture(result, key)

Read the values stored under `key`. Returns `nothing` when `key` is absent.

On a [`match_tree`](@ref) triple, one stored value comes back as that value
and several come back as a vector. On a [`query`](@ref) result, every match
contributes to one vector, including when a single node matched. `:strict`
and `:nonstrict` can store more than one distinct value under the same key.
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
