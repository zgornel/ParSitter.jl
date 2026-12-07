import ParSitter: DEFAULT_CAPTURE_SYM, get_capture
import ParSitter.QueryLanguage: DEFAULT_TYPE_COMBINER

@testset "Language support: Python" begin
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
        return n1_value[1] == n2_value[1] && n1_value[2] in n2_value[2] # type and value equality
    end

    KW = (
        target_tree_nodevalue = _target_nodevalue,
        query_tree_nodevalue = _query_nodevalue,
        capture_function = _capture_function,
        node_comparison_yields_true = _capture_on_empty_query_value,
        node_equality_function = _node_equality_function,
    )
    _code = (
        ParSitter.Code(
            """
            from sklearn.svm import SVC
            from sklearn.preprocessing import StandardScaler
            from sklearn.datasets import make_classification
            from sklearn.model_selection import train_test_split
            from sklearn.pipeline import Pipeline
            X, y = make_classification(random_state=0)
            X_train, X_test, y_train, y_test = train_test_split(X, y, random_state=0)
            pipe = Pipeline([('scaler', StandardScaler()), ('svc', SVC())])
            pipe2 = sklearn.pipeline.Pipeline([('svc', SVC())])
            # The pipeline can be used as any other estimator
            # and avoids leaking the test set into the train set
            pipe.fit(X_train, y_train)
            pipe.fit(X_train, y_train).score(X_test, y_test)
            # An estimator's parameter can be set using '__' syntax
            pipe.set_params(svc__C=10).fit(X_train, y_train).score(X_test, y_test)
            """
        )
    )
    language = "python"
    target = ParSitter.build_xml_tree(ParSitter.parse(_code, language))

    #=
        Strict querying will not be used as it is generally useless in more
        complex and generic querying patterns due to the fact that it stops imediately
        after an error in matching subtrees. Unless much of the query contains exact
        syntax, so that the order of the tree nodes is kept the same  as in the
        target tree- which is a very rare occurence - it does not make
        sense testing it.
    =#


    @testset "query pattern 1 (function call, multiple returns)" begin
        query_snippet = "{{::IDENTIFIER}}, {{::IDENTIFIER}} = {{function::IDENTIFIER}}{{args::ARGUMENT_LIST}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 2  # matches both functions
            @test get_capture(query_results[1], "function").v == "make_classification"
            @test get_capture(query_results[2], "function").v == "train_test_split"
            @test get_capture(query_results[1], "args").v == "(random_state=0)"
            @test get_capture(query_results[2], "args").v == "(X,y,random_state=0)"
        end

        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 2  # matches both functions
            @test get_capture(query_results[1], "function").v == "make_classification"
            @test get_capture(query_results[2], "function").v == "train_test_split"
            @test get_capture(query_results[1], "args").v == "(random_state=0)"
            @test get_capture(query_results[2], "args").v == "(X,y,random_state=0)"
        end

        @testset "match_type=:nonstrict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test get_capture(query_results[1], "function").v == "make_classification"
            @test get_capture(query_results[2], "function").v == "train_test_split"
            @test get_capture(query_results[1], "args").v == "(random_state=0)"
            @test get_capture(query_results[2], "args").v == "(X,y,random_state=0)"
        end
    end


    @testset "query pattern 2-1 (object instantiation, function call)" begin
        query_snippet = "{{::IDENTIFIER}} = {{function::IDENTIFIER}}{{args::ARGUMENT_LIST}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["args"]) == 1
        end
        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["args"]) == 1
        end

        @testset "match_type=:nonstrict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["args"]) == 1
        end
    end


    @testset "query pattern 2-2 (object instantiation, module+function call)" begin
        query_snippet = "{{::IDENTIFIER}} = {{lib::IDENTIFIER}}.{{sublib::IDENTIFIER}}.{{function::IDENTIFIER}}{{args::ARGUMENT_LIST}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1  # matches the 'pipe2 = sklearn.pipeline.Pipeline(...)' line
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["lib"]) == 1  # matches 'sklearn'
            @test length(query_results[1][2]["sublib"]) == 1  # matches 'pipeline'
            @test length(query_results[1][2]["args"]) == 1
        end
        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1  # matches the 'pipe2 = sklearn.pipeline.Pipeline(...)' line
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["lib"]) == 1  # matches 'sklearn'
            @test length(query_results[1][2]["sublib"]) == 1  # matches 'pipeline'
            @test length(query_results[1][2]["args"]) == 1
        end

        @testset "match_type=:nonstrict (WRONG)" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1  # matches the 'pipe2 = sklearn.pipeline.Pipeline(...)' line
            @test length(query_results[1][2]["function"]) == 1  # matches 'Pipeline'
            @test length(query_results[1][2]["lib"]) == 2 # matches 'sklearn' and 'pipeline', WRONG, due to combinatoric search
            @test length(query_results[1][2]["sublib"]) == 2  # matches 'pipeline' and 'sklearn', WRONG, due to combinatoric search
            @test length(query_results[1][2]["args"]) == 1
        end
    end


    @testset "query pattern 3 (parameter capture in object instantiation)" begin
        query_snippet = "{{::IDENTIFIER}} = Pipeline( [ ({{::STRING}}, {{pipe_object::IDENTIFIER}}()) ] )"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        @testset "match_type=:strict (OK, all matches)" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["pipe_object"]) == 2  # matches 'StandardScaler' and 'SVC'
            @test isempty(setdiff(map(x -> x.v, query_results[1][2]["pipe_object"]), ["SVC", "StandardScaler"]))  # matches 'StandardScaler'
        end
        @testset "match_type=:speculative (OK, first match)" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["pipe_object"]) == 1  # matches 'StandardScaler'
            @test query_results[1][2]["pipe_object"][1].v == "StandardScaler"  # matches 'StandardScaler'
        end

        @testset "match_type=:nonstrict (OK, all matches)" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["pipe_object"]) == 2  # matches 'StandardScaler' and 'SVC'
            @test isempty(setdiff(map(x -> x.v, query_results[1][2]["pipe_object"]), ["SVC", "StandardScaler"]))  # matches 'StandardScaler'
        end
    end


    @testset "query pattern 4 (object method call)" begin
        query_snippet = "{{object::IDENTIFIER}}.fit{{args::ARGUMENT_LIST}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["object"]) == 1  # matches 'pipe'
            @test query_results[1][2]["object"][1].v == "pipe"
        end
        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["object"]) == 1  # matches 'pipe'
            @test query_results[1][2]["object"][1].v == "pipe"
        end

        @testset "match_type=:nonstrict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 1
            @test length(query_results[1][2]["object"]) == 1  # matches 'pipe'
            @test query_results[1][2]["object"][1].v == "pipe"
        end
    end


    @testset "query pattern 5 (symbol capture in from import)" begin
        query_snippet = "from {{::IDENTIFIER}}.{{::IDENTIFIER}} import {{symbol::DOTTED_NAME}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        _symbols = ["SVC", "StandardScaler", "make_classification", "train_test_split", "Pipeline"]
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["symbol"]) == 1
                @test get_capture(r, "symbol").v in _symbols
            end
            @test isempty(setdiff(getproperty.(get_capture.(query_results, "symbol"), :v), _symbols))
        end

        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["symbol"]) == 1
                @test get_capture(r, "symbol").v in _symbols
            end
            @test isempty(setdiff(getproperty.(get_capture.(query_results, "symbol"), :v), _symbols))
        end

        @testset "match_type=:nonstrict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["symbol"]) == 1
                @test get_capture(r, "symbol").v in _symbols
            end
            @test isempty(setdiff(getproperty.(get_capture.(query_results, "symbol"), :v), _symbols))
        end
    end


    @testset "query pattern 6 (imported library capture in from import)" begin
        query_snippet = "from {{library::DOTTED_NAME}} import {{::IDENTIFIER}}"
        generated_query, _, _ = ParSitter.QueryLanguage.parse_code_snippet_to_query(query_snippet, language)
        _symbols = [
            "sklearn.svm", "sklearn.preprocessing", "sklearn.datasets",
            "sklearn.model_selection", "sklearn.pipeline",
        ]
        @testset "match_type=:strict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :strict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["library"]) == 1
                @test get_capture(r, "library").v in _symbols
            end
            @test isempty(setdiff(getproperty.(get_capture.(query_results, "library"), :v), _symbols))
        end

        @testset "match_type=:speculative" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :speculative,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["library"]) == 1
                @test get_capture(r, "library").v in _symbols
            end
            @test isempty(setdiff(getproperty.(get_capture.(query_results, "library"), :v), _symbols))
        end

        @testset "match_type=:nonstrict" begin
            query_results = ParSitter.query(
                target.root,
                generated_query;
                match_type = :nonstrict,
                KW...
            )
            filter!(first, query_results)
            @test length(query_results) == 5
            for r in query_results
                @test length(r[2]["library"]) == 2
                @test string.(getproperty.(get_capture(query_results[1], "library"), :v)) == ["sklearn.svm", "SVC"]
                @test string.(getproperty.(get_capture(query_results[2], "library"), :v)) == ["sklearn.preprocessing", "StandardScaler"]
                @test string.(getproperty.(get_capture(query_results[3], "library"), :v)) == ["sklearn.datasets", "make_classification"]
                @test string.(getproperty.(get_capture(query_results[4], "library"), :v)) == ["sklearn.model_selection", "train_test_split"]
                @test string.(getproperty.(get_capture(query_results[5], "library"), :v)) == ["sklearn.pipeline", "Pipeline"]
            end
        end
    end
end
