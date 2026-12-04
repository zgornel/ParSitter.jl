import ParSitter: DEFAULT_CAPTURE_SYM

_capture_nodes(expr) = begin
    found = Tuple{String, String}[]
    for n in AbstractTrees.PreOrderDFS(expr)
        head = n.head
        head isa ParSitter.TreeQueryNode || continue
        startswith(head.value, "$DEFAULT_CAPTURE_SYM") && push!(found, (head.value, something(head.type, "")))
    end
    return found
end

_query_nodes(expr) = begin
    found = Tuple{String, String}[]
    for n in AbstractTrees.PreOrderDFS(expr)
        head = n.head
        head isa ParSitter.TreeQueryNode || continue
        push!(found, (head.value, something(head.type, "")))
    end
    return found
end

# The stand-in suffix must not survive as a literal constraint.
_no_literal_suffix(nodes) = !any(n -> occursin(r"_[A-Za-z0-9]{10}", n[1]), nodes)

@testset "QueryLanguage" begin
    @testset "query generation captures the deepest node only" begin
        query, _, _ = parse_code_snippet_to_query("{{x::IDENTIFIER}}", "python")
        @test _capture_nodes(query) == [("$(DEFAULT_CAPTURE_SYM)x", "identifier")]

        query, _, _ = parse_code_snippet_to_query("{{s::STRING}}", "python")
        @test _capture_nodes(query) == [("$(DEFAULT_CAPTURE_SYM)s", "string")]
    end

    @testset "unnamed multi-token placeholders become wildcards" begin
        cases = [
            ("{{::FUNCTION}}", "python", "function_definition", r"^def f_[A-Za-z0-9]{10}\(\): pass$"),
            ("{{::FUNCTION}}", "julia", "function_definition", r"^function f_[A-Za-z0-9]{10}\(\) end$"),
            ("{{::FUNCTION}}", "c", "function_definition", r"^void f_[A-Za-z0-9]{10}\(\) \{\}$"),
            ("{{::BLOCK}}", "python", "block", r"^# code_[A-Za-z0-9]{10} block$"),
            ("{{::EXPRESSION}}", "python", "expression_statement", r"^# some_[A-Za-z0-9]{10} expression$"),
        ]
        for (snippet, language, type_name, generated_pattern) in cases
            query, _, generated = parse_code_snippet_to_query(snippet, language)
            @test query !== nothing
            @test occursin(generated_pattern, generated)
            nodes = _query_nodes(query)
            @test any(n -> n == ("*", type_name), nodes)
            @test _no_literal_suffix(nodes)
            @test !any(n -> n[2] == "comment", nodes)
        end
    end
end
