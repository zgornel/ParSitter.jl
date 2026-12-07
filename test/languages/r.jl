import ParSitter: DEFAULT_CAPTURE_SYM
import ParSitter.QueryLanguage: DEFAULT_TYPE_COMBINER

@testset "Language support: R" begin
    # Query helper functions
    function _target_nodevalue(n)
        return (
            string.(strip(replace(n.content, r"[\s]" => ""))), # node content (string with spaces removed)
            n.name,  # tree-sitter type
        )
    end

    function _query_nodevalue(n)
        _node_value = if ParSitter.is_capture_node(n).is_match
            string(split(n.head.value, DEFAULT_CAPTURE_SYM)[1])
        else
            n.head.value
        end
        _node_type = string.(strip.(split(n.head.type, DEFAULT_TYPE_COMBINER)))
        return _node_value, _node_type
    end

    function _capture_function(n)
        return (
            v = strip(replace(n.content, r"[\s]" => "")),
            srow = n["srow"],
            erow = n["erow"],
            scol = n["scol"],
            ecol = n["ecol"],
        )
    end

    function _capture_on_empty_query_value(tn, qn)
        return (
            (
                ParSitter.is_capture_node(qn; capture_sym = DEFAULT_CAPTURE_SYM).is_match &&
                    isempty(first(_query_nodevalue(qn)))
            ) || first(_query_nodevalue(qn)) == "*"
        ) && _target_nodevalue(tn)[2] in _query_nodevalue(qn)[2]
    end

    function _node_equality_function(n1_value, n2_value)
        if any(ni in ("string", "identifier", "true", "false", "float") for ni in n2_value[2]) # check query capturabile types
            return n1_value[1] == n2_value[1] && n1_value[2] in n2_value[2] # type and value equality
        else
            return n1_value[1] == n2_value[1]  # value equality
        end
    end

    KW = (
        target_tree_nodevalue = _target_nodevalue,
        query_tree_nodevalue = _query_nodevalue,
        capture_function = _capture_function,
        node_comparison_yields_true = _capture_on_empty_query_value,
        node_equality_function = _node_equality_function,
    )

    R_code = ParSitter.Code(
        """
        # a comment
        mod12 <- glmmTMB(y ~ x1 + x2 + x3 + x4 + (0 | x5),
                         data = data_variable,
                         family = binomial(link = "linear"))
        """
    )
    language = "r"

    # Strict querying
    @testset "match_type=:strict, partial arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
                {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                          family ={{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :strict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = [
            "family" => "binomial",
            "id_val" => "\"linear\"",
            "identifier" => "link",
        ]  # no spaces in comments
        _, qres = first(query_results)
        @test length(keys(qres)) == 3  # there are 3 capture patterns
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:strict, unordered arguments (no matches)" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}),
                                      data = {{data::IDENTIFIER}})
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :strict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 0  # no match
    end

    @testset "match_type=:strict, ordered arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{comment::COMMENT}}
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      data = {{data::IDENTIFIER}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :strict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = [
            "family" => "binomial",
            "id_val" => "\"linear\"",
            "identifier" => "link",
            "data" => "data_variable",
            "comment" => "#acomment",
        ]  # no spaces in comments
        _, qres = first(query_results)
        @test length(keys(qres)) == 5
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    # Non-strict querying
    @testset "match_type=:nonstrict, partial arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
                {{comment::COMMENT}}
                {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                          family ={{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :nonstrict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = [
            "family" => "binomial",
            "id_val" => "\"linear\"",
            "identifier" => "link",
            "comment" => "#acomment",
        ]  # no spaces in comments
        _, qres = first(query_results)
        @test length(keys(qres)) == 4  # there are 4 capture patterns
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:nonstrict, unordered arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}),
                                      data = {{data::IDENTIFIER}})
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :nonstrict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = ["family" => "binomial", "id_val" => "\"linear\"", "identifier" => "link", "data" => "data_variable"]
        _, qres = first(query_results)
        @test length(keys(qres)) == 4
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:nonstrict, ordered arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      data = {{data::IDENTIFIER}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :nonstrict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = ["family" => "binomial", "id_val" => "\"linear\"", "identifier" => "link", "data" => "data_variable"]
        _, qres = first(query_results)
        @test length(keys(qres)) == 4
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:nonstrict, custom node equality" begin
        R_code_2 = ParSitter.Code(
            """
            # a comment
            z <- "AA"
            y <- "BB"
            """
        )
        language = "r"
        _parsed = ParSitter.parse(R_code_2, language)
        target = ParSitter.build_xml_tree(_parsed)
        query_snippet = """
            {{::IDENTIFIER}} <- {{a_string::STRING}}
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :nonstrict,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 2  # single match
        @test get_capture(query_results[1], "a_string").v == "\"AA\""
        @test get_capture(query_results[2], "a_string").v == "\"BB\""
    end

    # Speculative querying
    @testset "match_type=:speculative, partial arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
                {{comment::COMMENT}}
                {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                          family ={{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :speculative,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = [
            "family" => "binomial",
            "id_val" => "\"linear\"",
            "identifier" => "link",
            "comment" => "#acomment",
        ]  # no spaces in comments
        _, qres = first(query_results)
        @test length(keys(qres)) == 4
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:speculative, unordered arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}),
                                      data = {{data::IDENTIFIER}})
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :speculative,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = ["family" => "binomial", "id_val" => "\"linear\"", "identifier" => "link", "data" => "data_variable"]
        _, qres = first(query_results)
        @test length(keys(qres)) == 4
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:speculative, ordered arguments" begin
        _parsed = ParSitter.parse(R_code, language)
        target = ParSitter.build_xml_tree(_parsed)

        query_snippet = """
         {{::IDENTIFIER}} <- glmmTMB({{::R_FORMULA}},
                                      data = {{data::IDENTIFIER}},
                                      family = {{family::IDENTIFIER}}({{identifier::IDENTIFIER}}={{id_val::STRING}}))
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)

        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :speculative,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1  # single match

        CORRECT_CAPTURES = ["family" => "binomial", "id_val" => "\"linear\"", "identifier" => "link", "data" => "data_variable"]
        _, qres = first(query_results)
        @test length(keys(qres)) == 4
        for (k, correct_val) in CORRECT_CAPTURES
            @test qres[k][1].v == correct_val
        end
    end

    @testset "match_type=:speculative, test correct capturing" begin
        test_val = "AA"
        R_code_2 = ParSitter.Code(
            """
            # a comment
            z <- "$test_val"
            y <- "BB"
            """
        )
        language = "r"
        _parsed = ParSitter.parse(R_code_2, language)
        target = ParSitter.build_xml_tree(_parsed)
        query_snippet = """
            z <- {{a_string::STRING}}
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :speculative,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 1
        @test get_capture(query_results[1], "a_string").v == "\"$test_val\""
    end

    @testset "match_type=:speculative, custom node equality" begin
        R_code_2 = ParSitter.Code(
            """
            # a comment
            z <- "AA"
            y <- "BB"
            """
        )
        language = "r"
        _parsed = ParSitter.parse(R_code_2, language)
        target = ParSitter.build_xml_tree(_parsed)
        query_snippet = """
            {{::IDENTIFIER}} <- {{a_string::STRING}}
        """
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        query_results = ParSitter.query(
            target.root,
            generated_query;
            match_type = :speculative,
            KW...
        )
        filter!(first, query_results) # keep only matches
        @test length(query_results) == 2
        @test get_capture(query_results[1], "a_string").v == "\"AA\""
        @test get_capture(query_results[2], "a_string").v == "\"BB\""
    end
end
