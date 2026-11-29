_capture_nodes(expr) = begin
    found = Tuple{String, String}[]
    for n in AbstractTrees.PreOrderDFS(expr)
        head = n.head
        head isa ParSitter.TreeQueryNode || continue
        startswith(head.value, "@") && push!(found, (head.value, something(head.type, "")))
    end
    return found
end

@testset "query generation captures the deepest node only" begin
    query, _, _ = parse_code_snippet_to_query("{{x::IDENTIFIER}}", "python")
    @test _capture_nodes(query) == [("@x", "identifier")]

    query, _, _ = parse_code_snippet_to_query("{{s::STRING}}", "python")
    @test _capture_nodes(query) == [("@s", "string")]
end
