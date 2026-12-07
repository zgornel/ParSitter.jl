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

@testset "QueryLanguage" begin
    @testset "query generation captures the deepest node only" begin
        query, _, _ = parse_code_snippet_to_query("{{x::IDENTIFIER}}", "python")
        @test _capture_nodes(query) == [("$(DEFAULT_CAPTURE_SYM)x", "identifier")]

        query, _, _ = parse_code_snippet_to_query("{{s::STRING}}", "python")
        @test _capture_nodes(query) == [("$(DEFAULT_CAPTURE_SYM)s", "string")]
    end

    @testset "unnamed multi-token placeholders become wildcards" begin
        cases = [
            ("{{::FUNCTION}}", "python", "function_definition"),
            ("{{::FUNCTION}}", "julia", "function_definition"),
            ("{{::FUNCTION}}", "c", "function_definition"),
            ("def foo():{{::BLOCK}}", "python", "block"),
            ("{{::EXPRESSION}}", "python", "expression_statement"),
        ]
        for (snippet, language, type_name) in cases
            query, _, generated = parse_code_snippet_to_query(snippet, language)
            @test query !== nothing
            nodes = _query_nodes(query)
            @test any(n -> n == ("*", type_name), nodes)
            @test !any(n -> n[2] == "comment", nodes)
        end
    end

    @testset "basic captures, multiple languages" begin
        # Helpers for parsed code (XML trees)
        P = ParSitter
        tnv(n) = (replace(n.content, r"\s" => ""), n.name)                      # target node: (text, type)
        qnv(n) = (
            P.is_capture_node(n).is_match ? string(split(n.head.value, ParSitter.DEFAULT_CAPTURE_SYM)[1]) : n.head.value,
            strip.(split(n.head.type, "|")),
        )                                                    # query node: (value, type)
        wild(t, q) = ((P.is_capture_node(q).is_match && isempty(first(qnv(q)))) || first(qnv(q)) == "*") &&
            tnv(t)[2] in qnv(q)[2]                                       # wildcard, same type
        nodeeq(t, q) = t[1] == q[1] && t[2] in q[2]
        KW = (
            target_tree_nodevalue = tnv, query_tree_nodevalue = qnv,
            capture_function = n -> replace(n.content, r"\s" => ""),
            node_comparison_yields_true = wild, node_equality_function = nodeeq,
        )

        # Build a query from a snippet, parse `code`, return only the matches
        function run_snippet(lang, snippet, code; match_type = :strict)
            q, sm, _c = parse_code_snippet_to_query(snippet, lang; custom_replacements = Dict("code" => "foo"))
            target = build_xml_tree(P.parse(P.Code(code), lang)).root
            return filter(first, query(target, q; match_type, KW...)), target, q, sm, _c
        end
        simple_capture_test_data = [
            ("python", "x = {{n::NUMBER}}", "x = 5\n", (true, "n", "5")),
            ("python", "x = {{n::NUMBER}}", "x = 5.5\n", (true, "n", "5.5")),
            ("python", "x = {{b::BOOLEAN}}", "x = True\n", (true, "b", "True")),
            ("python", "x = {{::BOOLEAN}}", "x = False\n", (true, nothing, nothing)),
            ("python", "x = {{s::STRING}}", "x = ''\n", (true, "s", "''")),
            ("r", "x <- {{f::R_FORMULA}}", "x <- y ~ a + b\n", (true, "f", "y~a+b")),
            ("python", "def f():\n    {{::BLOCK}}", "def f():\n    g(1)\n    h(2)\n", (true, nothing, nothing)),
            ("c", "{{::TYPE}} x;", "float x;\n", (true, nothing, nothing)),
            ("python", "def f():\n    {{e::EXPRESSION}}", "def f():\n    g(1)\n", (true, "e", "g(1)")),
            ("python", "x={{code}}", "x=bar", (false, nothing, nothing)),
            ("python", "def f{{p::PARAMETERS}}: {{::EXPRESSION}}", "def f(a=1,b):\n    g(1)\n", (true, "p", "(a=1,b)")),
            ("python", "f{{args::ARGUMENT_LIST}}", "f(\"a\", \"aaa\")", (true, "args", "(\"a\",\"aaa\")")),
            ("python", "f({{s::STRING}})", "f(\"a\", \"aaa\")", (true, "s", Any["\"a\"", "\"aaa\""])),
            ("python", "f({{s::STRING}})", "f(\"a\")", (true, "s", "\"a\"")),
        ]

        for (language, code_snippet, target_code, (expected_match, capture, expected_capture)) in simple_capture_test_data
            result, _, _, _, _ = run_snippet(language, code_snippet, target_code)
            _match = isempty(result) ? false : first(first(result))
            @test _match == expected_match
            if capture !== nothing
                @test get_capture(first(result), capture) == expected_capture
            end
        end
    end
end
