import ParSitter: DEFAULT_CAPTURE_SYM, strip_space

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
        tnv(n) = (strip_space(n.content), n.name)                      # target node: (text, type)
        qnv(n) = (
            P.is_capture_node(n).is_match ? string(split(n.head.value, ParSitter.DEFAULT_CAPTURE_SYM)[1]) : n.head.value,
            strip.(split(n.head.type, "|")),
        )                                                    # query node: (value, type)
        wild(t, q) = ((P.is_capture_node(q).is_match && isempty(first(qnv(q)))) || first(qnv(q)) == "*") &&
            tnv(t)[2] in qnv(q)[2]                                       # wildcard, same type
        nodeeq(t, q) = t[1] == q[1] && t[2] in q[2]
        KW = (
            target_tree_nodevalue = tnv, query_tree_nodevalue = qnv,
            capture_function = n -> strip_space(n.content),
            node_comparison_yields_true = wild, node_equality_function = nodeeq,
        )

        # Build a query from a snippet, parse `code`, return only the matches
        function run_snippet(lang, snippet, code; match_type = :strict, tree_levels_to_prune=3)
            q, sm, _c = parse_code_snippet_to_query(snippet, lang;
                        custom_replacements = Dict("code" => "foo"), tree_levels_to_prune)
            target = build_xml_tree(P.parse(P.Code(code), lang)).root
            return filter(first, query(target, q; match_type, KW...)), target, q, sm, _c
        end
        simple_capture_test_data = [
            ("python", 3, "x = {{n::NUMBER}}", "x = 5\n", (true, "n", "5")),
            ("python", 3, "x = {{n::NUMBER}}", "x = 5.5\n", (true, "n", "5.5")),
            ("python", 3, "x = {{b::BOOLEAN}}", "x = True\n", (true, "b", "True")),
            ("python", 3, "x = {{::BOOLEAN}}", "x = False\n", (true, nothing, nothing)),
            ("python", 3, "x = {{s::STRING}}", "x = ''\n", (true, "s", "''")),
            ("r", 3, "x <- {{f::R_FORMULA}}", "x <- y ~ a + b\n", (true, "f", "y~a+b")),
            ("python", 3, "def f():\n    {{::BLOCK}}", "def f():\n    g(1)\n    h(2)\n", (true, nothing, nothing)),
            ("c", 3, "{{::TYPE}} x;", "float x;\n", (true, nothing, nothing)),
            ("python", 3, "def f():\n    {{e::EXPRESSION}}", "def f():\n    g(1)\n", (true, "e", "g(1)")),
            ("python", 3, "x={{code}}", "x=bar", (false, nothing, nothing)),
            ("python", 3, "def f{{p::PARAMETERS}}: {{::EXPRESSION}}", "def f(a=1,b):\n    g(1)\n", (true, "p", "(a=1,b)")),
            ("python", 3, "f{{args::ARGUMENT_LIST}}", "f(\"a\", \"aaa\")", (true, "args", "(\"a\",\"aaa\")")),
            ("python", 3, "f({{s::STRING}})", "f(\"a\", \"aaa\")", (true, "s", Any["\"a\"", "\"aaa\""])),
            ("python", 3, "f({{s::STRING}})", "f(\"a\")", (true, "s", "\"a\"")),
            ("python", 3, "{{::IDENTIFIER}} = f()\n{{::IDENTIFIER}} = g()", "a = f()\nb = g()\n", (true, nothing, nothing)),  # check a bug in placeholder replacement
            ("python", 3, "f({{x::IDENTIFIER}})", "f(a)\n", (true, "x", "a")),
            ("python", 3, "f({{x::IDENTIFIER}})", "y = f(a)\n", (false, nothing, nothing)),
            ("python", 4, "f({{x::IDENTIFIER}})", "y = f(a)\n", (true, "x", "a")),  # query generation prunes also top `expression_statement` node (mismatched with `assignment` node from target)
            ("python", 3, "f({{x::IDENTIFIER}})", "def g():\n    return f(a)\n", (false, nothing, nothing)),
            ("python", 4, "f({{x::IDENTIFIER}})", "def g():\n    return f(a)\n", (true, "x", "a")), # query generation prunes top `expression_statement` node (mismatch with `return_statement` node from target)
            ("c", 3, "f({{x::IDENTIFIER}});", "int y = f(a);\n", (false, nothing, nothing)),
            ("c", 4, "f({{x::IDENTIFIER}});", "int y = f(a);\n", (true, "x", "a")), # query generation prunes also top `expression_statement` node (mismatched with `init_declarator` node from target)
            ("r", 3, "f({{x::IDENTIFIER}})", "y <- f(a)\n", (true, "x", "a")),
            ("python", 3, "{{f::FUNCTION}}", "def foo(a, b):a,b", (true, "f", "deffoo(a,b):a,b")),
            ("r", 3, "{{f::FUNCTION}}", "g <- function(x){ x }", (true, "f", "function(x){x}")),
            ("c", 3, "int y={{c::CHAR}}", "int y='a'", (true, "c", "'a'")),
            ("julia", 3, "y = {{s::SYMBOL}}", "y=:a", (true, "s", ":a")),
            ("julia", 3, "{{c::COMMENT}}", "# comment", (true, "c", "#comment")),
            ("julia", 3, "y = {{b::BOOLEAN}}", "y=true", (true, "b", "true")),
            ("julia", 3, "f{{a::ARGUMENT_LIST}}", "f(1,2)", (true, "a", "(1,2)")),
            ("c_sharp", 3, "{{e::EXPRESSION}}","G(1);", (true, "e", "G(1);")),
            ("r", 3, "x<-5 L", "x<-6L", (true, nothing, nothing)),  # this is because integer linterals are NOT saved by tree-sitter; match should be false
        ]

        for (language, tree_levels_to_prune, code_snippet, target_code, (expected_match, capture, expected_capture)) in simple_capture_test_data
            result, _, _, _, _ = run_snippet(language, code_snippet, target_code; tree_levels_to_prune)
            _match = isempty(result) ? false : first(first(result))
            @test _match == expected_match
            if capture !== nothing
                @test get_capture(first(result), capture) == expected_capture
            end
        end
    end
end
